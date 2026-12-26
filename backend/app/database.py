"""
异步 MySQL 数据库连接与会话管理
"""
import os
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker
from sqlalchemy.orm import DeclarativeBase

# 【可靠性 03｜修正】部署从环境变量注入专用数据库账号，不再默认连接管理员。
DATABASE_URL = os.environ.get(
    "MYSQL_URL", "mysql+aiomysql://fitquant@127.0.0.1:3306/fitquant_db?charset=utf8mb4"
)
engine = create_async_engine(DATABASE_URL, pool_pre_ping=True, hide_parameters=True)
async_session_factory = async_sessionmaker(engine, expire_on_commit=False)


class Base(DeclarativeBase):
    """SQLAlchemy ORM 基类"""
    pass


async def get_db():
    """FastAPI 依赖注入：获取异步数据库会话"""
    async with async_session_factory() as session:
        try:
            yield session
            await session.commit()
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()


async def init_db():
    """创建所有表（开发环境使用，生产环境应使用 Alembic 迁移）"""
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all)


async def close_db():
    """关闭数据库连接池"""
    await engine.dispose()
