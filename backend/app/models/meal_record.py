"""
饮食记录表 ORM 模型
"""
from sqlalchemy import Column, String, Float, DateTime, JSON, func
from sqlalchemy.dialects.mysql import CHAR
import uuid
from app.database import Base


class MealRecord(Base):
    __tablename__ = "meal_records"

    id = Column(CHAR(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id = Column(CHAR(36), nullable=False, index=True)
    food_name = Column(String(100), nullable=False)
    meal_type = Column(String(20), nullable=False)
    protein_g = Column(Float, default=0)
    fat_g = Column(Float, default=0)
    carbs_g = Column(Float, default=0)
    fiber_g = Column(Float, default=0)
    kcal = Column(Float, default=0)
    # 【可靠性 03｜修正】保留随餐饮水、其他营养素、份量、时区与来源。
    details = Column(JSON(none_as_null=True), nullable=True)
    recorded_at = Column(DateTime, nullable=False)
    created_at = Column(DateTime, server_default=func.now())
