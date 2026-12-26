"""本地规则与食品示例库。不提供身份或用户记录的模拟回退。"""


def _bmi(weight_kg, height_cm):
    h = height_cm / 100
    return round(weight_kg / (h * h), 1)


def _bmr(sex, weight_kg, height_cm, age):
    base = 10 * weight_kg + 6.25 * height_cm - 5 * age
    return base + 5 if sex == "male" else base - 161


def _bmi_zone(bmi):
    if bmi < 18.5: return "偏瘦"
    if bmi < 24: return "正常"
    if bmi < 28: return "偏胖"
    return "肥胖"


def mock_supplement_plan(weight_kg, height_cm, age, sex, body_fat_percent, activity_level, waist_cm, neck_cm):
    # 【可靠性 03｜修正】与 Swift 共用计算口径，活动系数已含日常训练。
    from app.schemas.supplement import ACTIVITY_FACTORS
    bmi = _bmi(weight_kg, height_cm)
    bmr = _bmr(sex, weight_kg, height_cm, age)
    tdee = bmr * ACTIVITY_FACTORS[activity_level]
    protein_g = weight_kg * 2.0
    fiber_g = 25.0
    fixed = protein_g * 4 + fiber_g * 2 + 100 * 4
    daily_kcal = max(tdee - 600, 1200, fixed / 0.75, fixed + weight_kg * 0.8 * 9)
    if bmr <= 0 or daily_kcal > tdee:
        return None  # 现有下限与预计消耗冲突，暂停个性化估算。
    fat_g = max(daily_kcal * 0.25 / 9, weight_kg * 0.8)
    carbs_g = (daily_kcal - protein_g * 4 - fat_g * 9 - fiber_g * 2) / 4

    return {
        "bmi": bmi,
        "bmi_screening_zone": _bmi_zone(bmi),
        "tdee_kcal": float(tdee),
        "bmr_kcal": bmr,
        "protein_target_g": protein_g,
        "protein_note": "2.0 g/kg 体重 · 仅为记录参考",
        "whey_scoops_ref": round(protein_g / 30, 1),
        "creatine_mg_per_day": 5000,
        "creatine_note": "单水肌酸维持期推荐 5g/日",
        "vitamin_d3_iu_per_day": 800,
        "fish_oil_mg_per_day": min(round(weight_kg * 30), 2000),
        "water_liters_ref": round(weight_kg * 0.033, 1),
        "body_fat_estimate_pct": body_fat_percent,
        "body_fat_note": "来自身体档案",
        "nutrition_targets": {
            "daily_kcal": float(daily_kcal),
            "protein_g": protein_g,
            "fat_g": fat_g,
            "carbs_g": float(carbs_g),
            "fiber_g": float(fiber_g),
            "base_deficit_kcal": tdee - daily_kcal,
        },
        "literature_refs": [],
    }


