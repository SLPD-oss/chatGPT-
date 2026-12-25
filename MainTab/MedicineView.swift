import SwiftUI

// MARK: - MedicineView
// Drug record management with 3-state filter and add input card.
// 【UI 01｜更新】搜索只在当前列表内执行，原有账号备份与同步不变。
// //【合规隔离红线】All drug records must include disclaimer about consulting a physician.
// //【合规隔离红线】No dosage recommendations -- user enters their own from a physician.

struct MedicineView: View {
    @StateObject private var drugManager = DrugDataManager.shared
    @State private var selectedStatus: DrugStatus? = nil
    @State private var showAddSheet: Bool = false
    // 新增：药品操作弹窗触发状态
    @State private var selectedRecordForAction: DrugRecordModel? = nil
    // 【本次更新】「一键删除所有药物」二次确认弹窗控制
    @State private var showClearAllConfirm: Bool = false
    @State private var search = ""
    @State private var pendingDelete: DrugRecordModel?

    // 新增数据过滤逻辑，仅渲染药品分类条目，过滤全部补剂类型数据，隔离药品/补剂业务边界
    private var drugOnlyRecords: [DrugRecordModel] {
        drugManager.records.filter { record in
            isDrugCategory(record.category)
        }
    }

    private var filteredRecords: [DrugRecordModel] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return drugOnlyRecords.filter { record in
            (selectedStatus == nil || record.status == selectedStatus)
                && (query.isEmpty || record.drugName.localizedStandardContains(query))
        }
    }

    // 独立数据分类适配层：判断是否为药品分类（非补剂）
    // 远期替换后端RAG下发药品/补剂分类数据，仅修改此函数内部过滤规则
    private func isDrugCategory(_ cat: DrugCategory) -> Bool {
        switch cat {
        case .traditionalChMedicine, .typeA, .typeB, .other:
            return true
        default:
            return false
        }
    }

    var body: some View {
        NavigationStack {
            // 【UI 01｜修正】移除按滚动距离无限上移的固定栏，改为只吸顶筛选行，横屏也能读完列表。
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                    // 【UI 02｜更新】加号只用于登记，删除全部收进清单菜单，保留单条和批量操作的确认。
                    FitHeading(title: "用药记录") {
                        FitIconButton(title: "添加用药记录", icon: "plus", filled: true) { showAddSheet = true }
                    }
                    searchBar
                    Section {
                        recordListView
                        bottomDisclaimer
                    } header: {
                        statusFilters
                    }
                }
                .fitPage()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppleGlassStyle.groupedBackground)
            .toolbar(.hidden, for: .navigationBar)
            .alert("删除这条用药记录？", isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ), presenting: pendingDelete) { record in
                Button("删除", role: .destructive) {
                    drugManager.deleteRecord(record)
                    Task { await drugManager.syncToBackend() }
                }
                Button("取消", role: .cancel) {}
            } message: { record in
                Text("将删除「\(record.drugName)」并同步云端，此操作不可撤销。")
            }
            .sheet(isPresented: $showAddSheet) {
                AddDrugSheet { newRecord in
                    selectedStatus = nil
                    search = ""
                    drugManager.addRecord(newRecord)
                    // 【网络层对接】同步用药记录到后端
                    Task { await drugManager.syncToBackend() }
                }
            }
            .sheet(item: $selectedRecordForAction) { record in
                MedicationOperationPopover(record: record) { action in
                    switch action {
                    case .stop:
                        if let idx = drugManager.records.firstIndex(where: { $0.id == record.id }) {
                            drugManager.records[idx].status = .stopped
                            drugManager.saveToStorage()
                        }
                    case .keepActive:
                        //【修复原有逻辑】已停用药品点击维持按钮自动切回「在用」状态，恢复后药物风险警告正常生效
                        if let idx = drugManager.records.firstIndex(where: { $0.id == record.id }) {
                            drugManager.records[idx].status = .viewing
                            drugManager.saveToStorage()
                        }
                    }
                    selectedRecordForAction = nil
                    // 【网络层对接】同步用药记录到后端
                    Task { await drugManager.syncToBackend() }
                }
            }
            // 【网络层对接】从后端加载用药记录
            .onAppear {
                Task {
                    await loadDrugsFromAPI()
                }
            }
            // 【本次更新】一键删除所有药物：二次确认弹窗
            .alert("删除全部用药记录？", isPresented: $showClearAllConfirm) {
                Button("删除全部", role: .destructive) {
                    confirmClearAllDrugs()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将删除本机全部用药记录并同步云端，此操作不可撤销。删除后药物风险提示将不再生效。")
            }
            // 【删除同步修复】云端同步失败提示（同步成功或墓碑清空后自动消失）
            .alert("云端同步失败", isPresented: Binding(
                get: { drugManager.lastSyncError != nil },
                set: { if !$0 { drugManager.lastSyncError = nil } }
            )) {
                Button("知道了", role: .cancel) { drugManager.lastSyncError = nil }
            } message: {
                Text("用药记录尚未同步到云端，将自动重试。\(drugManager.lastSyncError ?? "")")
            }
        }
    }

    // MARK: - 【本次更新】一键删除所有药物处理
    // 清空本地全部用药记录 → 重置筛选到「全部」→ 同步后端（幂等 upsert 会收敛云端重复）
    private func confirmClearAllDrugs() {
        search = ""
        drugManager.clearAll()
        selectedStatus = nil
        Task { await drugManager.syncToBackend() }
    }

    // 【UI 01｜更新】按药名和状态组合筛选，支持清空搜索；删除全部仍要求二次确认。
    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(AppleGlassStyle.textSecondary)
            TextField("搜索药品", text: $search)
                .submitLabel(.search)
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                }
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 50)
        .background(AppleGlassStyle.background, in: RoundedRectangle(cornerRadius: 16))
    }

    private var statusFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                FilterChip(label: "全部", isSelected: selectedStatus == nil) { selectedStatus = nil }
                ForEach(DrugStatus.allCases) { status in
                    FilterChip(label: status.rawValue, isSelected: selectedStatus == status) {
                        selectedStatus = status
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .background(AppleGlassStyle.groupedBackground)
    }

    @ViewBuilder
    private var recordListView: some View {
        let records = filteredRecords
        if !drugOnlyRecords.isEmpty {
            FitRow {
                Text("药品清单").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            } trailing: {
                HStack(spacing: 4) {
                    Text("\(records.count) 项").font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
                    Menu {
                        Button(role: .destructive) { showClearAllConfirm = true } label: {
                            Label("删除全部用药记录", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("管理用药记录")
                }
            }
        }
        if records.isEmpty {
            if drugOnlyRecords.isEmpty {
                FitEmptyState(icon: "cross.case", title: "暂无用药记录", detail: "点右上角加号记录医生指导下使用的药品。")
            } else {
                FitEmptyState(icon: "magnifyingglass", title: "没有匹配的记录", detail: "换个药名，或查看其他状态的记录。")
                Button("重置筛选") {
                    search = ""
                    selectedStatus = nil
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
        } else {
            LazyVStack(spacing: 0) {
                ForEach(records) { record in
                    if record.id != records.first?.id { Divider().padding(.leading, 52) }
                    Button { selectedRecordForAction = record } label: {
                        DrugRecordRow(record: record)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("查看详情或修改记录状态")
                    .contextMenu {
                        Button(role: .destructive) { pendingDelete = record } label: {
                            Label("删除此记录", systemImage: "trash")
                        }
                    }
                }
            }
            .padding(.horizontal, 16).fitCard(padding: 0)
        }
    }

    private var bottomDisclaimer: some View {
        VStack(spacing: 8) {
            ComplianceText(text: "药品信息仅作个人记录，不构成用药建议。请在专业医师指导下使用任何药品。")
            ComplianceText(text: ComplianceText.localOnlyDisclaimer)
        }
    }

    // 【网络层对接】从后端 API 加载用药记录
    // 【Bug 修复｜数据合并】原实现存在两处缺陷（用药数据膨胀问题的前端放大器）：
    // ① 映射时硬编码 createdAt: Date() 重建时间戳 → 每次拉取后 recorded_at 变化，
    //    使后端幂等键 (user_id, drug_name, recorded_at) 失效，再次同步产生重复；
    // ② 后端非空时整体替换本地 records → 本地未同步的新增记录被覆盖丢失。
    // 修复：解析后端 recorded_at 保留稳定时间戳；record_id 映射为本地 id（打通删除/更新闭环）；
    //       拉取改为按 id 合并（后端记录 upsert 到本地，未同步记录保留）。
    private func loadDrugsFromAPI() async {
        guard let uid = LoginUserStorage.userId, !uid.isEmpty else { return }
        do {
            let resp: DrugListResponse = try await APIClient.shared.get("/api/drug/list?user_id=\(uid)")
            if !resp.records.isEmpty {
                let backendRecords = resp.records.map { item -> DrugRecordModel in
                    DrugRecordModel(
                        id: UUID(uuidString: item.record_id) ?? UUID(),
                        drugName: item.drug_name,
                        category: DrugCategory(rawValue: item.category) ?? .other,
                        status: DrugStatus(rawValue: item.status) ?? .viewing,
                        dosage: item.dosage,
                        unit: item.unit,
                        frequency: item.frequency,
                        createdAt: Self.parseBackendDate(item.recorded_at),
                        notes: ""
                    )
                }
                await MainActor.run {
                    // 【删除同步修复】按 id 合并：后端记录更新/新增到本地，本地未同步记录保留（不再整体替换）。
                    // ① 跳过墓碑：本地已标记删除（pendingDeletes）的记录，即使后端仍返回也忽略，防止「复活」；
                    // ② 匹配升级为 id 或幂等键 (drugName, createdAt 秒级容差)：后端 record_id 解析失败产生
                    //    随机 UUID、或本地新增记录时间戳为纳秒精度时，同一条记录仍能被幂等键命中，避免刷新重复膨胀。
                    let manager = DrugDataManager.shared
                    let pending = manager.pendingDeletes
                    let before = manager.records.count
                    var merged = manager.records
                    for backendRecord in backendRecords {
                        if pending.contains(where: { Self.isSameRecord($0, backendRecord) }) {
                            continue
                        }
                        if let idx = merged.firstIndex(where: { Self.isSameRecord($0, backendRecord) }) {
                            merged[idx] = backendRecord
                        } else {
                            merged.append(backendRecord)
                        }
                    }
                    manager.records = merged
                    manager.saveToStorage()
                    print("[MedicineView] 从后端合并 \(backendRecords.count) 条用药记录（本地原 \(before) 条 → 合并后 \(merged.count) 条）")
                }
            }
        } catch {
            print("[MedicineView] 后端加载用药记录失败: \(error.localizedDescription)")
        }
    }

    /// 判断两条记录是否为同一条：id 相同，或幂等键 (drugName, createdAt) 匹配（秒级容差，兼容本地纳秒精度 vs 后端秒精度）
    private static func isSameRecord(_ a: DrugRecordModel, _ b: DrugRecordModel) -> Bool {
        if a.id == b.id { return true }
        guard a.drugName == b.drugName else { return false }
        return abs(a.createdAt.timeIntervalSince(b.createdAt)) < 1.0
    }

    /// 解析后端 recorded_at（兼容 ISO8601 带时区 / 无时区两种格式），失败回退当前时间
    /// 【重复记录修复】无时区字符串（如 "2026-08-03T05:30:12"）统一按 UTC 解释，
    /// 与后端存储/同步的 recorded_at 语义一致，避免按设备本地时区解析导致幂等键 8 小时错位、记录被当成两条。
    private static func parseBackendDate(_ raw: String) -> Date {
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: raw) { return d }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.timeZone = TimeZone(identifier: "UTC")
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        if let d = fallback.date(from: raw) { return d }
        return Date()
    }
}

// 【UI 01｜修正】分类使用中文显示名称，避免直接暴露接口枚举；不修改编码值。
private extension DrugCategory {
    var recordLabel: String {
        switch self {
        case .typeA: return "A 类"
        case .typeB: return "B 类"
        default: return displayName
        }
    }
}

struct DrugRecordRow: View {
    let record: DrugRecordModel

    // 【UI 02｜更新】展示录入时间和文字状态，不把用药做成达成目标。日期使用同步时保留的 createdAt。
    var body: some View {
        FitRow {
            HStack(spacing: 12) {
                FitBadge(icon: record.category.systemImage,
                         color: record.status == .viewing ? AppleGlassStyle.water : statusColor)
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.drugName).font(.headline)
                    Text("\(record.createdAt, format: .dateTime.month().day()) · \(record.category.recordLabel)")
                        .font(.subheadline).foregroundStyle(AppleGlassStyle.textSecondary)
                    if !record.dosage.isEmpty || !record.frequency.isEmpty {
                        Text([record.dosage.isEmpty ? "" : "\(record.dosage) \(record.unit)", record.frequency]
                            .filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.footnote).foregroundStyle(AppleGlassStyle.textSecondary)
                    }
                }
            }
        } trailing: {
            HStack(spacing: 10) {
                Text(record.status.rawValue)
                    .font(.footnote.bold()).foregroundStyle(AppleGlassStyle.onAction)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(statusColor, in: Capsule())
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(AppleGlassStyle.textSecondary)
            }
        }
        .padding(.vertical, 16)
        .contentShape(Rectangle())
    }

    private var statusColor: Color {
        switch record.status {
        case .viewing: return AppleGlassStyle.mint
        case .syncing: return AppleGlassStyle.amber
        case .stopped: return AppleGlassStyle.textSecondary
        }
    }
}

// MARK: - DrugCategory Color Helper
private func drugCategoryColor(_ cat: DrugCategory) -> Color {
    switch cat {
    case .supplement:            return .mint
    case .prescription:          return .orange
    case .otc:                   return .blue
    case .traditionalChMedicine: return .brown
    case .typeA:                 return .red
    case .typeB:                 return .purple
    case .other:                 return .gray
    }
}

// MARK: - AddDrugSheet
struct AddDrugSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var drugName: String = ""
    @State private var category: DrugCategory = .other
    @State private var dosage: String = ""
    @State private var unit: String = "mg"
    @State private var frequency: String = ""
    @State private var notes: String = ""
    @State private var status: DrugStatus = .viewing

    // 【网络层对接】药品完整查询结果（含风险标签、处方标志）
    @State private var drugLookupResult: DrugLookupResponse? = nil

    var onSave: (DrugRecordModel) -> Void

    // 【药物搜索】应用目录条目：填充分类 + 展示运动建议
    private func applyCatalogEntry(_ entry: DrugCatalogEntry) {
        drugName = entry.name
        if let cat = DrugCategory(rawValue: entry.category) {
            category = cat
        }
        selectedCatalogEntry = entry
        drugLookupResult = nil
    }

    // 修改：删除补剂、处方药、非处方药3个选项，仅保留中药、TabA、TabB、其他
    private let drugCategoryOptions: [DrugCategory] = [.traditionalChMedicine, .typeA, .typeB, .other]

    // 【解耦改动】drugKeywordMap + autoDetectMedicationType 迁移至 DrugClassificationService
    private let drugClassService = DrugClassificationService()
    // 【药物搜索】本地药物目录服务（离线模糊搜索，名称/别名匹配）
    private let catalogService = DrugCatalogService.shared

    // 【药物搜索】搜索匹配结果 + 当前选中的目录条目
    @State private var searchResults: [DrugCatalogEntry] = []
    @State private var selectedCatalogEntry: DrugCatalogEntry? = nil
    // 【自动选中】用户是否手动改过分类（手动改过后，搜索命中不再自动覆盖分类）
    @State private var userManuallyChangedCategory = false

    // 【药物搜索】应用目录条目：填充分类 + 展示运动建议
    // preserveManual: true 时尊重用户手动改过的分类（不覆盖）
    private func applyCatalogEntry(_ entry: DrugCatalogEntry, preserveManual: Bool = false) {
        if let cat = DrugCategory(rawValue: entry.category), !(preserveManual && userManuallyChangedCategory) {
            category = cat
        }
        selectedCatalogEntry = entry
        drugLookupResult = nil
    }
    /// 【自动选中】搜索命中时应用分类与建议（不自动回填药名，避免打断输入）
    private func autoApplyFirstMatch(_ entries: [DrugCatalogEntry]) {
        guard let first = entries.first else { return }
        applyCatalogEntry(first, preserveManual: true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("药品名称", text: $drugName)
                        // 【药物搜索】输入变化：重置选择与后端查询，实时本地搜索
                        // 【自动选中】有命中即自动应用分类/建议；未命中才保留手动 Picker 兜底
                        .onChange(of: drugName) { _, newValue in
                            selectedCatalogEntry = nil
                            drugLookupResult = nil
                            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else {
                                searchResults = []
                                userManuallyChangedCategory = false
                                return
                            }
                            let matches = catalogService.search(keyword: trimmed)
                            searchResults = matches
                            // 名称精确命中目录 → 自动回填药名 + 分类
                            if let exact = catalogService.entry(named: trimmed) {
                                drugName = exact.name
                                applyCatalogEntry(exact)
                                searchResults = []
                            } else if !matches.isEmpty {
                                // 模糊命中 → 自动选中第一个匹配项的分类与建议（不打断输入）
                                autoApplyFirstMatch(matches)
                            } else {
                                // 未命中目录 → 后端 lookup 增强识别
                                Task {
                                    if let result = await drugClassService.lookupFromAPI(drugName: newValue) {
                                        await MainActor.run {
                                            drugLookupResult = result
                                            if let detected = DrugCategory(rawValue: result.category) {
                                                category = detected
                                            }
                                        }
                                    }
                                }
                            }
                        }

                    // 【药物搜索】液态玻璃浮层列表（点选自动填充）
                    if !searchResults.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(searchResults.enumerated()), id: \.element.id) { index, entry in
                                Button {
                                    drugName = entry.name
                                    applyCatalogEntry(entry)
                                    searchResults = []
                                } label: {
                                    HStack(spacing: AppleGlassStyle.spacingSM) {
                                        Image(systemName: entry.isDrugCategory ? "pill.fill" : "leaf.fill")
                                            .font(.caption)
                                            .foregroundColor(entry.riskColor)
                                            .frame(width: 24)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.name)
                                                .font(.body.weight(.medium))
                                                .foregroundColor(AppleGlassStyle.textPrimary)
                                            if !entry.aliases.isEmpty {
                                                Text(entry.aliases.joined(separator: " / "))
                                                    .font(.caption2)
                                                    .foregroundColor(AppleGlassStyle.textTertiary)
                                            }
                                        }
                                        Spacer()
                                        Text(entry.riskLabel)
                                            .font(.caption2.weight(.medium))
                                            .foregroundColor(entry.riskColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(entry.riskColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                                    }
                                    .padding(.vertical, AppleGlassStyle.spacingXS)
                                    .padding(.horizontal, AppleGlassStyle.spacingSM)
                                }
                                .buttonStyle(.plain)
                                if index < searchResults.count - 1 {
                                    Divider().opacity(0.3).padding(.leading, AppleGlassStyle.spacingMD)
                                }
                            }
                        }
                        .background(
                            AppleGlassStyle.ultraThin,
                            in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusLarge)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusLarge)
                                .strokeBorder(AppleGlassStyle.textTertiary.opacity(0.25), lineWidth: 0.5)
                                // 【修复】描边不拦截列表项点击
                                .allowsHitTesting(false)
                        )
                        .shadow(color: .black.opacity(0.06), radius: 12, y: 4)
                        .padding(.vertical, AppleGlassStyle.spacingXS)
                    }

                    // 【运动建议】命中目录条目的运动建议提示卡
                    if let entry = selectedCatalogEntry, !entry.suggestion.isEmpty {
                        HStack(alignment: .top, spacing: AppleGlassStyle.spacingSM) {
                            Image(systemName: "figure.strengthtraining.traditional")
                                .font(.callout)
                                .foregroundColor(entry.riskColor)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("运动建议 · \(entry.riskLabel)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(entry.riskColor)
                                Text(entry.suggestion)
                                    .font(.caption2)
                                    .foregroundColor(AppleGlassStyle.textSecondary)
                                if !entry.affectedParts.isEmpty {
                                    Text("重点关注：\(entry.affectedParts.joined(separator: "、"))")
                                        .font(.caption2)
                                        .foregroundColor(AppleGlassStyle.textTertiary)
                                }
                            }
                            Spacer()
                        }
                        .padding(AppleGlassStyle.spacingSM)
                        .background(entry.riskColor.opacity(0.08), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))
                    }

                    // 【自动选中】Picker 用中间绑定：用户手动选择才置位保护标记，
                    // 程序自动填充（applyCatalogEntry）直接写 category，不触发标记
                    Picker("类别", selection: Binding(
                        get: { category },
                        set: { newValue in
                            category = newValue
                            userManuallyChangedCategory = true
                        }
                    )) {
                        ForEach(drugCategoryOptions, id: \.self) { cat in // 修改：仅遍历保留的4个分类选项
                            Label(cat.recordLabel, systemImage: cat.systemImage)
                                .tag(cat)
                        }
                    }

                    // 【网络层对接】药品风险标签展示
                    if let result = drugLookupResult {
                        if result.is_prescription {
                            HStack {
                                Image(systemName: "prescription")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                Text("处方药")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                        if !result.risk_tags.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(result.risk_tags, id: \.self) { tag in
                                    Text(tag)
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.red.opacity(0.1))
                                        .foregroundStyle(.red)
                                        .cornerRadius(4)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section("用量信息") {
                    HStack {
                        TextField("剂量", text: $dosage)
                            .keyboardType(.decimalPad)
                        Picker("单位", selection: $unit) {
                            Text("mg").tag("mg")
                            Text("g").tag("g")
                            Text("mcg").tag("mcg")
                            Text("IU").tag("IU")
                            Text("片").tag("片")
                            Text("粒").tag("粒")
                            Text("ml").tag("ml")
                        }
                    }
                    TextField("频率（如：每日1次）", text: $frequency)
                }

                Section("状态") {
                    Picker("使用状态", selection: $status) {
                        ForEach(DrugStatus.allCases, id: \.self) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section("备注") {
                    TextField("备注（可选）", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }

                // //【合规隔离红线】Disclaimer within the add form itself.
                Section {
                    ComplianceText(text: "请确保您录入的药品信息来源于专业医师的建议。本应用仅提供记录功能。", showIcon: false)
                }
            }
            .navigationTitle("添加用药记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let record = DrugRecordModel(
                            drugName: drugName,
                            category: category,
                            status: status,
                            dosage: dosage,
                            unit: unit,
                            frequency: frequency,
                            createdAt: Date(),
                            notes: notes
                        )
                        onSave(record)
                        dismiss()
                    }
                    .disabled(drugName.isEmpty)
                }
            }
        }
    }
}

