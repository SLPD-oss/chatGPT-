from pydantic import BaseModel, Field
from typing import Optional
from app.schemas.food import MealDetails
from app.schemas.sleep import SleepNight as SleepSyncRecord

class BodySyncRecord(BaseModel):
    recorded_at: str
    weight_kg: float
    body_fat_percent: float
    waist_cm: float
    height_cm: float = 0
    age: int = 0
    sex: str = ""
    chest_cm: float = 0
    neck_cm: float = 0
    hip_cm: float = 0
    activity_level: str = ""

class MealSyncRecord(BaseModel):
    """饮食记录同步项"""
    record_id: str = Field(..., min_length=1, max_length=36)
    recorded_at: str
    meal_type: str
    food_name: str = ""
    protein_g: float = Field(0, ge=0, allow_inf_nan=False)
    fat_g: float = Field(0, ge=0, allow_inf_nan=False)
    carbs_g: float = Field(0, ge=0, allow_inf_nan=False)
    fiber_g: float = Field(0, ge=0, allow_inf_nan=False)
    kcal: float = Field(0, ge=0, allow_inf_nan=False)
    details: MealDetails | None = None

class TrainingDetails(BaseModel):
    muscleGroups: list[str] = Field(default_factory=list, max_length=32)
    targetSubMuscleGroups: list[str] | None = Field(None, max_length=64)
    notes: str = Field("", max_length=4096)
    treadmillSpeed: float | None = Field(None, ge=0, allow_inf_nan=False)
    treadmillSlope: float | None = Field(None, allow_inf_nan=False)
    hiitGroupCount: int | None = Field(None, ge=0)
    hiitWorkSecond: int | None = Field(None, ge=0)
    hiitRestSecond: int | None = Field(None, ge=0)


class TrainingSyncRecord(BaseModel):
    """训练记录同步项"""
    record_id: str = Field(..., min_length=1, max_length=36)
    recorded_at: str
    exercise_name: str
    training_type: str = "strength"
    sets: int = Field(0, ge=0, le=2147483647)
    reps: int = Field(0, ge=0, le=2147483647)
    weight_kg: float = Field(0, ge=0, allow_inf_nan=False)
    duration_minutes: int = Field(0, ge=0, le=2147483647)
    estimated_kcal: float = Field(0, ge=0, allow_inf_nan=False)
    details: TrainingDetails | None = None

class DrugSyncRecord(BaseModel):
    """用药记录同步项"""
    record_id: str = Field(..., min_length=1, max_length=36)
    recorded_at: str
    drug_name: str
    category: str = "other"
    status: str = "viewing"
    dosage: str = ""
    unit: str = "mg"
    frequency: str = ""
    notes: str | None = Field(None, max_length=4096)

class SupplementSyncRecord(BaseModel):
    recorded_at: str
    name: str
    dosage: str = ""
    unit: str = ""

class DeletedDrugRecord(BaseModel):
    """删除时必须提供稳定的记录 ID，名称相同不表示同一条。"""
    record_id: str = Field(..., min_length=1, max_length=36)
    drug_name: str = ""
    recorded_at: str = ""

class DeletedMealRecord(BaseModel):
    """删除时必须提供稳定的记录 ID，名称相同不表示同一条。"""
    record_id: str = Field(..., min_length=1, max_length=36)
    meal_type: str = ""
    food_name: str = ""
    recorded_at: str = ""

class DeletedTrainingRecord(BaseModel):
    """删除时必须提供稳定的记录 ID，名称相同不表示同一条。"""
    record_id: str = Field(..., min_length=1, max_length=36)
    exercise_name: str = ""
    recorded_at: str = ""

class SyncBatchRequest(BaseModel):
    sync_mode: str = Field(..., description="full / incremental")
    last_sync_at: Optional[str] = Field(None, description="增量同步时间戳")
    user_id: str = Field(..., min_length=1, max_length=36)
    body_data: list[BodySyncRecord] = Field(default_factory=list)
    meal_records: list[MealSyncRecord] = Field(default_factory=list)
    training_records: list[TrainingSyncRecord] = Field(default_factory=list)
    drug_records: list[DrugSyncRecord] = Field(default_factory=list)
    deleted_drug_records: list[DeletedDrugRecord] = Field(default_factory=list)
    # 【删除同步修复】饮食/训练删除传播：前端把待删除记录的 ID 或幂等键随包上传，
    # 后端先删后插，避免被删记录在切页重新拉取后「复活」
    deleted_meal_records: list[DeletedMealRecord] = Field(default_factory=list)
    deleted_training_records: list[DeletedTrainingRecord] = Field(default_factory=list)
    # 【删除同步修复】显式清空标记：前端「一键删除所有药物」时传 true，
    # 后端无条件删除该用户全部用药记录，不依赖墓碑 id 匹配（墓碑机制对历史膨胀数据失效）
    clear_all_drugs: bool = False
    supplement_records: list[SupplementSyncRecord] = Field(default_factory=list)
    sleep_records: list[SleepSyncRecord] = Field(default_factory=list)
