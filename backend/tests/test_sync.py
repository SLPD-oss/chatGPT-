"""可靠性 03。只使用临时 SQLite 和合成记录，覆盖提交、重放、账号及明细。"""
from datetime import datetime, timedelta, timezone
from unittest import IsolatedAsyncioTestCase
from app.services.record_store import utc_time
from uuid import uuid4

from fastapi import HTTPException
from sqlalchemy import event, func, select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.ext.asyncio import create_async_engine

from app import database
from app.models import User, TrainingRecord, MealRecord, DrugRecord, SyncTombstone
from app.routers import sync, training, drug, body
from app.models import BodyRecord
from app.schemas.body import BodyDataUploadRequest
from app.schemas.sync import SyncBatchRequest
from app.services.mock import mock_workout_classify, mock_drug_risk_check, mock_drug_lookup


class SyncTests(IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.engine = create_async_engine("sqlite+aiosqlite://")
        self.addAsyncCleanup(self.engine.dispose)
        factory = database.async_session_factory
        self.addCleanup(factory.configure, bind=factory.kw["bind"])
        factory.configure(bind=self.engine)
        async with self.engine.begin() as db:
            await db.run_sync(database.Base.metadata.create_all)
        self.uid = str(uuid4())
        async with factory.begin() as db:
            db.add(User(user_id=self.uid, phone="test", password_hash="unused"))
        self.now = datetime.now(timezone.utc)
        self.rid = str(uuid4()).upper()
        self.record = dict(record_id=self.rid, exercise_name="测试动作", recorded_at=self.now.isoformat(),
                           sets=3, duration_minutes=6, details=dict(muscleGroups=["胸"],
                           targetSubMuscleGroups=["上胸"], notes="示例", hiitGroupCount=5, treadmillSpeed=8))

    async def batch(self, **data):
        return (await sync.sync_batch(SyncBatchRequest(user_id=self.uid, sync_mode="full", **data)))["data"]

    async def count(self, model):
        async with database.async_session_factory() as db:
            return await db.scalar(select(func.count()).select_from(model))

    async def test_delayed_and_repeated_batches(self):
        record = self.record
        for _ in range(2):
            await self.batch(training_records=[record])
        self.assertEqual(await self.count(TrainingRecord), 1)
        for _ in range(2):
            ret = await self.batch(deleted_training_records=[dict(record_id=self.rid)])
            self.assertEqual(ret["deleted_ids"]["training"], [self.rid.lower()])
        self.assertEqual(await self.count(SyncTombstone), 1)
        late = await self.batch(training_records=[record])
        self.assertEqual(late["obsolete_ids"]["training"], [self.rid.lower()])
        self.assertEqual(await self.count(TrainingRecord), 0)
        self.assertEqual(late["stats"]["training_records_uploaded"], 0)
        self.assertIn(self.rid.lower(), (await training.get_training_history(self.uid, 30))["data"]["deleted_ids"])

    async def test_complete_snapshot_and_date_filter(self):
        extra = dict(self.record, record_id=str(uuid4()))
        old = dict(self.record, record_id=str(uuid4()), recorded_at=(self.now - timedelta(days=10)).isoformat())
        await self.batch(training_records=[self.record, extra, old])
        await self.batch(training_records=[dict(self.record, details=None)])
        self.assertEqual((await training.get_training_history(self.uid, 30))["data"]["total"], 3)
        data = (await training.get_training_history(self.uid, 7))["data"]
        self.assertEqual(data["total"], 2)
        for key, value in self.record["details"].items():
            self.assertEqual(data["records"][0]["details"][key], value)
        await self.batch(deleted_training_records=[self.record])
        self.assertEqual(await self.count(TrainingRecord), 2)

    async def test_body_retry_preserves_identity_and_order(self):
        sample = BodyDataUploadRequest(
            user_id=self.uid, record_id=uuid4(), recorded_at="2026-01-01T10:00:00.111Z",
            height_cm=175, weight_kg=70, age=30, sex="male", chest_cm=0, waist_cm=0,
            neck_cm=0, hip_cm=0, body_fat_percent=0, activity_level="久坐",
        )
        first = await body.upload_body(sample)
        latest = sample.model_copy(update={"record_id": uuid4(), "weight_kg": 71,
                                           "recorded_at": "2026-01-01T10:00:00.222Z"})
        await body.upload_body(latest)
        retry = await body.upload_body(sample)
        self.assertEqual(first["data"]["record_id"], retry["data"]["record_id"])
        self.assertEqual(await self.count(BodyRecord), 2)
        self.assertEqual((await body.get_body_latest(self.uid))["data"]["weight_kg"], 71)
        with self.assertRaises(HTTPException) as exc:
            await body.upload_body(latest.model_copy(update={"record_id": sample.record_id}))
        self.assertEqual(exc.exception.status_code, 409)

    async def test_atomic_failure(self):
        with self.assertRaises(HTTPException) as err:
            await self.batch(training_records=[self.record], drug_records=[dict(record_id=str(uuid4()),
                             drug_name="测试", recorded_at="invalid")])
        self.assertEqual(err.exception.status_code, 422)
        self.assertEqual(await self.count(TrainingRecord), 0)
        def fail(db):
            raise SQLAlchemyError("synthetic failure")
        event.listen(self.engine.sync_engine, "commit", fail)
        try:
            with self.assertRaises(HTTPException) as err:
                await self.batch(training_records=[self.record])
            self.assertEqual(err.exception.status_code, 503)
            self.assertNotIn("synthetic", err.exception.detail)
        finally:
            event.remove(self.engine.sync_engine, "commit", fail)
        self.assertEqual(await self.count(TrainingRecord), 0)
        with self.assertRaises(HTTPException):
            await self.batch(supplement_records=[dict(name="测试", recorded_at=self.now.isoformat())])

    async def test_meal_and_drug(self):
        item = dict(record_id=self.rid, recorded_at="2026-06-01T00:05:00+08:00")
        meal = dict(item, meal_type="早餐", details={"water_l": 0.3})
        med = dict(item, drug_name="测试", notes="用户备注")
        await self.batch(drug_records=[med], meal_records=[meal])
        async with database.async_session_factory() as db:
            saved = await db.scalar(select(MealRecord))
            self.assertEqual(saved.recorded_at, datetime(2026, 5, 31, 16, 5))
            self.assertEqual(saved.details["water_l"], 0.3)
        self.assertEqual((await drug.get_drug_list(self.uid))["data"]["records"][0]["notes"], "用户备注")
        await self.batch(clear_all_drugs=True, deleted_meal_records=[item])
        await self.batch(drug_records=[med], meal_records=[meal])
        self.assertEqual(await self.count(MealRecord), 0)
        self.assertEqual(await self.count(DrugRecord), 0)

    def test_second_boundary(self):
        self.assertEqual(utc_time("2026-01-05T23:59:59.999999Z"), datetime(2026, 1, 5, 23, 59, 59))

    def test_reference_labels(self):
        self.assertEqual(mock_workout_classify("登山跑")["aerobic_sub_type"], "hiit")
        self.assertNotIn("跑步机", mock_workout_classify("动感单车")["common_equipment"])
        self.assertEqual(len(mock_drug_risk_check(["左氧氟沙星"] * 2)["risks"]), 1)
        self.assertIsNone(mock_drug_lookup("未识别")["is_prescription"])
