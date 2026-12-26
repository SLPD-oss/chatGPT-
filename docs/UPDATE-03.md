# FitQuant 可靠性 03 更新报告

本次以 [UI 02 · 0ada363](https://github.com/SLPD-oss/chatGPT-/commit/0ada363e7adbeee05bd8a8f4155a60e9448042d2) 为基线，只更新 `SLPD-oss/chatGPT-` 的 `fitquant-copy` 分支。保留五栏界面和视觉风格，修改 iOS 客户端、FastAPI 后端、MySQL 结构和测试。Xcode 全局搜索 `【可靠性 03｜` 可定位本轮 Swift 中文标注。

**发布前需要配套升级两端并迁移旧库。** 本轮只在隔离环境验证，未部署到线上或操作生产数据。用户升级后需要重新确认协议并登录。原先靠演示登录进入的用户无法用旧凭据恢复会话。

## 用户会看到什么

- 切换账号时清除上一个账号的用药列表。退出、清空业务数据和注销账号有各自的处理范围。网络故障时，不再提示云端操作已经完成。
- 训练和餐食同步保留更多细节。删除已确认的单条记录后，旧批次再上传同一个 ID 不会使它重新出现。身体测量重试也使用原 ID。
- 睡眠页面分别说明缺少记录、资料不足、请求失败和演示模式。可回看旧夜晚，旧分数不会自动成为今天的恢复结论。模拟心率不触发个人运动警告。
- 饮水和补剂按本地日期统计。删餐后重算关联摄入。食物名称匹配失败时保留手动输入。称重曲线与用于计算的档案分别展示，可主动将最近测量用于档案。

## 对照上次审查的 20 项问题

下表按原审查编号列出本轮处理范围。验证结果和仍有限制的场景见后两节。

### P0 · 账号、同步及健康提示

| 编号 | 修正及验收要点 | 审查入口 |
| --- | --- | --- |
| F01 | 取消离线模拟登录。服务端验证可撤销的 24 小时会话和请求所属账号。上一会话迟到的 401 不能登出新账号。 | [身份校验](../backend/app/security.py) · [客户端](../Services/APIClient.swift) |
| F02 | 用药列表、待删除记录及异步响应按账号和会话隔离。归属不明的旧数据维持原状，避免自动划给当前用户。 | [用药存储](../LocalDataManager/DrugDataManager.swift) · [账号存储](../Services/Repository/AccountScopedStore.swift) |
| F03 | 服务端在事务中清理数据，提交成功后才确认。清空保留账号，注销同时删除账号与会话。客户端核对注销回执和当前会话，失败时保留本机数据。 | [清理事务](../backend/app/routers/users.py) · [注销接口](../backend/app/routers/auth.py) · [我的](../MainTab/MineView.swift) |
| F04 | 批量同步同批提交或回滚。客户端核对删除和过期记录等回执，未确认时保留重试依据。身体测量用固定 UUID 和原测量时间重试。拒收未支持的补剂同步字段。 | [同步路由](../backend/app/routers/sync.py) · [回执](../Services/APIModels.swift) · [身体档案](../Services/Repository/BodyDataRepository.swift) |
| F05 | 自动模式仅使用当前有效的睡眠结果。空记录、服务异常、旧缓存和演示数据都不能生成个人恢复结论。 | [睡眠服务](../Services/SleepService.swift) · [恢复页面](../MainTab/SleepRecoveryView.swift) |

### P1 · 记录一致性和计算规则

| 编号 | 修正及验收要点 | 审查入口 |
| --- | --- | --- |
| F06 | 服务端按账号串行处理同步与删除，保留训练、餐食、用药的删除标记，拦截迟到的旧记录。同秒产生的不同 ID 可以并存。 | [写入逻辑](../backend/app/routers/sync.py) · [删除标记](../backend/app/models/sync_tombstone.py) |
| F07 | 最近一晚和历史接口使用同一版本 `sleep-v2`。每晚只取此前 7 天同来源的有效记录作基线，排除当晚和未来数据。缺日会打断连续低分统计。 | [评分](../backend/app/services/sleep_score.py) · [查询](../backend/app/routers/sleep.py) |
| F08 | 目标夜资料完整且基线至少有 3 个完整夜晚才评分。缺少 HRV 等测量时保留空值，零心率等无效输入拒收。 | [输入校验](../backend/app/schemas/sleep.py) · [测试](../backend/tests/test_sleep.py) |
| F09 | 统一 ORM 与 SQL 的账号和睡眠日期唯一约束。旧记录先保留为未复核，重复数据需人工核对。 | [模型](../backend/app/models/sleep_record.py) · [迁移](../backend/sql/migrations/003_sleep.sql) |
| F10 | 新训练重置演示计数。计划分钟数不充当实测时长。删除由模拟心率触发的个人警告和未实际调整计划的成功提示。 | [训练](../MainTab/TrainView.swift) · [睡眠](../MainTab/SleepRecoveryView.swift) |
| F11 | 往返保留组次、辅助肌群、备注、速度、坡度和间歇参数。力量训练展示、保存与上传统一按每组约 2 分钟估算。 | [训练存储](../Services/Repository/TrainingRecordRepository.swift) · [接口模型](../Services/APIModels.swift) |
| F12 | 停止自动生成样例用药。只有「在用」记录参与规则提示，区分服务失败与未命中规则，合并重复提示。 | [用药页](../MainTab/MedicineView.swift) · [规则](../Services/DrugRiskService+API.swift) |
| F13 | 食物名称按 JSON 的 `food_name` 字段发送。匹配到样例后按份量确认，失败保留手动值。 | [饮食](../MainTab/DietView.swift) · [食物接口](../backend/app/routers/food.py) |
| F14 | 两端统一活动系数和营养热量计算，避免糖或训练消耗重复计入。条件不足时不给出个人方案，维生素 D3 的单位和参考值保持一致。 | [本地计算](../Services/PhysiologyCalcTool.swift) · [后端计算](../backend/app/routers/supplement.py) |
| F15 | 饮水和补剂按自然日累计，旧版缺少日期的总量不直接计入今天。餐食保存水、钠、糖、咖啡因等明细，删除后重新汇总。 | [补剂](../MainTab/SupplementView.swift) · [记录](../LocalDataManager/Records.swift) |
| F16 | 按设备本地日界线查询餐食，包含当天起点、排除次日零点。处理 MySQL 秒精度舍入导致的跨日问题。 | [餐食查询](../backend/app/routers/meal.py) · [时间处理](../backend/app/services/record_store.py) |
| F17 | 客户端令牌进钥匙串，账号记录文件启用 iOS 文件保护并排除备份。正式版强制 HTTPS，禁止自动重定向。口令采用 Argon2id，旧摘要在登录验证成功后升级。 | [网络层](../Services/APIClient.swift) · [存储层](../Services/Repository/AccountScopedStore.swift) · [认证](../backend/app/routers/auth.py) |
| F18 | 统一 `hiit` 和 `steadyCardio` 的协议映射。忽略过期分类响应，保留手动选择，跑步机公式仅用于相应器械。 | [动作分类](../Services/WorkoutClassificationService.swift) · [训练页](../MainTab/TrainView.swift) |

### P2 · 展示与能力说明

| 编号 | 修正及验收要点 | 审查入口 |
| --- | --- | --- |
| F19 | 体重趋势与身体档案分别维护。最近称重可主动应用到档案。删除最后一条称重后不再自动生成记录。 | [称重历史](../LocalDataManager/WeightHistoryStore.swift) · [我的](../MainTab/MineView.swift) |
| F20 | 更新协议版本及数据用途说明。明确食品、药品规则与传感器演示的边界，训练历史按实际请求范围筛选。 | [协议](../LaunchFlow/Page1b_AppleAgreementView.swift) · [训练历史](../backend/app/routers/training.py) · [项目说明](../README.md) |

## 验证结果

全部使用虚构账号与合成记录。下列 MySQL 和 Swift 专项检查在云端临时环境完成。仓库中可直接重跑的是 [Python 回归测试](../backend/tests)。

| 检查 | 结果 |
| --- | --- |
| Python 回归 | 25 项通过。使用隔离 SQLite 和应用内请求，涵盖鉴权、注销、同步、睡眠、营养和时间边界。 |
| MySQL 8.4 联调 | 42 次应用内 API 请求通过。4 次并发重放仅保留一条记录。创建、删除、重放旧批次后的记录数依次为 1、0、0。模拟提交失败返回 503 并回滚。注销后从独立连接复查，目标用户在 8 张表均无残留，另一用户数据保留。 |
| 旧库迁移 | 分别从 UI 02 根目录和后端目录两种旧建库脚本开始，增量脚本连续执行两次，原有测试记录保留。另查本地日末最后一秒的微秒边界。 |
| 睡眠一致性 | 原审查样例只有两晚，现显示基线不足。另造至少 3 个完整基线夜晚后，同一目标夜在最近一晚和历史接口均为 76 分。 |
| 营养计算 | 30 岁、男性、70 kg、175 cm、久坐的合成样例，两端输出均为 1514 kcal。按蛋白质 140 g、脂肪 56 g、可消化碳水 100 g、纤维 25 g 核算，合计为 140×4 + 56×9 + 100×4 + 25×2 = 1514。仅作算法一致性检查。 |
| Swift | Linux 下以 Swift 5 模式解析 53 个源文件。使用临时替代组件单独验证登录、过期响应、跨日、删餐、数据读写失败、身体档案、睡眠解码及营养计算。未完成 Apple SDK 编译、签名或设备验证。 |

## 升级与回退

1. 按[后端操作说明](../backend/README.md)停写、备份、在副本演练恢复，核查同一账号同一天的重复睡眠。旧库依次执行 [003_records.sql](../backend/sql/migrations/003_records.sql) 和 [003_sleep.sql](../backend/sql/migrations/003_sleep.sql)。新建空库使用 [backend/sql/init.sql](../backend/sql/init.sql)。
2. 核对旧测试账号、样例用药和睡眠来源。历史样例可能没有来源标识，不能安全地批量删除或当作实测。未复核睡眠保留在库中，暂不显示或评分。旧身体档案缺少可靠时间时，核实后再保存一次。
3. 配置后端 `MYSQL_URL` 和 Xcode 的 `FITQUANT_API_BASE_URL`，使用 HTTPS 根地址。新版客户端和服务端一起切换。先用测试账号完成重新确认协议、登录、同步与注销，再开放真实流量。
4. 升级失败时暂停写入、保存新增数据、按已验证的备份恢复流程回退数据库与配套版本。MySQL 结构修改可能隐式提交，切换 Git 版本无法撤销迁移。

## 发布前仍需确认

- **iOS 设备。** 在 Xcode 构建 Debug 与 Release，复核真机钥匙串、锁屏与重启后的文件保护、HTTPS 配置。用两个测试账号交替登录，覆盖断网删除、重试、旧请求晚到、跨日、时区切换和注销失败。确认 VoiceOver 与大字号下的错误提示可读。
- **多设备。** 本次防止已确认的单条删除被旧批次恢复。普通编辑仍缺少完整的跨设备版本合并。清空数据保留账号，其他设备上的旧副本可能重新上传。退出时若离线，本机凭据立即清除，服务器会话可能持续至到期。独立补剂打卡和饮水计数仍只保存在本机。
- **健康数据。** 7 天内至少 3 个完整夜晚是暂定的产品阈值，尚未经过医学或运动表现验证。分数不能判定是否适合训练。当前未接入 HealthKit 或 watchOS。后续宜先在 iPhone 验证只读授权、来源、醒来日归属与撤权处理，再接入手表训练期间的实时心率和断连恢复。