def mock_food_recognition(food_name):
    """根据食物名称关键词返回模拟营养素数据"""
    name = food_name.strip()
    mapping = {
        "鸡胸": {"protein_g": 31, "fat_g": 3.6, "carbs_g": 0, "fiber_g": 0, "kcal": 165, "sodium_mg": 74, "sugar_g": 0,
                 "confidence": 0.95, "display_name": "鸡胸肉（熟）"},
        "牛肉": {"protein_g": 26, "fat_g": 15, "carbs_g": 0, "fiber_g": 0, "kcal": 239, "sodium_mg": 72, "sugar_g": 0,
                 "confidence": 0.93, "display_name": "牛肉（瘦）"},
        "米饭": {"protein_g": 2.6, "fat_g": 0.3, "carbs_g": 28, "fiber_g": 0.1, "kcal": 116, "sodium_mg": 1, "sugar_g": 0,
                 "confidence": 0.90, "display_name": "白米饭"},
        "西兰花": {"protein_g": 2.8, "fat_g": 0.4, "carbs_g": 7, "fiber_g": 2.6, "kcal": 34, "sodium_mg": 33, "sugar_g": 1.7,
                   "confidence": 0.88, "display_name": "西兰花（熟）"},
        "鸡蛋": {"protein_g": 13, "fat_g": 11, "carbs_g": 1.1, "fiber_g": 0, "kcal": 155, "sodium_mg": 62, "sugar_g": 1.1,
                 "confidence": 0.96, "display_name": "鸡蛋（煮）"},
        "牛奶": {"protein_g": 3, "fat_g": 3.2, "carbs_g": 4.8, "fiber_g": 0, "kcal": 60, "sodium_mg": 45, "sugar_g": 4.8,
                 "confidence": 0.94, "display_name": "全脂牛奶"},
        "苹果": {"protein_g": 0.3, "fat_g": 0.2, "carbs_g": 14, "fiber_g": 2.4, "kcal": 52, "sodium_mg": 1, "sugar_g": 10,
                 "confidence": 0.92, "display_name": "苹果"},
        "面包": {"protein_g": 9, "fat_g": 2.5, "carbs_g": 49, "fiber_g": 6, "kcal": 250, "sodium_mg": 400, "sugar_g": 5,
                 "confidence": 0.87, "display_name": "全麦面包"},
    }
    for keyword, data in mapping.items():
        if name in (keyword, data["display_name"]):
            return {
                "food_name": data["display_name"],
                "confidence": data["confidence"],
                "serving_size_g": 100,
                "nutrition_per_100g": {
                    "protein_g": data["protein_g"],
                    "fat_g": data["fat_g"],
                    "carbs_g": max(0, data["carbs_g"] - data["fiber_g"]),
                    "fiber_g": data["fiber_g"],
                    "kcal": (data["protein_g"] * 4 + data["fat_g"] * 9
                             + max(0, data["carbs_g"] - data["fiber_g"]) * 4 + data["fiber_g"] * 2),
                    "sodium_mg": data["sodium_mg"],
                    "sugar_g": data["sugar_g"],
                },
                "possible_alternatives": [],
                "allergen_warnings": [],
            }
    # 【可靠性 03｜修正】未收录的食物明确返回无匹配，保留用户的录入草稿。
    return None


def mock_drug_lookup(drug_name):
    """根据药品名称返回模拟分类数据"""
    name = drug_name.strip()
    mapping = {
        "左氧氟沙星": {"category": "typeB", "display": "处方药（运动高风险）", "prescription": True, "tags": ["喹诺酮类", "肌腱损伤高风险"]},
        "布洛芬": {"category": "typeA", "display": "非处方药", "prescription": False, "tags": ["NSAIDs", "低运动风险"]},
        "六味地黄丸": {"category": "traditionalChMedicine", "display": "中药", "prescription": False, "tags": ["中药", "低运动风险"]},
        "阿托伐他汀": {"category": "typeB", "display": "处方药（运动高风险）", "prescription": True, "tags": ["他汀类", "肌肉损伤风险"]},
    }
    for keyword, data in mapping.items():
        if keyword in name:
            return {
                "drug_name": name,
                "category": data["category"],
                "category_display": data["display"],
                "aliases": [],
                "common_dosage": "",
                "common_unit": "mg",
                "is_prescription": data["prescription"],
                "risk_tags": data["tags"],
                "from_database": "内置名称映射，未核验药品数据库",
            }
    return {
        "drug_name": name,
        "category": "other",
        "category_display": "其他",
        "aliases": [],
        "common_dosage": "",
        "common_unit": "mg",
        "is_prescription": None,
        "risk_tags": [],
        "from_database": "内置名称映射，未核验药品数据库",
    }


def mock_drug_risk_check(drug_names):
    """模拟药物-运动风险校验"""
    high_risk_quinolones = ["左氧氟沙星", "氧氟沙星", "环丙沙星", "莫西沙星", "诺氟沙星"]
    risks = []
    for name in dict.fromkeys(drug_names):
        for q in high_risk_quinolones:
            if q in name:
                risks.append({
                    "drug_name": name,
                    "risk_level": "high",
                    "risk_description": f"喹诺酮类抗生素({q})与肌腱炎、肌腱撕裂风险上升存在关联（依据 FDA 安全警告），高强度抗阻训练可能加重此类风险，建议降低大重量推拉动作负荷",
                    "affected_body_parts": ["肩袖肌腱", "跟腱"],
                    "suggestion": "建议暂时降低大重量推拉抗阻训练负荷，待药物停用后逐步恢复原有强度",
                    "literature_refs": [{"title": "FDA 喹诺酮安全警告", "url": "https://www.fda.gov/drugs/drug-safety-and-availability"}],
                })
                break  # 一个药名只取首个最长匹配
    return {"has_risk": len(risks) > 0, "risks": risks}


