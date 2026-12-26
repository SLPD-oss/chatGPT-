"""【可靠性 03】仅保留被删除的标识，阻止离线设备重新上传旧快照。"""
from sqlalchemy import Column, String
from sqlalchemy.dialects.mysql import CHAR
from app.database import Base


class SyncTombstone(Base):
    __tablename__ = "sync_tombstones"

    user_id = Column(CHAR(36), primary_key=True)
    kind = Column(String(12), primary_key=True)
    record_id = Column(CHAR(36), primary_key=True)
