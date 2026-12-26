"""【可靠性 03】写入时锁定对应的用户行，业务时间统一保存为 UTC。"""
from datetime import datetime, timezone
from fastapi import HTTPException
from sqlalchemy import select
from app.models.user import User


async def lock_owner(session, uid):
    owner = await session.scalar(select(User.user_id).where(User.user_id == uid).with_for_update())
    if not owner:
        raise HTTPException(401, "账号不可用，请重新登录")


def utc_time(raw: str, *, preserve_fractions: bool = False) -> datetime:
    try:
        dt = datetime.fromisoformat(raw.replace("Z", "+00:00"))
        if dt.tzinfo is not None:
            dt = dt.astimezone(timezone.utc)
        if preserve_fractions:
            return dt.replace(tzinfo=None)
        # 旧库 DATETIME 精度到秒。显式截尾，避免 MySQL 将 23:59:59.999999 舍入次日。
        return dt.replace(tzinfo=None, microsecond=0)
    except (ValueError, OverflowError):
        raise HTTPException(422, "记录时间无效") from None
