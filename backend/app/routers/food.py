"""食物名称查询。当前只支持内置示例库，不接收或储存照片。"""
from fastapi import APIRouter
from app.schemas.food import FoodNameRequest
from app.services.mock import mock_food_recognition

router = APIRouter(prefix="/api/food", tags=["食物识别"])


@router.post("/recognize", response_model=dict)
async def recognize_food(body: FoodNameRequest):
    # 【可靠性 03｜修正】和 iOS 统一使用 JSON，未匹配时不伪造营养值。
    data = mock_food_recognition(body.food_name)
    if data is None:
        return {"code": 1404, "message": "示例库没有匹配的食物，请手动填写", "data": None}
    return {"code": 0, "message": "ok", "data": data}
