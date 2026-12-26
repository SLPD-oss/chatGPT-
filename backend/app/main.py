"""FitQuant 后端 — FastAPI 主入口。"""
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app import database
from app.routers import auth, body, supplement, food, drug, workout, sync, meal, training, sleep, users
from app.security import require_record_owner, require_session


@asynccontextmanager
async def lifespan(app: FastAPI):
    """【可靠性 03｜修正】初始化失败不发布假在线状态。"""
    try:
        await database.init_db()
        yield
    finally:
        await database.close_db()


app = FastAPI(title="FitQuant 后端 API", lifespan=lifespan)


@app.exception_handler(SQLAlchemyError)
async def storage_failure(request, exc):
    return JSONResponse(status_code=503, content={"detail": "数据库暂不可用，请稍后重试"})


@app.exception_handler(RequestValidationError)
async def invalid_data(request, exc):
    # 不向客户端回显口令、用药等请求原文。
    return JSONResponse(status_code=422, content={"detail": "请求数据无效，请检查后重试"})


@app.get("/health", tags=["系统"])
async def health_check():
    async with database.async_session_factory() as db:
        await db.execute(text("SELECT 1"))
    return {"status": "ok", "service": "FitQuant API"}


# 【可靠性 03｜修正】只有登录、注册和健康检查公开。原生客户端无需跨域通配许可。
# 删除和退出在对应路由上单独声明依赖。读取、写入都按服务端会话验证账号归属。
app.include_router(auth.router)
app.include_router(users.router)
for module in (body, sync, sleep):
    app.include_router(module.router, dependencies=[Depends(require_record_owner)])
for module in (meal, training, supplement, food, drug, workout):
    app.include_router(module.router, dependencies=[Depends(require_session)])


if __name__ == "__main__":
    import uvicorn
    uvicorn.run("app.main:app", host="127.0.0.1", port=8000, reload=True)
