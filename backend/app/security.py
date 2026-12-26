"""【可靠性 03｜修正】会话、口令和跨账号访问控制。"""
import hashlib
import secrets
from datetime import datetime, timedelta, timezone
from typing import Optional

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError
from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app import database
from app.models.user import User, UserSession

SESSION_SECONDS = 24 * 60 * 60
passwords = PasswordHasher(memory_cost=19456, time_cost=2, parallelism=1)
bearer = HTTPBearer(auto_error=False)


def check_password(encoded: str, password: str) -> tuple[bool, bool]:
    """返回校验结果、是否应升级。只有旧账号首次正确登录才替换旧摘要。"""
    if len(encoded) == 64 and all(c in "0123456789abcdef" for c in encoded):
        matches = secrets.compare_digest(encoded, hashlib.sha256(password.encode()).hexdigest())
        return matches, matches
    try:
        passwords.verify(encoded, password)
        return True, passwords.check_needs_rehash(encoded)
    except (InvalidHashError, VerificationError):
        return False, False


def utc_now() -> datetime:
    # 与 MySQL DATETIME 约定一致，数据库内不包含时区偏移。
    return datetime.now(timezone.utc).replace(tzinfo=None)


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


async def issue_session(db: AsyncSession, user_id: str) -> str:
    now = utc_now()
    await db.execute(delete(UserSession).where(
        UserSession.user_id == user_id, UserSession.expires_at <= now,
    ))
    token = "fq3_" + secrets.token_urlsafe(32)
    db.add(UserSession(
        token_hash=token_hash(token), user_id=user_id,
        expires_at=now + timedelta(seconds=SESSION_SECONDS),
    ))
    return token


async def require_session(
    request: Request,
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(bearer),
) -> UserSession:
    """所有业务入口先核实会话。禁止使用客户端指定的其他账号或空账号。"""
    invalid = HTTPException(
        status_code=401, detail="请重新登录", headers={"WWW-Authenticate": "Bearer"},
    )
    if credentials is None:
        raise invalid

    async with database.async_session_factory() as db:
        session = await db.scalar(
            select(UserSession).join(User, User.user_id == UserSession.user_id)
            .where(UserSession.token_hash == token_hash(credentials.credentials),
                   UserSession.expires_at > utc_now())
        )
    if session is None:
        raise invalid

    # 兼容现有 URL。所有读取按 user_id 查询，删除从路径取账号，重复查询参数也拒绝。
    owners = request.query_params.getlist("user_id")
    if (request.method == "GET" or owners) and owners != [session.user_id]:
        raise HTTPException(status_code=403, detail="记录不属于当前账号")
    if request.method == "DELETE" and request.path_params.get("user_id") != session.user_id:
        raise HTTPException(status_code=403, detail="记录不属于当前账号")
    return session


async def require_record_owner(
    request: Request, session: UserSession = Depends(require_session),
) -> None:
    """身体数据、睡眠和批量同步写入的归属字段来自 JSON。"""
    if request.method in {"POST", "PUT", "PATCH"}:
        try:
            body = await request.json()
        except (UnicodeError, ValueError):
            raise HTTPException(status_code=422, detail="请求数据无效") from None
        if not isinstance(body, dict) or body.get("user_id") != session.user_id:
            raise HTTPException(status_code=403, detail="记录不属于当前账号")
