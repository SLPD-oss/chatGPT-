from pydantic import BaseModel, Field
from typing import Optional

class NutritionPer100g(BaseModel):
    protein_g: float
    fat_g: float
    carbs_g: float
    fiber_g: float
    kcal: float
    sodium_mg: float
    sugar_g: float

class FoodAlternative(BaseModel):
    name: str
    protein_g: float
    kcal: float

class FoodRecognitionResponse(BaseModel):
    food_name: str = Field(..., examples=["鸡胸肉（熟）"])
    confidence: float = Field(..., description="识别置信度", examples=[0.95])
    serving_size_g: float = Field(..., description="标准份量（克）", examples=[100])
    nutrition_per_100g: NutritionPer100g
    possible_alternatives: list[FoodAlternative] = []
    allergen_warnings: list[str] = []


# 【可靠性 03｜修正】名称查询和餐食明细分别校验，历史记录可不带 details。
class FoodNameRequest(BaseModel):
    food_name: str = Field(min_length=1, max_length=100, pattern=r"\S")


class MealDetails(BaseModel):
    water_l: float = Field(default=0, ge=0, allow_inf_nan=False)
    sodium_mg: float = Field(default=0, ge=0, allow_inf_nan=False)
    caffeine_mg: float = Field(default=0, ge=0, allow_inf_nan=False)
    added_sugar_g: float = Field(default=0, ge=0, allow_inf_nan=False)
    serving_amount: float = Field(default=1, gt=0, allow_inf_nan=False)
    serving_unit: str = Field(default="份", max_length=16)
    source: str | None = Field(default=None, max_length=32)
    time_zone: str | None = Field(default=None, max_length=100)
