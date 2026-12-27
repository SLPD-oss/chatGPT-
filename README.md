# FitQuant 量化补充

FitQuant 用于记录补剂、用药、训练、饮食和身体指标。iOS 客户端采用 SwiftUI，后端采用 FastAPI 和 MySQL。

当前维护分支为 `SLPD-oss/chatGPT-` 的 `fitquant-copy`。当前版本 **1.1.0（构建 2）· 交互 04 · 记录与趋势**。修正饮食和训练的提交提示，「我的」页面可直接打开体重趋势、补录和减脂分析。详见[更新报告](docs/UPDATE-04.md)和[历次更新](CHANGELOG.md)。

> 从可靠性 03 升级到 1.1.0 只需更新 iOS 工程，沿用原服务和数据库。如果仍使用 UI 02 或更早的后端，请先查看[可靠性 03 迁移说明](docs/UPDATE-03.md#升级与回退)。

## 运行项目

1. 依照[后端说明](backend/README.md)准备 Python 3.11+、MySQL 和 `MYSQL_URL`，启动 API。新库需要自行注册账号。
2. 用 Xcode 打开 `量化补充.xcodeproj`，选择 iOS 17 或更高版本的目标设备。Debug 默认从模拟器连接 `http://localhost:8000`。
3. 真机调试请使用设备可访问、证书有效的 HTTPS 服务。在 Target 的 Build Settings 添加用户定义项 `FITQUANT_API_BASE_URL`，填入服务根地址，省略 `/api`。Release 必须配置 HTTPS 地址。Debug 也可通过 Scheme 同名环境变量覆盖，明文仅允许 `localhost` 和 `127.0.0.1`。

## 功能及数据范围

| 入口 | 记录与操作 | 使用时需了解 |
| --- | --- | --- |
| [补剂](MainTab/SupplementView.swift) | 今日摘要、饮水和补剂打卡 | 按本地自然日累计，独立打卡保存在本机 |
| [用药](MainTab/MedicineView.swift) | 药品、状态、备注与删除 | 仅在用记录参与规则提示，药品信息和提示需要自行核实 |
| [训练](MainTab/TrainView.swift) | 训练日历、力量与有氧参数、睡眠恢复 | 训练消耗为估算值，心率仅提供模拟演示 |
| [饮食](MainTab/DietView.swift) | 餐次、营养明细和份量 | 食物名称匹配使用有限样例，录入前请确认数值 |
| [我的](MainTab/MineView.swift) | 身体档案、称重趋势、账号管理 | 「更新体重」同步修改档案，补录历史只改趋势，注销需等待服务端确认 |

业务接口要求有效会话。令牌存入本机钥匙串，按账号保存的本地记录使用 iOS 文件保护。部分记录会先在本机保存，再尝试同步。断网时无法登录，未确认的改动需要联网重试。跨设备同时编辑仍可能冲突，清空服务端数据无法远程擦除其他设备的本地副本。

目前尚未接入 HealthKit、Apple Watch 或实时传感器。睡眠恢复评分、训练消耗、营养建议和用药规则仅供记录与参考，不能用于医疗判断或确认运动安全。

## 维护与许可

[维护约定](AGENTS.md) · [后端与测试](backend/README.md) · [MIT 许可证](LICENSE)
