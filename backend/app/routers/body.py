"""身体测量数据。失败时不返回虚构记录。"""
from datetime import datetime, timedelta, timezone
from fastapi import APIRouter, Query, HTTPException
from sqlalchemy import select, desc
from sqlalchemy.exc import SQLAlchemyError
from app.services.record_store import lock_owner, utc_time
from app.schemas.body import BodyDataUploadRequest, BodyHistoryRecord
from app.database import async_session_factory
from app.models.body_record import BodyRecord

router = APIRouter(prefix="/api/body", tags=["身体数据"])


@router.put("", response_model=dict)
async def upload_body(body: BodyDataUploadRequest):
    try:
        async with async_session_factory.begin() as session:
            await lock_owner(session, body.user_id)
            values = body.model_dump(exclude={"record_id"})
            values["recorded_at"] = utc_time(body.recorded_at, preserve_fractions=True)
            # 同一测量的断网重试沿用 ID，不额外插入历史点，也不修改另一笔测量。
            record = None
            if body.record_id is not None:
                values["id"] = str(body.record_id)
                record = await session.get(BodyRecord, values["id"])
                if record is not None and (record.user_id != body.user_id or
                                           record.recorded_at != values["recorded_at"]):
                    raise HTTPException(409, "测量编号冲突，请核对记录")
            if record is None:
                record = BodyRecord(**values)
                session.add(record)
        return {"code": 0, "message": "ok", "data": {
            "record_id": record.id, "created_at": datetime.now(timezone.utc).isoformat(), "success": True
        }}
    except SQLAlchemyError:
        raise HTTPException(503, "身体数据未确认保存") from None


@router.get("/latest", response_model=dict)
async def get_body_latest(user_id: str = Query("", description="用户 UUID")):
    """获取用户最新一条身体数据"""
    try:
        async with async_session_factory() as session:
            result = await session.execute(
                select(BodyRecord)
                .where(BodyRecord.user_id == user_id)
                .order_by(desc(BodyRecord.recorded_at), desc(BodyRecord.created_at), desc(BodyRecord.id))
                .limit(1)
            )
            record = result.scalar_one_or_none()

        if record is not None:
            return {
                "code": 0,
                "message": "ok",
                "data": {
                    "record_id": record.id,
                    "height_cm": record.height_cm,
                    "weight_kg": record.weight_kg,
                    "age": record.age,
                    "sex": record.sex,
                    "chest_cm": record.chest_cm,
                    "waist_cm": record.waist_cm,
                    "neck_cm": record.neck_cm,
                    "hip_cm": record.hip_cm,
                    "body_fat_percent": record.body_fat_percent,
                    "activity_level": record.activity_level,
                    "recorded_at": record.recorded_at.isoformat() + "Z" if record.recorded_at else "",
                }
            }
        return {"code": 0, "message": "ok", "data": None}
    except SQLAlchemyError:
        raise HTTPException(503, "身体数据暂不可用") from None


@router.get("/history", response_model=dict)
async def get_body_history(
    user_id: str = Query("", description="用户 UUID"),
    days: int = Query(30, ge=1, le=3660, description="查询天数"),
):
    """获取身体数据历史趋势"""
    try:
        async with async_session_factory() as session:
            result = await session.execute(
                select(BodyRecord)
                .where(BodyRecord.user_id == user_id)
                .where(BodyRecord.recorded_at >= datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(days=days))
                .order_by(BodyRecord.recorded_at.asc())
            )
            records = result.scalars().all()

        if records:
            history = [
                BodyHistoryRecord(
                    recorded_at=r.recorded_at.strftime("%Y-%m-%d") if r.recorded_at else "",
                    weight_kg=r.weight_kg,
                    body_fat_percent=r.body_fat_percent,
                    height_cm=r.height_cm,
                    waist_cm=r.waist_cm,
                    neck_cm=r.neck_cm,
                    hip_cm=r.hip_cm,
                )
                for r in records
            ]
            first = records[0]
            last = records[-1]
            trend = {
                "weight_change_kg": round(last.weight_kg - first.weight_kg, 1),
                "body_fat_change_pct": round(last.body_fat_percent - first.body_fat_percent, 1),
            }
            return {
                "code": 0,
                "message": "ok",
                "data": {
                    "records": [h.model_dump() for h in history],
                    "trend": trend,
                }
            }
        return {"code": 0, "message": "ok", "data": {"records": [], "trend": {"weight_change_kg": 0, "body_fat_change_pct": 0}}}
    except SQLAlchemyError:
        raise HTTPException(503, "历史数据暂不可用") from None
