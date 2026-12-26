"""【可靠性 03】按账号串行写入。整批提交后才确认，删除的 ID 不得复用。"""
import uuid
from datetime import datetime, timezone

from fastapi import APIRouter, HTTPException
from sqlalchemy import select, func
from sqlalchemy.exc import SQLAlchemyError

from app.database import async_session_factory
from app.models import BodyRecord, MealRecord, TrainingRecord, DrugRecord, SyncTombstone
from app.routers.sleep import upsert_night
from app.schemas.sync import SyncBatchRequest
from app.services.record_store import lock_owner, utc_time

router = APIRouter(prefix="/api/sync", tags=["数据同步"])


def _key(raw):
    try:
        return str(uuid.UUID(raw))
    except ValueError:
        raise HTTPException(422, "同步记录需要有效的 UUID") from None


async def _apply(session, uid, kind, model, entries, deletes, clear_all=False):
    """只按用户及稳定 ID 合并，不误删同秒同名的另一条记录。"""
    deleted = {_key(d.record_id) for d in deletes}
    incoming = {_key(row.record_id): row for row in entries}
    if len(incoming) != len(entries):
        raise HTTPException(422, "同一批次中记录 ID 重复")
    ids = deleted | incoming.keys()
    if not ids and not clear_all:
        return 0, [], []
    query = select(model).where(model.user_id == uid)
    if not clear_all:
        query = query.where(func.lower(model.id).in_(ids))
    rows = {r.id.lower(): r for r in (await session.scalars(query)).all()}
    if clear_all:
        # 清空后离线新增的药品仍需写入；之前已提交的同一新增项重试时也须保留。
        deleted.update(rows.keys() - incoming.keys())
    prior = set((await session.scalars(select(SyncTombstone.record_id).where(
        SyncTombstone.user_id == uid, SyncTombstone.kind == kind,
        SyncTombstone.record_id.in_(deleted | incoming.keys())
    ))).all())
    for key in deleted:
        if key in rows:
            await session.delete(rows[key])
        if key not in prior:
            session.add(SyncTombstone(user_id=uid, kind=kind, record_id=key))

    obsolete = incoming.keys() & (prior | deleted)
    for key, item in incoming.items():
        if key in obsolete:
            continue
        values = item.model_dump(exclude={"record_id"}, exclude_none=True)
        values["recorded_at"] = utc_time(item.recorded_at)
        if key not in rows:
            session.add(model(id=key, user_id=uid, **values))
        else:
            # 旧客户端不携带 details/notes，保留新版写入的明细。
            for name, value in values.items():
                setattr(rows[key], name, value)
    return len(incoming) - len(obsolete), sorted(deleted), sorted(obsolete)


@router.post("/batch", response_model=dict)
async def sync_batch(body: SyncBatchRequest):
    if body.supplement_records:
        raise HTTPException(422, "补剂摄入仅保存在本机，未开通备份")
    stats = {"supplement_records_uploaded": 0}
    deleted_ids, obsolete_ids = {}, {}
    try:
        async with async_session_factory.begin() as session:
            await lock_owner(session, body.user_id)
            for item in body.body_data:
                values = item.model_dump()
                values["recorded_at"] = utc_time(item.recorded_at)
                session.add(BodyRecord(user_id=body.user_id, **values))
            stats["body_records_uploaded"] = len(body.body_data)
            for kind, model in (("meal", MealRecord), ("training", TrainingRecord), ("drug", DrugRecord)):
                count, deleted, obsolete = await _apply(
                    session, body.user_id, kind, model, getattr(body, kind + "_records"),
                    getattr(body, "deleted_" + kind + "_records"), kind == "drug" and body.clear_all_drugs,
                )
                stats[kind + "_records_uploaded"] = count
                stats[kind + "_records_deleted"] = len(deleted)
                deleted_ids[kind] = deleted
                obsolete_ids[kind] = obsolete
            for item in body.sleep_records:
                await upsert_night(session, body.user_id, item)
            stats["sleep_records_uploaded"] = len(body.sleep_records)
    except SQLAlchemyError:
        raise HTTPException(503, "本批次未确认，请保留本地记录并重试") from None

    return {"code": 0, "message": "ok", "data": {
        "sync_id": str(uuid.uuid4()), "synced_at": datetime.now(timezone.utc).isoformat(),
        "stats": stats, "deleted_ids": deleted_ids, "obsolete_ids": obsolete_ids,
        "cleared_drugs": body.clear_all_drugs,
    }}
