"""【可靠性 03｜修正】注册、登录、退出和注销。数据库或验证失败时不创建模拟身份。"""
import uuid

from fastapi import APIRouter, Depends
from sqlalchemy import delete, select
from sqlalchemy.exc import IntegrityError
from starlette.concurrency import run_in_threadpool

from app import database
from app.models.user import User, UserSession
from app.routers.users import erase_records
from app.schemas.auth import LoginRequest, RegisterRequest
from app.security import SESSION_SECONDS, check_password, issue_session, passwords, require_session

router = APIRouter(prefix="/api/auth", tags=["认证"])


def _signed_in(user: User, token: str) -> dict:
    # 保留旧客户端的 refresh_token 字段。凭据到期需要重新登录。
    return {"code": 0, "message": "ok", "data": {
        "token": token, "refresh_token": "", "expires_in": SESSION_SECONDS,
        "user": {
            "user_id": user.user_id,
            "phone": user.phone[:3] + "****" + user.phone[-4:],
            "nickname": user.nickname or "用户" + user.phone[-4:],
            "avatar_url": user.avatar_url or "",
            "identity": user.identity or "enthusiast",
        },
    }}


@router.post("/login", response_model=dict)
async def login(body: LoginRequest):
    """核实账号和口令，在同一笔事务内升级旧口令并签发会话。"""
    async with database.async_session_factory.begin() as db:
        user = await db.scalar(
            select(User).where(User.phone == body.phone.strip()).with_for_update()
        )
        matched, needs_upgrade = False, False
        if user is not None:
            matched, needs_upgrade = await run_in_threadpool(
                check_password, user.password_hash, body.password,
            )
        if not matched:
            return {"code": 1001, "message": "手机号或密码错误", "data": None}
        if needs_upgrade:
            user.password_hash = await run_in_threadpool(passwords.hash, body.password)
        token = await issue_session(db, user.user_id)
    return _signed_in(user, token)


@router.post("/register", response_model=dict)
async def register(body: RegisterRequest):
    """新用户直接采用 Argon2id，唯一索引处理并发重复注册。"""
    phone = body.phone.strip()
    if len(phone) != 11 or not phone.isascii() or not phone.isdigit():
        return {"code": 1004, "message": "手机号格式不正确", "data": None}
    if len(body.password) < 6:
        return {"code": 1004, "message": "密码至少6位", "data": None}
    duplicate = {"code": 1003, "message": "手机号已注册", "data": None}
    user = User(
        user_id=str(uuid.uuid4()), phone=phone,
        password_hash=await run_in_threadpool(passwords.hash, body.password),
        nickname=(body.nickname or "").strip() or "用户" + phone[-4:],
        identity=body.identity or "enthusiast", device_id="",
    )
    try:
        async with database.async_session_factory.begin() as db:
            db.add(user)
            await db.flush()
            token = await issue_session(db, user.user_id)
    except IntegrityError:
        async with database.async_session_factory() as db:
            if await db.scalar(select(User.user_id).where(User.phone == phone)):
                return duplicate
        raise
    return _signed_in(user, token)


@router.post("/logout", response_model=dict)
async def logout(session: UserSession = Depends(require_session)):
    """只撤销本次会话，其他设备保持登录。"""
    async with database.async_session_factory.begin() as db:
        await db.execute(delete(UserSession).where(UserSession.token_hash == session.token_hash))
    return {"code": 0, "message": "ok", "data": {"logged_out": True}}


@router.delete("/user/{user_id}", response_model=dict, dependencies=[Depends(require_session)])
async def delete_user(user_id: str):
    """提交成功才确认账号、会话和业务记录都已删除。"""
    await erase_records(user_id, close_account=True)
    return {"code": 0, "message": "ok", "data": {"deleted": True}}
