"""【可靠性 03｜修正】仅处理明确上报的按夜记录，空记录、无法评分和服务故障分开表示。"""
import math
from datetime import date, datetime, timedelta, timezone
from typing import Annotated

from fastapi import APIRouter, HTTPException, Query
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError, SQLAlchemyError

from app.database import async_session_factory
from app.models.sleep_record import SleepRecord
from app.schemas.sleep import SleepNight, SleepRecordUpload, latest_local_day
from app.services import sleep_score
from app.services.record_store import lock_owner

router = APIRouter(prefix="/api/sleep", tags=["睡眠恢复"])
UserID = Annotated[str, Query(min_length=1, max_length=36)]
INPUT_VERSION = 1


def _same_value(a, b):
    # MySQL 的 FLOAT 精度低于 Python float，忽略存取转换产生的尾数误差。
    if a is None or b is None:
        return a is b
    return math.isclose(a, b, rel_tol=1e-6)


async def upsert_night(session, user_id: str, night: SleepNight):
    """调用方须在同一事务中先锁住用户行。单条上报与批量同步共用覆盖规则。"""
    record = (await session.scalars(
        select(SleepRecord).where(SleepRecord.user_id == user_id,
                                 SleepRecord.sleep_date == night.sleep_date).with_for_update()
    )).one_or_none()
    changed_at = (night.recorded_at or datetime.now(timezone.utc)).astimezone(timezone.utc)
    changed_at = changed_at.replace(tzinfo=None, microsecond=0)
    values = night.model_dump(include=set(sleep_score.MEASUREMENTS))
    existed = record is not None
    if record is None:
        record = SleepRecord(user_id=user_id, sleep_date=night.sleep_date, source=night.source,
                             input_version=INPUT_VERSION)
        session.add(record)
    else:
        if record.input_version != INPUT_VERSION or record.source != night.source:
            raise HTTPException(409, "该夜已有其他来源或未复核的记录，请先核对来源")
        if all(_same_value(getattr(record, key), value) for key, value in values.items()):
            if night.recorded_at and changed_at > record.recorded_at:
                record.recorded_at = changed_at
            return record.id, True
        if night.recorded_at is None or changed_at <= record.recorded_at:
            raise HTTPException(409, "该夜存在更新或同时提交的记录，请重新同步")
        if any(value is None and getattr(record, key) is not None for key, value in values.items()):
            raise HTTPException(409, "请先合并已有测量，避免残缺数据覆盖完整记录")
    for key, value in values.items():
        setattr(record, key, value)
    record.recorded_at = changed_at
    await session.flush()
    return record.id, existed


@router.post("/records", response_model=dict)
async def upload_sleep_record(body: SleepRecordUpload):
    try:
        async with async_session_factory.begin() as session:
            await lock_owner(session, body.user_id)
            record_id, updated = await upsert_night(session, body.user_id, body)
    except IntegrityError:
        raise HTTPException(409, "该夜记录冲突，请刷新后重试") from None
    except SQLAlchemyError:
        raise HTTPException(503, "睡眠记录未确认保存，请稍后重试") from None
    return {"code": 0, "message": "ok", "data": {
        "record_id": record_id, "sleep_date": body.sleep_date.isoformat(), "updated": updated,
    }}


async def _load_nights(user_id: str, days: int, through_date: date | None):
    """多读一段历史供评分及连续天数计算，返回区间按设备指定的本地日期截取。"""
    end = through_date or datetime.now(timezone.utc).date()
    if not date(1900, 1, 1) <= end <= latest_local_day():
        raise HTTPException(422, "请检查查询日期")
    start = end - timedelta(days=days - 1)
    extra = sleep_score.BASELINE_DAYS + sleep_score.STREAK_WINDOW - 1
    try:
        async with async_session_factory() as session:
            records = (await session.scalars(
                select(SleepRecord).where(
                    SleepRecord.user_id == user_id,
                    SleepRecord.input_version == INPUT_VERSION,
                    SleepRecord.sleep_date.between(start - timedelta(days=extra), end),
                ).order_by(SleepRecord.sleep_date.desc())
            )).all()
    except SQLAlchemyError:
        raise HTTPException(503, "暂时无法读取睡眠记录，请稍后重试") from None

    scores = sleep_score.assess_nights(records)
    return [{
        "record_id": row.id,
        "sleep_date": row.sleep_date.isoformat(),
        "recorded_at": row.recorded_at.replace(tzinfo=timezone.utc).isoformat(),
        "source": row.source,
        **{key: getattr(row, key) for key in sleep_score.MEASUREMENTS},
        **scores[row.sleep_date],
    } for row in records if row.sleep_date >= start]


@router.get("/latest", response_model=dict)
async def get_sleep_latest(user_id: UserID, through_date: date | None = None):
    records = await _load_nights(user_id, 30, through_date)
    return {"code": 0, "message": "ok", "data": {
        "has_record": bool(records), **(records[0] if records else {}),
    }}


@router.get("/history", response_model=dict)
async def get_sleep_history(user_id: UserID, days: Annotated[int, Query(ge=1, le=366)] = 7,
                            through_date: date | None = None):
    records = await _load_nights(user_id, days, through_date)
    return {"code": 0, "message": "ok", "data": {"records": records, "total": len(records)}}
