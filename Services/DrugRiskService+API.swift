import Foundation

extension DrugRiskService {
    // 【可靠性 03｜修正】只有已确认在用的药品参与检查；服务不可用不能等同于未命中。
    enum Check { case unavailable, matched, notMatched, noActiveRecords }

    @MainActor
    func tendonRisk() async -> Check {
        let names = Set(DrugDataManager.shared.records.filter { $0.status == .viewing && !$0.isDeleted }
            .map { $0.drugName.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        guard !names.isEmpty else { return .noActiveRecords }
        let drugs = names.map { ActiveDrugItem(drug_name: $0, dosage: "", unit: "", frequency: "") }
        let req = DrugRiskCheckRequest(active_drugs: drugs, training_type: "strength", target_muscle_groups: [])
        do {
            let resp: DrugRiskCheckResponse = try await APIClient.shared.post("/api/drug/risk-check", body: req)
            return resp.has_risk ? .matched : .notMatched
        } catch {
            return .unavailable
        }
    }
}