def mock_workout_classify(action_name):
    """模拟训练动作分类（动作库与前端 Services/WorkoutCatalog.swift 目录对齐）"""
    name = action_name.strip()

    # 力量动作库: (主要肌群, 细分选项, 每分钟消耗kcal)
    # 注意：按「更具体的关键词在前」排序，子串匹配时优先命中更精确的动作
    strength_map = {
        "上斜卧推": ("chest", ["上胸", "中胸（厚度）"], 5.0),
        "哑铃卧推": ("chest", ["中胸（厚度）", "下胸"], 5.0),
        "杠铃卧推": ("chest", ["上胸", "中胸（厚度）", "下胸"], 5.2),
        "卧推": ("chest", ["上胸", "中胸（厚度）", "下胸"], 5.2),
        "深蹲": ("legs", ["股四头肌", "臀大肌"], 6.5),
        "硬拉": ("back", ["背阔肌", "竖脊肌", "臀大肌"], 7.0),
        "杠铃划船": ("back", ["背阔肌", "菱形肌"], 5.0),
        "哑铃划船": ("back", ["背阔肌", "菱形肌"], 4.8),
        "坐姿划船": ("back", ["背阔肌", "菱形肌"], 4.5),
        "划船": ("back", ["背阔肌", "菱形肌"], 5.0),
        "引体向上": ("back", ["背阔肌", "肱二头肌"], 5.5),
        "高位下拉": ("back", ["背阔肌"], 4.8),
        "哑铃推举": ("shoulders", ["前束", "中束"], 4.6),
        "推举": ("shoulders", ["前束", "中束"], 4.8),
        "侧平举": ("shoulders", ["中束"], 3.5),
        "弯举": ("arms", ["肱二头肌"], 3.2),
        "臂屈伸": ("arms", ["肱三头肌"], 4.0),
        "卷腹": ("core", ["上腹", "下腹"], 3.0),
    }
    # 有氧动作库: (主要肌群, 细分, 有氧子类型, 手腕风险)
    cardio_map = {
        "动感单车": ("全身", [], "steadyCardio", False),
        "慢跑": ("全身", [], "steadyCardio", False),
        "跑步机": ("全身", [], "steadyCardio", False),
        "椭圆机": ("全身", [], "steadyCardio", False),
        "波比跳": ("全身", [], "hiit", False),
        "跳绳": ("全身", [], "hiit", False),
        "hiit": ("全身", [], "hiit", False),
        "登山跑": ("核心", ["核心"], "hiit", True),
        "平板支撑": ("核心", ["核心"], "hiit", True),
    }

    # 先匹配力量动作
    for keyword, (group, subs, kcal) in strength_map.items():
        if keyword in name.lower():
            return {
                "action_name": name,
                "training_type": "strength",
                "aerobic_sub_type": None,
                "primary_muscle_group": group,
                "secondary_muscle_groups": subs,
                "sub_muscle_options": subs if subs else [],
                "is_high_risk_wrist": False,
                "estimated_kcal_per_min": kcal,
                "common_equipment": ["杠铃", "哑铃"],
                "difficulty": "intermediate",
            }

    # 再匹配有氧动作
    for keyword, (group, subs, sub_type, wrist_risk) in cardio_map.items():
        if keyword in name.lower():
            return {
                "action_name": name,
                "training_type": "cardio",
                "aerobic_sub_type": sub_type,
                "primary_muscle_group": group,
                "secondary_muscle_groups": subs,
                "sub_muscle_options": [],
                "is_high_risk_wrist": wrist_risk,
                "estimated_kcal_per_min": 8.0 if sub_type == "hiit" else 5.0,
                "common_equipment": [keyword] if keyword in ("跑步机", "动感单车", "椭圆机") else [],
                "difficulty": "intermediate",
            }

    # 默认返回
    return {
        "action_name": name,
        "training_type": "strength",
        "aerobic_sub_type": None,
        "primary_muscle_group": "全身",
        "secondary_muscle_groups": [],
        "sub_muscle_options": [],
        "is_high_risk_wrist": False,
        "estimated_kcal_per_min": 5.0,
        "common_equipment": [],
        "difficulty": "beginner",
    }
