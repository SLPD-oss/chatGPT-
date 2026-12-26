"""按设备本地自然日读取餐食。库内 recorded_at 统一为 UTC 无时区时间。"""
from datetime import date, datetime, time, timedelta, timezone
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, HTTPException
from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from app.database import async_session_factory
from app.models.sync_tombstone import SyncTombstone
from app.models.meal_record import MealRecord

router = APIRouter(prefix="/api/meal", tags=["饮食记录"])


def utc_day_bounds(day: date, zone: ZoneInfo) -> tuple[datetime, datetime]:
    # 【可靠性 03｜修正】两侧各自按当地零点换算，包含末秒和小数秒，适配夏令时。
    def midnight(d: date) -> datetime:
        local = datetime.combine(d, time.min, tzinfo=zone)
        return local.astimezone(timezone.utc).replace(tzinfo=None)

    return midnight(day), midnight(day + timedelta(days=1))


@router.get("/today", response_model=dict)
async def get_today_meals(user_id: str, meal_date: str = "", tz: str = "UTC"):
    """请求携带设备的 IANA 时区名与本地日期，旧客户端缺省使用 UTC。"""
    try:
        zone = ZoneInfo(tz)
        day = date.fromisoformat(meal_date) if meal_date else datetime.now(zone).date()
        start, end = utc_day_bounds(day, zone)
    except (ValueError, OverflowError, ZoneInfoNotFoundError) as error:
        raise HTTPException(422, "日期或时区无效") from error

    meals = []
    totals = dict.fromkeys(("protein_g", "fat_g", "carbs_g", "fiber_g", "kcal"), 0.0)
    try:
        async with async_session_factory() as session:
            result = await session.execute(
                select(MealRecord)
                .where(MealRecord.user_id == user_id, MealRecord.recorded_at >= start,
                       MealRecord.recorded_at < end)
                .order_by(MealRecord.recorded_at.desc())
            )
            # 【可靠性 03｜修正】按用户返回跨日的明确删除标记，不把当天查询范围以外的记录当作已删。
            deleted_ids = set((await session.scalars(select(SyncTombstone.record_id).where(
                SyncTombstone.user_id == user_id, SyncTombstone.kind == "meal"
            ))).all())
            for row in result.scalars():
                if row.id.lower() in deleted_ids:
                    continue
                item = {
                    "record_id": row.id,
                    "food_name": row.food_name,
                    "meal_type": row.meal_type,
                    "details": row.details,
                    "recorded_at": row.recorded_at.replace(tzinfo=timezone.utc).isoformat(),
                }
                for name in totals:
                    item[name] = getattr(row, name) or 0.0
                    totals[name] += item[name]
                meals.append(item)
    except SQLAlchemyError:
        # 【可靠性 03｜修正】读库故障与当日确实为空分开处理。
        raise HTTPException(503, "暂时无法读取饮食记录") from None

    return {"code": 0, "message": "ok", "data": {
        "date": day.isoformat(), "meals": meals, "totals": totals, "deleted_ids": sorted(deleted_ids),
    }}
