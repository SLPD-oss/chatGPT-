"""
训练记录路由: GET /api/training/history
"""
from datetime import datetime, timedelta, timezone
from app.models.sync_tombstone import SyncTombstone
from fastapi import APIRouter, Query, HTTPException
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy import select, desc
from app.database import async_session_factory
from app.models.training_record import TrainingRecord

router = APIRouter(prefix="/api/training", tags=["训练记录"])


@router.get("/history", response_model=dict)
async def get_training_history(
    user_id: str = Query("", description="用户 UUID"),
    days: int = Query(30, ge=1, le=3660, description="查询天数"),
):
    """获取用户训练记录历史"""
    try:
        async with async_session_factory() as session:
            result = await session.execute(
                select(TrainingRecord)
                .where(TrainingRecord.user_id == user_id)
                .where(TrainingRecord.recorded_at >= datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(days=days))
                .order_by(desc(TrainingRecord.recorded_at))
            )
            records = result.scalars().all()
            deleted_ids = (await session.scalars(select(SyncTombstone.record_id).where(
                SyncTombstone.user_id == user_id, SyncTombstone.kind == "training"
            ))).all()

        items = []
        for r in records:
            items.append({
                "record_id": r.id,
                "exercise_name": r.exercise_name,
                "details": r.details,
                "training_type": r.training_type,
                "sets": r.sets,
                "reps": r.reps,
                "weight_kg": r.weight_kg,
                "duration_minutes": r.duration_minutes,
                "estimated_kcal": r.estimated_kcal,
                "recorded_at": r.recorded_at.isoformat() + "Z" if r.recorded_at else "",
            })

        return {
            "code": 0,
            "message": "ok",
            "data": {"deleted_ids": deleted_ids, "records": items, "total": len(items)}
        }
    except SQLAlchemyError:
        raise HTTPException(503, "记录暂不可用") from None
