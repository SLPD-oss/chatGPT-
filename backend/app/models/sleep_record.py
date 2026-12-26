"""睡眠按用户和醒来日汇总，评分实时计算。"""
import uuid

from sqlalchemy import Column, Date, DateTime, Float, Integer, SmallInteger, String, UniqueConstraint, func
from sqlalchemy.dialects.mysql import CHAR

from app.database import Base


class SleepRecord(Base):
    __tablename__ = "sleep_records"
    # 【可靠性 03｜修正】ORM、建库脚本、已有数据库的升级脚本使用同一唯一键。
    __table_args__ = (UniqueConstraint("user_id", "sleep_date", name="ix_sleep_records_user_date"),)

    id = Column(CHAR(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id = Column(CHAR(36), nullable=False, index=True)
    sleep_date = Column(Date, nullable=False)
    total_sleep_hours = Column(Float)
    core_sleep_hours = Column(Float)
    deep_sleep_hours = Column(Float)
    rem_sleep_hours = Column(Float)
    awake_hours = Column(Float)
    resting_heart_rate = Column(Integer)
    avg_hrv = Column(Integer)
    source = Column(String(20))
    # 旧库和早期演示数据均曾默认标记为 healthkit；保留原始记录，未复核前不参与个人评估。
    input_version = Column(SmallInteger, nullable=False, server_default="0")
    recorded_at = Column(DateTime, nullable=False)
    created_at = Column(DateTime, server_default=func.now())
