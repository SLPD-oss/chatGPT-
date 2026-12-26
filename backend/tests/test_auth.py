"""【可靠性 03】仅用临时数据库和虚构账号验证身份、归属和事务提交。"""
import hashlib
import sqlite3
import tempfile
from datetime import timedelta
from pathlib import Path
from unittest import IsolatedAsyncioTestCase
from unittest.mock import patch

from httpx import ASGITransport, AsyncClient
from sqlalchemy import event
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import create_async_engine

from app import database
from app.main import app
from app.models import User
from app.security import SESSION_SECONDS, token_hash, utc_now


class AccountTests(IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / "synthetic.sqlite"
        self.engine = create_async_engine(f"sqlite+aiosqlite:///{self.path}")
        self.addAsyncCleanup(self.engine.dispose)
        # 保留会话工厂对象，保证已导入的路由与认证依赖都只连接测试库。
        factory = database.async_session_factory
        self.addCleanup(factory.configure, bind=factory.kw["bind"])
        factory.configure(bind=self.engine)
        async with self.engine.begin() as connection:
            await connection.run_sync(database.Base.metadata.create_all)
        self.client = AsyncClient(transport=ASGITransport(app=app), base_url="http://test.local")
        self.addAsyncCleanup(self.client.aclose)
        self.credentials = dict(phone="10000000001", password="test-example", device_id="test")
        response = await self.client.post("/api/auth/register", json=self.credentials)
        data = response.json()["data"]
        self.token = data["token"]
        self.uid = data["user"]["user_id"]
        self.headers = {"Authorization": f"Bearer {self.token}"}

    def read(self, sql, params=()):
        connection = sqlite3.connect(self.path)
        try:
            return connection.execute(sql, params).fetchone()[0]
        finally:
            connection.close()

    async def test_identity(self):
        encoded = self.read("SELECT password_hash FROM users")
        self.assertTrue(encoded.startswith("$argon2id$"))
        self.assertEqual(self.read("SELECT token_hash FROM user_sessions"), token_hash(self.token))
        url = f"/api/training/history?user_id={self.uid}"
        self.assertEqual((await self.client.get(url)).status_code, 401)
        self.assertEqual((await self.client.get(url, headers=self.headers)).status_code, 200)
        wrong = await self.client.post("/api/auth/login", json={**self.credentials, "password": "wrong"})
        self.assertNotEqual(wrong.json()["code"], 0)
        self.assertEqual(self.read("SELECT count(*) FROM user_sessions"), 1)
        with patch("app.security.utc_now", return_value=utc_now() + timedelta(seconds=SESSION_SECONDS + 10)):
            self.assertEqual((await self.client.get(url, headers=self.headers)).status_code, 401)
        login = await self.client.post("/api/auth/login", json=self.credentials)
        another = {"Authorization": "Bearer " + login.json()["data"]["token"]}
        result = await self.client.post("/api/auth/logout", headers=self.headers)
        self.assertEqual(result.status_code, 200)
        self.assertEqual((await self.client.get(url, headers=self.headers)).status_code, 401)
        self.assertEqual((await self.client.get(url, headers=another)).status_code, 200)

    async def test_owner_binding(self):
        response = await self.client.post(
            "/api/auth/register", json={**self.credentials, "phone": "10000000002"}
        )
        other = response.json()["data"]["user"]["user_id"]
        for route in ("body/latest", "meal/today", "training/history", "drug/list", "sleep/latest"):
            for query in ("", f"?user_id={other}", f"?user_id={self.uid}&user_id={other}"):
                r = await self.client.get("/api/" + route + query, headers=self.headers)
                self.assertEqual(r.status_code, 403, route)
        for method, route in (("PUT", "body"), ("POST", "sync/batch"), ("POST", "sleep/records")):
            r = await self.client.request(
                method, "/api/" + route, headers=self.headers, json={"user_id": other}
            )
            self.assertEqual(r.status_code, 403, route)
        for route in (f"users/{other}/data", f"auth/user/{other}"):
            r = await self.client.delete("/api/" + route, headers=self.headers)
            self.assertEqual(r.status_code, 403)
        self.assertEqual(self.read("SELECT count(*) FROM users"), 2)

    async def test_login_and_record_validation_never_echo_inputs(self):
        secret = "synthetic-private-input"
        login = await self.client.post("/api/auth/login", json={"password": secret})
        self.assertEqual(login.status_code, 422)
        self.assertNotIn(secret, login.text)
        response = await self.client.post(
            "/api/sync/batch", headers={**self.headers, "Content-Type": "text/plain"},
            content=secret,
        )
        self.assertEqual(response.status_code, 422)
        self.assertNotIn(secret, response.text)

    async def test_legacy_login_upgrades_only_on_success(self):
        old = hashlib.sha256(self.credentials["password"].encode()).hexdigest()
        async with database.async_session_factory.begin() as db:
            account = await db.get(User, self.uid)
            account.password_hash = old
        await self.client.post("/api/auth/login", json={**self.credentials, "password": "wrong"})
        self.assertEqual(self.read("SELECT password_hash FROM users"), old)
        r = await self.client.post("/api/auth/login", json=self.credentials)
        self.assertEqual(r.json()["code"], 0)
        self.assertTrue(self.read("SELECT password_hash FROM users").startswith("$argon2id$"))

    async def test_deletion_commits_and_rollback_is_visible(self):
        def fail_commit(connection):
            raise SQLAlchemyError("internal storage details")
        async with database.async_session_factory.begin() as db:
            from app.models import TrainingRecord, SyncTombstone
            db.add(TrainingRecord(
                user_id=self.uid, exercise_name="test", training_type="strength", recorded_at=utc_now(),
            ))
            db.add(SyncTombstone(user_id=self.uid, kind="training", record_id="removed"))
        close = f"/api/auth/user/{self.uid}"
        event.listen(self.engine.sync_engine, "commit", fail_commit)
        try:
            r = await self.client.delete(close, headers=self.headers)
            self.assertEqual(r.status_code, 503)
            self.assertNotIn("internal storage details", r.text)
            self.assertEqual(self.read("SELECT count(*) FROM users"), 1)
            self.assertEqual(self.read("SELECT count(*) FROM training_records"), 1)
            login = await self.client.post("/api/auth/login", json=self.credentials)
            self.assertEqual(login.status_code, 503)
            self.assertNotIn("token", login.text)
        finally:
            event.remove(self.engine.sync_engine, "commit", fail_commit)
        clear = await self.client.delete(f"/api/users/{self.uid}/data", headers=self.headers)
        self.assertTrue(clear.json()["data"]["cleared"])
        self.assertEqual(self.read("SELECT count(*) FROM users"), 1)
        self.assertEqual(self.read("SELECT count(*) FROM sync_tombstones"), 0)
        self.assertEqual(self.read("SELECT count(*) FROM training_records"), 0)
        r = await self.client.delete(close, headers=self.headers)
        self.assertTrue(r.json()["data"]["deleted"])
        self.assertEqual(self.read("SELECT count(*) FROM users"), 0)
        self.assertEqual(self.read("SELECT count(*) FROM user_sessions"), 0)
        self.assertEqual((await self.client.delete(close, headers=self.headers)).status_code, 401)