// MARK: - Preview

// MARK: - 新增：药品操作弹窗视图
// 复用项目AppleGlassStyle统一UI规范，提供查看详情、停用药品、维持在用三个操作选项
// 远期兼容：TabB药物 → .stop 时同步通知训练页肌腱风险校验逻辑，无需重构弹窗

enum MedicationAction {
    case stop       // 停用药品
    case keepActive // 维持在用：已停用药品点击此按钮自动切回「在用」状态
}

struct MedicationOperationPopover: View {
    let record: DrugRecordModel
    let onAction: (MedicationAction) -> Void
    @Environment(\.dismiss) private var dismiss

    // 【UI 01｜修正】原弹窗没有导航容器，详情链接无法跳转。改用独立详情页，状态操作明确只改变记录。
    @State private var showDetail = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DrugRecordRow(record: record)
                if !record.notes.isEmpty { Text(record.notes).font(.body) }
                Button { showDetail = true } label: {
                    Label("查看药品详情", systemImage: "doc.text.magnifyingglass")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                Divider()
                if record.status != .viewing {
                    Button { onAction(.keepActive) } label: {
                        Label("标为在用", systemImage: "checkmark.circle")
                    }
                    .buttonStyle(FitPrimaryButtonStyle())
                }
                if record.status != .stopped {
                    Button { onAction(.stop) } label: {
                        Label("标为已停用", systemImage: "pause.circle")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                ComplianceText(text: ComplianceText.alertDisclaimerPrefix)
                Button("关闭") { dismiss() }.frame(maxWidth: .infinity, minHeight: 44)
            }
            .fitPage()
        }
        .background(AppleGlassStyle.groupedBackground)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showDetail) { MedicationDetailView(record: record) }
    }
}

