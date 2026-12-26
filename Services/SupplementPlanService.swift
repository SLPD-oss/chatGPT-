import Foundation

// MARK: - SupplementPlanService
// 【网络层 | 补剂方案服务】
// 职责：从后端 POST /api/supplement-plan 获取补剂方案。
// 不再包含本地 MockDataSource 降级逻辑。

final class SupplementPlanService {
    static let shared = SupplementPlanService()
    private init() {}

    /// 【可靠性 03｜修正】个人方案不可用时不向 UI 回传带默认数字的示例。
    /// - Parameter body: 用户身体数据
    /// - Returns: SupplementPlanMock
    func fetchPlan(for body: BodyDataModel) async -> SupplementPlanMock? {
        guard let local = PhysiologyCalcTool.targets(for: body) else { return nil }
        do {
            let req = SupplementPlanRequest(
                weight_kg: body.weightKg,
                height_cm: body.heightCm,
                age: body.age,
                sex: body.sex.rawValue,
                body_fat_percent: body.bodyFatPercent,
                activity_level: body.activityLevel.rawValue,
                waist_cm: body.waistCm,
                neck_cm: body.neckCm
            )
            let resp: SupplementPlanResponse = try await APIClient.shared.post(
                "/api/supplement-plan", body: req
            )
            let values = resp.nutrition_targets
            guard abs(resp.protein_target_g - local.proteinG) < 0.01,
                  abs(resp.tdee_kcal - local.dailyKcal - local.baseDeficit) < 0.01,
                  abs(values.daily_kcal - local.dailyKcal) < 0.01,
                  abs(values.protein_g - local.proteinG) < 0.01,
                  abs(values.carbs_g - local.carbsG) < 0.01,
                  abs(values.fat_g - local.fatG) < 0.01,
                  abs(values.fiber_g - local.fiberG) < 0.01 else { return nil }
            return SupplementPlanMock(
                bmi: resp.bmi,
                bmiNote: "BMI \(String(format: "%.1f", resp.bmi)) — 筛查区间：\(resp.bmi_screening_zone)",
                tdeeKcal: resp.tdee_kcal,
                proteinTargetGrams: resp.protein_target_g,
                wheyScoopsReference: resp.whey_scoops_ref,
                creatineMgPerDay: resp.creatine_mg_per_day,
                waterLitersReference: resp.water_liters_ref,
                bodyFat: resp.body_fat_estimate_pct,
                bodyFatNote: resp.body_fat_note,
                nutritionTargets: NutritionTargetsModel(
                    dailyKcal: resp.nutrition_targets.daily_kcal,
                    proteinG: resp.nutrition_targets.protein_g,
                    fatG: resp.nutrition_targets.fat_g,
                    carbsG: resp.nutrition_targets.carbs_g,
                    fiberG: resp.nutrition_targets.fiber_g,
                    baseDeficitKcal: resp.nutrition_targets.base_deficit_kcal
                )
            )
        } catch {
            return nil
        }
    }
}
