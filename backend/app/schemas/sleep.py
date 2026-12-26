"""单独上传与批量同步共用的按夜测量协议。"""
from datetime import date, datetime, timedelta, timezone
from typing import Annotated, Literal

from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, field_validator, model_validator


Hours = Annotated[float, Field(ge=0, le=24, strict=True)]
ROUNDING_TOLERANCE = 0.05001  # 3 分钟的分期舍入容差，含 MySQL FLOAT 存取误差


def latest_local_day() -> date:
    # 地球上最早进入新一天的时区是 UTC+14。跨午夜以设备的本地醒来日为准。
    return datetime.now(timezone(timedelta(hours=14))).date()


class SleepNight(BaseModel):
    """【可靠性 03｜修正】未测量的字段留空。来源由上传方声明，不推断为 HealthKit。"""

    model_config = ConfigDict(allow_inf_nan=False, extra="forbid")
    sleep_date: date = Field(description="本地醒来日 YYYY-MM-DD")
    total_sleep_hours: float = Field(gt=0, le=24, strict=True, description="睡着时长，不含清醒")
    core_sleep_hours: Hours | None = None
    deep_sleep_hours: Hours | None = None
    rem_sleep_hours: Hours | None = None
    awake_hours: Hours | None = None
    resting_heart_rate: int | None = Field(None, gt=0, le=300, strict=True)
    avg_hrv: int | None = Field(None, gt=0, le=1000, strict=True, description="HRV SDNN（毫秒）")
    source: Literal["manual", "healthkit"]
    recorded_at: AwareDatetime | None = Field(None, description="汇总更新时间，修订时须带时区")

    @field_validator("sleep_date", mode="before")
    @classmethod
    def parse_day(cls, value):
        if type(value) is date:
            return value
        if not isinstance(value, str) or len(value) != 10:
            raise ValueError("日期必须是 YYYY-MM-DD")
        day = date.fromisoformat(value)
        if day.isoformat() != value:
            raise ValueError("日期必须是 YYYY-MM-DD")
        return day

    @model_validator(mode="after")
    def validate_night(self):
        if not date(1900, 1, 1) <= self.sleep_date <= latest_local_day():
            raise ValueError("请检查睡眠所属日期")
        if self.recorded_at is not None:
            if self.recorded_at > datetime.now(timezone.utc) + timedelta(minutes=5):
                raise ValueError("请检查设备时间")
            if self.recorded_at.astimezone(timezone(timedelta(hours=14))).date() < self.sleep_date:
                raise ValueError("更新时间早于睡眠所属日期")
        stages = (self.core_sleep_hours, self.deep_sleep_hours, self.rem_sleep_hours)
        known = sum(v for v in stages if v is not None)
        if known > self.total_sleep_hours + ROUNDING_TOLERANCE:
            raise ValueError("已知睡眠分期超过睡着时长")
        if None not in stages and (not known or known + ROUNDING_TOLERANCE < self.total_sleep_hours):
            raise ValueError("请检查睡眠分期，睡着时长不应包含清醒时间")
        if self.total_sleep_hours + (self.awake_hours or 0) > 24 + ROUNDING_TOLERANCE:
            raise ValueError("睡眠和清醒合计超过一天")
        return self


class SleepRecordUpload(SleepNight):
    user_id: str = Field(min_length=1, max_length=36)