struct DrugDetailInfoRow: View {
    let icon: String
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: AppleGlassStyle.spacingSM) {
            Image(systemName: icon)
                .font(.callout)
                .foregroundColor(AppleGlassStyle.textTertiary)
                .frame(width: 20)
            Text(label)
                .font(.subheadline)
                .foregroundColor(AppleGlassStyle.textSecondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppleGlassStyle.textPrimary)
        }
    }
}

// MARK: - 新增：药品详情页

struct MedicationDetailView: View {
    let record: DrugRecordModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            // 【UI 01｜修正】药品详情允许滚动，较长的备注和免责声明不再互相挤压。
            ScrollView {
                // 药品摘要卡片
                VStack(spacing: AppleGlassStyle.spacingSM) {
                    HStack(spacing: AppleGlassStyle.spacingSM) {
                        Image(systemName: record.category.systemImage)
                            .font(.title)
                            .foregroundStyle(drugCategoryColor(record.category))
                            .frame(width: 52, height: 52)
                            .background(drugCategoryColor(record.category).opacity(0.1), in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusSmall))

                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.drugName)
                                .font(.title2.weight(.bold))
                                .foregroundColor(AppleGlassStyle.textPrimary)
                            HStack(spacing: 8) {
                                Text(record.category.recordLabel)
                                    .font(.caption)
                                    .foregroundColor(drugCategoryColor(record.category))
                                Text(record.status.rawValue)
                                    .font(.caption)
                                    .foregroundColor(statusColor)
                            }
                        }
                        Spacer()
                    }
                    .padding(AppleGlassStyle.spacingSM)
                }
                .padding(AppleGlassStyle.spacingSM)
                .background(AppleGlassStyle.thin, in: RoundedRectangle(cornerRadius: AppleGlassStyle.cornerRadiusMedium))
                .padding(AppleGlassStyle.spacingSM)

                // 详细信息列表
                Group {
                    DrugDetailInfoRow(icon: "pills.fill", label: "剂量", value: "\(record.dosage) \(record.unit)")
                    DrugDetailInfoRow(icon: "clock.fill", label: "频率", value: record.frequency.isEmpty ? "未设置" : record.frequency)
                    DrugDetailInfoRow(icon: "calendar", label: "录入日期", value: formattedDetailDate)
                    if !record.notes.isEmpty {
                        DrugDetailInfoRow(icon: "note.text", label: "备注", value: record.notes)
                    }
                }
                .padding(.horizontal, AppleGlassStyle.spacingSM)

                // 合规免责
                VStack(spacing: AppleGlassStyle.spacingXS) {
                    ComplianceText(text: "【合规隔离红线】以上信息仅作个人记录用途，不构成任何用药建议。请在专业医师指导下使用药品。")
                }
                .padding(AppleGlassStyle.spacingSM)
            }
            .background(AppleGlassStyle.groupedBackground)
            .navigationTitle("药品详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private var formattedDetailDate: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f.string(from: record.createdAt)
    }

    private var statusColor: Color {
        switch record.status {
        case .viewing: return .green
        case .syncing: return .orange
        case .stopped: return .gray
        }
    }
}

// MARK: - Preview

#Preview {
    MedicineView()
}
