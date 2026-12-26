"""【可靠性 03】仅用进程内 ASGI 和临时 SQLite，验证名称查询、热量与日期边界。"""
from datetime import date
from unittest import IsolatedAsyncioTestCase
from uuid import uuid4
from zoneinfo import ZoneInfo

from httpx import ASGITransport, AsyncClient
from sqlalchemy.ext.asyncio import create_async_engine

from app import database
from app.main import app
from app.routers.meal import utc_day_bounds


class NutritionTests(IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        engine = create_async_engine("sqlite+aiosqlite:///:memory:")
        self.addAsyncCleanup(engine.dispose)
        factory = database.async_session_factory
        self.addCleanup(factory.configure, bind=factory.kw["bind"])
        factory.configure(bind=engine)
        async with engine.begin() as connection:
            await connection.run_sync(database.Base.metadata.create_all)
        self.client = AsyncClient(transport=ASGITransport(app=app), base_url="http://test.local")
        self.addAsyncCleanup(self.client.aclose)
        response = await self.client.post("/api/auth/register", json={
            "phone": "10000000009", "password": "test-fixture", "device_id": "test",
        })
        account = response.json()["data"]
        self.uid = account["user"]["user_id"]
        self.client.headers.update({"Authorization": "Bearer " + account["token"]})

    async def test_recognition_by_name(self):
        endpoint = "/api/food/recognize"
        data = (await self.client.post(endpoint, json={"food_name": " 苹果 "})).json()
        self.assertEqual(data["code"], 0)
        self.assertEqual(data["data"]["serving_size_g"], 100)
        values = data["data"]["nutrition_per_100g"]
        self.assertAlmostEqual(values["carbs_g"], 14 - 2.4)
        self.assertAlmostEqual(values["kcal"], 4 * (0.3 + 11.6) + 9 * 0.2 + 2 * 2.4)
        missing = await self.client.post(endpoint, json={"food_name": "未收录食物"})
        self.assertNotEqual(missing.json()["code"], 0)
        self.assertIsNone(missing.json()["data"])
        blank = await self.client.post(endpoint, json={"food_name": "    "})
        self.assertEqual(blank.status_code, 422)

    async def test_macro_energy_and_activity(self):
        endpoint = "/api/supplement-plan"
        body = dict(age=30, weight_kg=70, height_cm=175, sex="male",
                    body_fat_percent=20, waist_cm=80, neck_cm=40, activity_level="久坐")
        values = []
        for level in ["久坐", "轻度活动", "中等活动", "活跃", "高强度"]:
            plan = (await self.client.post(endpoint, json={**body, "activity_level": level})).json()["data"]
            nt = plan["nutrition_targets"]
            self.assertEqual(plan["protein_target_g"], nt["protein_g"])
            self.assertAlmostEqual(nt["daily_kcal"], 4 * nt["protein_g"] + 9 * nt["fat_g"]
                                   + 4 * nt["carbs_g"] + 2 * nt["fiber_g"])
            self.assertAlmostEqual(plan["tdee_kcal"], nt["base_deficit_kcal"] + nt["daily_kcal"])
            self.assertGreaterEqual(nt["carbs_g"], 100 - 1e-6)
            values.append(nt["daily_kcal"])
        self.assertAlmostEqual(values[0], 1514)
        self.assertEqual(values, sorted(set(values)))
        for key, value in [("age", 0), ("height_cm", 0), ("weight_kg", -2), ("activity_level", "?")]:
            response = await self.client.post(endpoint, json={**body, key: value})
            self.assertEqual(response.status_code, 422)
        conflict = await self.client.post(endpoint, json={**body, "weight_kg": 35, "height_cm": 120, "sex": "female"})
        self.assertNotEqual(conflict.json()["code"], 0)
        self.assertIsNone(conflict.json()["data"])

    async def test_meal_details_and_midnight(self):
        detail = dict(water_l=0.3, sodium_mg=25, caffeine_mg=30, added_sugar_g=2,
                      time_zone="Asia/Shanghai", serving_amount=160, serving_unit="g", source="name_example")
        records = [dict(record_id=str(uuid4()), meal_type="breakfast", food_name="测试", recorded_at=stamp,
                        protein_g=1, carbs_g=2, kcal=12, details=detail) for stamp in (
            "2026-01-04T15:59:59Z", "2026-01-05T00:00:00+08:00", "2026-01-05T15:59:59.999999Z",
            "2026-01-05T16:00:00Z",
        )]

        async def sync(rows, deletes):
            response = await self.client.post("/api/sync/batch", json={
                "sync_mode": "full", "user_id": self.uid, "meal_records": rows, "deleted_meal_records": deletes,
            })
            self.assertEqual(response.json()["code"], 0)
            return response.json()["data"]

        async def read(day, zone="Asia/Shanghai"):
            return await self.client.get("/api/meal/today", params={
                "user_id": self.uid, "meal_date": day, "tz": zone,
            })

        await sync(records, [])
        # 缺少附加字段的旧客户端回传时不得抹掉新版明细。
        await sync([{k: v for k, v in r.items() if k != "details"} for r in records], [])
        data = (await read("2026-01-05")).json()["data"]
        self.assertEqual(data["totals"]["kcal"], 24)
        self.assertEqual(data["meals"][0]["details"], detail)
        self.assertEqual({r["record_id"] for r in data["meals"]}, {r["record_id"] for r in records[1:3]})
        self.assertEqual((await read("2026-01-05", "Not/AZone")).status_code, 422)
        self.assertEqual((await read("not-a-date")).status_code, 422)

        deleted = records[1]["record_id"]
        result = await sync([], [{"record_id": deleted}])
        self.assertEqual(result["deleted_ids"]["meal"], [deleted])
        result = await sync(records, [])
        self.assertEqual(result["obsolete_ids"]["meal"], [deleted])
        data = (await read("2026-01-05")).json()["data"]
        self.assertEqual(data["deleted_ids"], [deleted])
        # 前一天的存量客户端也能处理跨日删除，无需重新上传已删除记录。
        another = (await read("2026-01-04")).json()["data"]
        self.assertEqual(another["deleted_ids"], [deleted])
        self.assertEqual([row["record_id"] for row in another["meals"]], [records[0]["record_id"]])
        self.assertEqual(data["totals"]["kcal"], 12)
        self.assertEqual(sum(r["details"]["water_l"] for r in data["meals"]), 0.3)

    async def test_dst(self):
        for day, hours in ((date(2026, 3, 8), 23), (date(2026, 11, 1), 25)):
            start, end = utc_day_bounds(day, ZoneInfo("America/New_York"))
            self.assertEqual((end - start).total_seconds() / 3600, hours)
