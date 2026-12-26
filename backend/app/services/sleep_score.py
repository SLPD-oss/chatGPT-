"""
自研睡眠恢复评分算法（启发式，仅供健身恢复参考，非医疗诊断）
============================
评分维度（满分 100）：
- 睡眠时长  30 分：≥7.5h 满分，线性递减，<4.5h 记 0
- 睡眠结构  25 分：深睡 ≥1.5h 得 12 分 + 夜间清醒 ≤0.5h 得 8 分 + REM ≥1.5h 得 5 分（均线性）
- HRV       25 分：与个人近 7 天基线比较，达到基线满分，低于基线线性扣减
- 静息心率  20 分：≤ 基线满分，高于基线按差值线性扣减

状态映射：≥80 good（恢复良好）/ ≥60 mild（轻度恢复不足）/ <60 severe（恢复严重不足）
派生指标（不落库）：recovery_score / recovery_status / consecutive_low_score_days
"""
from datetime import timedelta
import math
from typing import Optional

from app.schemas.sleep import ROUNDING_TOLERANCE

# 【可靠性 03｜修正】最少有效夜数是产品保护阈值，尚未进行医学或运动表现验证。
ALGORITHM_VERSION = "sleep-v2"
BASELINE_DAYS = 7
MIN_BASELINE_NIGHTS = 3
STREAK_WINDOW = 7
MEASUREMENTS = (
    "total_sleep_hours", "core_sleep_hours", "deep_sleep_hours", "rem_sleep_hours",
    "awake_hours", "resting_heart_rate", "avg_hrv",
)

# ── 常量 ──
TARGET_TOTAL_HOURS = 7.5
MIN_TOTAL_HOURS = 4.5
TARGET_DEEP_HOURS = 1.5
TARGET_REM_HOURS = 1.5
MAX_AWAKE_HOURS = 0.5

SCORE_GOOD = 80
SCORE_MILD = 60
LOW_SCORE_THRESHOLD = 60  # 低于此分数计为"低分夜"


def _clamp(value: float, lo: float = 0.0, hi: float = 100.0) -> float:
    return max(lo, min(hi, value))


def compute_score(
    total_hours: float,
    deep_hours: float,
    rem_hours: float,
    awake_hours: float,
    resting_heart_rate: int,
    avg_hrv: int,
    baseline_hrv: Optional[float] = None,
    baseline_rhr: Optional[float] = None,
) -> int | None:
    """资料或个人基线缺失时，不得回退到人群默认数值。"""
    values = (total_hours, deep_hours, rem_hours, awake_hours,
              resting_heart_rate, avg_hrv, baseline_hrv, baseline_rhr)
    if any(value is None or not math.isfinite(value) for value in values):
        return None
    if not (0 < total_hours <= 24 and 0 <= deep_hours and 0 <= rem_hours and 0 <= awake_hours
            and total_hours + awake_hours <= 24 + ROUNDING_TOLERANCE
            and deep_hours + rem_hours <= total_hours + ROUNDING_TOLERANCE
            and 0 < resting_heart_rate <= 300 and 0 < avg_hrv <= 1000
            and baseline_hrv > 0 and baseline_rhr > 0):
        return None

    # 1) 睡眠时长分（30）
    if total_hours >= TARGET_TOTAL_HOURS:
        duration_score = 30.0
    elif total_hours <= MIN_TOTAL_HOURS:
        duration_score = 0.0
    else:
        duration_score = 30.0 * (total_hours - MIN_TOTAL_HOURS) / (TARGET_TOTAL_HOURS - MIN_TOTAL_HOURS)

    # 2) 睡眠结构分（25）
    deep_score = _clamp(12.0 * deep_hours / TARGET_DEEP_HOURS, 0, 12)
    awake_score = 8.0 if awake_hours <= MAX_AWAKE_HOURS else _clamp(8.0 - (awake_hours - MAX_AWAKE_HOURS) * 8.0, 0, 8)
    rem_score = _clamp(5.0 * rem_hours / TARGET_REM_HOURS, 0, 5)
    structure_score = _clamp(deep_score + awake_score + rem_score, 0, 25)

    # 3) HRV 分（25，相对个人基线）
    hrv_ratio = avg_hrv / baseline_hrv
    hrv_score = _clamp(25.0 * min(hrv_ratio, 1.6), 0, 25)

    # 4) 静息心率分（20，相对个人基线）
    if resting_heart_rate <= baseline_rhr:
        rhr_score = 20.0
    else:
        rhr_score = _clamp(20.0 - (resting_heart_rate - baseline_rhr) * 2.0, 0, 20)

    return int(round(_clamp(duration_score + structure_score + hrv_score + rhr_score)))


def status_of(score: int | None) -> str:
    if score is None:
        return "insufficient"
    if score >= SCORE_GOOD:
        return "good"
    if score >= SCORE_MILD:
        return "mild"
    return "severe"


def _complete(row) -> bool:
    if row.source not in {"manual", "healthkit"} or any(
        getattr(row, key) is None or not math.isfinite(getattr(row, key)) for key in MEASUREMENTS
    ):
        return False
    stages = row.deep_sleep_hours + row.core_sleep_hours + row.rem_sleep_hours
    return (
        min(row.deep_sleep_hours, row.core_sleep_hours, row.rem_sleep_hours, row.awake_hours) >= 0
        and 0 < row.total_sleep_hours <= 24
        and row.total_sleep_hours + row.awake_hours <= 24 + ROUNDING_TOLERANCE
        and stages > 0 and abs(stages - row.total_sleep_hours) <= ROUNDING_TOLERANCE
        and 0 < row.avg_hrv <= 1000 and 0 < row.resting_heart_rate <= 300
    )


def assess_nights(records):
    """【可靠性 03｜修正】逐日计算；查询范围、当日及以后的数据不影响此前的基线。"""
    valid = {r.sleep_date: r for r in records if _complete(r)}
    results = {}
    yesterday = timedelta(days=1)
    for row in sorted(records, key=lambda r: r.sleep_date):
        day = row.sleep_date
        baseline = []
        for delta in range(1, BASELINE_DAYS + 1):
            prior = valid.get(day - timedelta(days=delta))
            if prior is not None and prior.source == row.source:
                baseline.append(prior)

        score = None
        if day in valid and len(baseline) >= MIN_BASELINE_NIGHTS:
            score = compute_score(
                row.total_sleep_hours, row.deep_sleep_hours, row.rem_sleep_hours, row.awake_hours,
                row.resting_heart_rate, row.avg_hrv,
                baseline_hrv=sum(r.avg_hrv for r in baseline) / len(baseline),
                baseline_rhr=sum(r.resting_heart_rate for r in baseline) / len(baseline),
            )

        # 只连接相邻、同来源且均可评分的夜晚。最多显示近七日，保证不同查询范围结果一致。
        streak = 0
        if score is not None and score < LOW_SCORE_THRESHOLD:
            prev = valid.get(day - yesterday)
            if prev is not None and prev.source == row.source:
                streak = results[day - yesterday]["consecutive_low_score_days"]
            streak = min(STREAK_WINDOW, streak + 1)

        results[day] = {
            "algorithm_version": ALGORITHM_VERSION,
            "baseline_nights": len(baseline),
            "recovery_score": score,
            "recovery_status": status_of(score),
            "consecutive_low_score_days": streak,
        }
    return results
