from pydantic import BaseModel, Field
from typing import Literal

# 【可靠性 03｜修正】只对完整成人资料估算，空档案或不支持的活动等级由接口拒绝。
ACTIVITY_FACTORS = {
    "久坐": 1.2, "轻度活动": 1.375, "中等活动": 1.55, "活跃": 1.725, "高强度": 1.9,
    "sedentary": 1.2, "light": 1.375, "moderate": 1.55, "active": 1.725, "veryActive": 1.9,
}


class SupplementPlanRequest(BaseModel):
    weight_kg: float = Field(..., gt=0, le=700, allow_inf_nan=False, description="体重（千克）", examples=[70.5])
    height_cm: float = Field(..., gt=0, le=300, allow_inf_nan=False, description="身高（厘米）", examples=[170])
    age: int = Field(..., ge=18, le=120, description="年龄", examples=[25])
    sex: Literal["male", "female"] = Field(..., description="性别: male / female", examples=["male"])
    body_fat_percent: float = Field(..., ge=0, le=100, allow_inf_nan=False, description="体脂率（%）", examples=[20.0])
    activity_level: Literal["久坐", "轻度活动", "中等活动", "活跃", "高强度", "sedentary", "light", "moderate", "active", "veryActive"] = Field(..., description="活动水平", examples=["moderate"])
    waist_cm: float = Field(..., ge=0, allow_inf_nan=False, description="腰围（厘米）", examples=[78])
    neck_cm: float = Field(..., ge=0, allow_inf_nan=False, description="颈围（厘米）", examples=[38])

class NutritionTargets(BaseModel):
    daily_kcal: float = Field(..., examples=[1500])
    protein_g: float = Field(..., examples=[141])
    fat_g: float = Field(..., examples=[52])
    carbs_g: float = Field(..., examples=[160])
    fiber_g: float = Field(..., examples=[25])
    base_deficit_kcal: float = Field(..., examples=[600])

class LiteratureRef(BaseModel):
    title: str
    doi: str = ""

class SupplementPlanResponse(BaseModel):
    bmi: float
    bmi_screening_zone: str
    tdee_kcal: float
    bmr_kcal: float
    protein_target_g: float
    protein_note: str
    whey_scoops_ref: float
    creatine_mg_per_day: float
    creatine_note: str
    vitamin_d3_iu_per_day: float
    fish_oil_mg_per_day: float
    water_liters_ref: float
    body_fat_estimate_pct: float
    body_fat_note: str
    nutrition_targets: NutritionTargets
    literature_refs: list[LiteratureRef] = []
