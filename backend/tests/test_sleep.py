"""【可靠性 03】仅在临时 SQLite 和进程内路由上复测睡眠协议与评分。"""
import asyncio
import tempfile
from pathlib import Path
from datetime import date, datetime, timedelta, timezone
from unittest import IsolatedAsyncioTestCase
from unittest.mock import patch

from fastapi import FastAPI
from httpx import ASGITransport, AsyncClient
from pydantic import ValidationError
from sqlalchemy import event, func, select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.database import Base
from app.models import SleepRecord, User
from app.routers import sleep, sync
from app.schemas.sleep import SleepNight
from app.services import sleep_score


TODAY = date(2025, 11, 2)


def night(ago=0, **changes):
    day = TODAY - timedelta(days=ago)
    return dict(
        sleep_date=day.isoformat(), recorded_at=f"{day}T08:30:00+08:00",
        source="manual", total_sleep_hours=7.5, core_sleep_hours=4.5,
        deep_sleep_hours=1.5, rem_sleep_hours=1.5, awake_hours=0.3,
        resting_heart_rate=60, avg_hrv=60,
    ) | changes


class SleepTests(IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        folder = self.enterContext(tempfile.TemporaryDirectory())
        self.engine = create_async_engine(f"sqlite+aiosqlite:///{Path(folder) / 'sleep.db'}")
        self.addAsyncCleanup(self.engine.dispose)
        self.sessions = async_sessionmaker(self.engine, expire_on_commit=False)
        for route in (sleep, sync):
            self.enterContext(patch.object(route, "async_session_factory", self.sessions))
        async with self.engine.begin() as conn:
            await conn.run_sync(Base.metadata.create_all)
        async with self.sessions.begin() as session:
            session.add(User(user_id="u", phone="test", password_hash="unused"))

        # 本组只测业务路由，生产认证归属在 test_auth.py 覆盖。
        app = FastAPI()
        app.include_router(sleep.router)
        app.include_router(sync.router)
        self.client = AsyncClient(transport=ASGITransport(app=app), base_url="http://local.test")
        self.addAsyncCleanup(self.client.aclose)

    async def post(self, payload, status=200):
        response = await self.client.post("/api/sleep/records", json={"user_id": "u", **payload})
        self.assertEqual(response.status_code, status, response.text)
        if status == 200:
            return response.json()["data"]

    async def latest(self, day=TODAY):
        response = await self.client.get("/api/sleep/latest", params={"user_id": "u", "through_date": day})
        self.assertEqual(response.status_code, 200)
        return response.json()["data"]

    async def history(self, days=7, day=TODAY):
        response = await self.client.get("/api/sleep/history", params={
            "user_id": "u", "through_date": day, "days": days,
        })
        self.assertEqual(response.status_code, 200)
        return response.json()["data"]["records"]

    async def test_explicit_source_and_input_validation(self):
        payload = night()
        payload.pop("source")
        await self.post(payload, 422)
        for change in (
            {"source": "demo"}, {"total_sleep_hours": 0}, {"core_sleep_hours": -1},
            {"awake_hours": 20}, {"total_sleep_hours": 7.8}, {"avg_hrv": 0},
            {"sleep_date": "2025-11-31"}, {"sleep_date": "2999-01-01"},
            {"recorded_at": "2025-11-02T10:00:00"}, {"resting_heart_rate": 0},
        ):
            await self.post(night(**change), 422)
        with self.assertRaises(ValidationError):
            SleepNight(**night(deep_sleep_hours=float("nan")))
        self.assertIsNone(sleep_score.compute_score(7.5, 1.5, 1.5, 0, 0, 60, 60, 60))
        self.assertIsNone(sleep_score.compute_score(0, 0, 0, 0, 0, 0))

    async def test_score_independent_of_range_and_future_measurements(self):
        for ago in (3, 2, 1):
            await self.post(night(ago))
        await self.post(night(avg_hrv=50, resting_heart_rate=70))
        current = await self.latest()
        self.assertTrue(current.pop("has_record"))
        self.assertEqual((current["recovery_score"], current["recovery_status"]), (76, "mild"))
        self.assertEqual(current["recorded_at"], "2025-11-02T00:30:00+00:00")
        for days in (1, 7, 30):
            self.assertEqual(current, (await self.history(days))[0])
        await self.post(night(-1, avg_hrv=10, resting_heart_rate=40))
        self.assertEqual(current, (await self.history(day=TODAY + timedelta(days=1)))[1])

    async def test_missing_inputs_and_mixed_sources_do_not_rate(self):
        for ago in (6, 5):
            await self.post(night(ago))
        await self.post(night(4, source="healthkit"))
        await self.post(night(3))
        for ago, key in enumerate(("resting_heart_rate", "avg_hrv", "deep_sleep_hours")):
            await self.post(night(ago, **{key: None}))
        results = await self.history()
        self.assertEqual(results[3]["baseline_nights"], 2)
        self.assertEqual(results[0]["baseline_nights"], 3)
        self.assertIsNone(results[0]["resting_heart_rate"])
        for item in results:
            self.assertIsNone(item["recovery_score"])
            self.assertEqual(item["recovery_status"], "insufficient")

    async def test_streak_only_counts_adjacent_valid_days(self):
        for ago in (7, 6, 5):
            await self.post(night(ago))
        for ago in (4, 3, 1, 0):
            await self.post(night(ago, total_sleep_hours=3.5, core_sleep_hours=0.5,
                                  avg_hrv=20, resting_heart_rate=85))
        rows = await self.history()
        self.assertEqual([r["consecutive_low_score_days"] for r in rows[:4]], [2, 1, 2, 1])
        self.assertEqual((await self.history(days=1))[0], rows[0])

    async def test_old_samples_excluded_and_no_overwrite(self):
        async with self.sessions.begin() as db:
            db.add(SleepRecord(user_id="u", sleep_date=TODAY, source="healthkit",
                               total_sleep_hours=7.8, recorded_at=datetime(2025, 11, 2, 8)))
        self.assertEqual(await self.latest(), {"has_record": False})
        self.assertEqual(await self.history(), [])
        await self.post(night(), 409)

    async def test_atomic_batch_and_direct_upload_share_one_key(self):
        first = await self.post(night())
        self.assertEqual((await self.post(night()))["record_id"], first["record_id"])
        newer = night(recorded_at="2025-11-02T03:00:00Z", avg_hrv=55)
        result = await self.client.post("/api/sync/batch", json={
            "user_id": "u", "sync_mode": "full", "sleep_records": [newer],
        })
        self.assertEqual(result.status_code, 200)
        self.assertEqual((await self.latest())["avg_hrv"], 55)
        await self.post(night(), 409)
        await self.post(night(recorded_at="2025-11-02T05:00:00Z", avg_hrv=None), 409)
        result = await self.client.post("/api/sync/batch", json={
            "user_id": "u", "sync_mode": "full", "sleep_records": [night(1), night()],
        })
        self.assertEqual(result.status_code, 409)
        self.assertEqual(len(await self.history()), 1)
        self.assertEqual((await self.latest())["record_id"], first["record_id"])
        with self.assertRaises(IntegrityError):
            async with self.sessions.begin() as db:
                db.add(SleepRecord(user_id="u", sleep_date=TODAY, recorded_at=datetime.now(timezone.utc)))

    async def test_concurrent_writes_leave_one_night(self):
        # SQLite 不模拟 MySQL 行锁。此处验证数据库唯一键，冲突不可被默认为成功。
        responses = await asyncio.gather(*(
            self.client.post("/api/sleep/records", json={"user_id": "u", **night()})
            for _ in range(2)
        ))
        self.assertIn(200, [r.status_code for r in responses])
        self.assertTrue(all(r.status_code in (200, 409) for r in responses))
        records = await self.history()
        self.assertEqual(len(records), 1)
        for r in responses:
            if r.status_code == 200:
                self.assertEqual(r.json()["data"]["record_id"], records[0]["record_id"])

    async def test_outage_has_no_simulated_response_or_false_success(self):
        with patch.object(sleep, "async_session_factory") as unavailable:
            unavailable.side_effect = SQLAlchemyError("local outage")
            unavailable.begin.side_effect = SQLAlchemyError("local outage")
            await self.post(night(), 503)
            for route in ("latest", "history"):
                r = await self.client.get(f"/api/sleep/{route}?user_id=u")
                self.assertEqual(r.status_code, 503)
                self.assertNotIn("recovery_score", r.json())
                self.assertNotIn("local outage", r.text)

    async def test_failed_commit_rolls_back(self):
        def fail(connection):
            raise SQLAlchemyError("synthetic error")

        event.listen(self.engine.sync_engine, "commit", fail)
        try:
            await self.post(night(), 503)
        finally:
            event.remove(self.engine.sync_engine, "commit", fail)
        async with self.sessions() as db:
            self.assertEqual(await db.scalar(select(func.count()).select_from(SleepRecord)), 0)
