"""用户数据管理。"""
from fastapi import APIRouter, Depends
from sqlalchemy import delete

from app import database
from app.models.body_record import BodyRecord
from app.models.meal_record import MealRecord
from app.models.training_record import TrainingRecord
from app.models.drug_record import DrugRecord
from app.models.sleep_record import SleepRecord
from app.models.sync_tombstone import SyncTombstone
from app.models.user import User, UserSession
from app.security import require_session
from app.services.record_store import lock_owner

router = APIRouter(prefix="/api/users", tags=["用户数据管理"])


async def erase_records(user_id: str, *, close_account: bool) -> None:
    """【可靠性 03｜修正】清空与注销共用一笔事务，提交失败就回滚，不再提前跳出。"""
    async with database.async_session_factory.begin() as db:
        # 与同步写入按同一顺序加锁，注销成功后其他请求不能再写回该账号。
        await lock_owner(db, user_id)
        for model in (BodyRecord, MealRecord, TrainingRecord, DrugRecord, SleepRecord, SyncTombstone):
            await db.execute(delete(model).where(model.user_id == user_id))
        if close_account:
            await db.execute(delete(UserSession).where(UserSession.user_id == user_id))
            await db.execute(delete(User).where(User.user_id == user_id))


@router.delete("/{user_id}/data", response_model=dict, dependencies=[Depends(require_session)])
async def clear_user_data(user_id: str):
    """清空本人全部业务数据，保留账号。"""
    await erase_records(user_id, close_account=False)
    return {"code": 0, "message": "ok", "data": {"cleared": True}}
