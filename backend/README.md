# FitQuant 后端

使用 Python 3.11+、FastAPI、SQLAlchemy 异步会话与 MySQL。本轮迁移验证使用 MySQL 8.4。下列命令均在 `backend/` 目录执行，数据库账号名称为示例，请按实际授权替换。

## 准备数据库

### 新建空库

```bash
mysql -u schema_admin -p < sql/init.sql
```

[初始化脚本](sql/init.sql)创建 `fitquant_db` 和所需表。脚本不预置账号或业务记录。请自行注册测试用户。

### 升级既有数据库

1. 暂停写入，备份数据库，在隔离副本上先演练升级和恢复。核对目标库名与备份中的用户、训练、餐食、用药、身体及睡眠记录数。
2. 如果已有 `sleep_records` 表，先检查同账号同夜的重复数据。发现重复时先保留原始记录并人工复核归属和来源。唯一索引会阻止重复数据通过迁移。

```sql
SELECT user_id, sleep_date, COUNT(*) AS duplicates
FROM sleep_records
GROUP BY user_id, sleep_date
HAVING COUNT(*) > 1;
```

3. 在停写状态依次执行两个脚本。出现错误请停止并检查表结构。MySQL 的 DDL 可能隐式提交，出错后需核对已生效的步骤。

```bash
mysql -u migration_user -p fitquant_db < sql/migrations/003_records.sql
mysql -u migration_user -p fitquant_db < sql/migrations/003_sleep.sql
```

4. [记录迁移](sql/migrations/003_records.sql)补齐会话、删除标记、训练和餐食详情、药品备注及身体测量时间精度。[睡眠迁移](sql/migrations/003_sleep.sql)兼容缺少睡眠表的旧库，旧夜晚保留为 `input_version=0`，排除在展示与评分之外。同夜重新上报可能返回 409，需先复核来源。禁止批量将历史样例标为实测。
5. 对照备份复核数据，清点原有测试账号与可能混入的样例药品。先在隔离环境完成登录、记录同步、删除、睡眠与回滚验证，再协调部署新客户端与后端。旧端缺少新凭据和同步回执协议。如需回退，暂停写入，保存升级后新增数据，使用已验证的备份恢复并配套回退两端。

服务启动时的 `create_all` 只能补建缺失表，无法升级已有列和索引。请勿对旧库使用空库初始化流程代替迁移。

## 启动服务

```bash
python3 -m venv venv
source venv/bin/activate
python3 -m pip install -r requirements.txt
```

通过运行环境注入 `MYSQL_URL`，格式为 `mysql+aiomysql://USER:PASSWORD@HOST:3306/fitquant_db?charset=utf8mb4`。特殊字符需按 URL 编码。请使用单独的应用账号，避免在代码、日志或提交中包含连接凭据。未设置时默认连接本机 `fitquant` 用户的 `fitquant_db`。

```bash
python3 -m uvicorn app.main:app --host 127.0.0.1 --port 8000
```

在本机打开 [接口文档](http://127.0.0.1:8000/docs)，用 [健康检查](http://127.0.0.1:8000/health)确认数据库可达。线上应由 HTTPS 服务直接转发 API 请求，客户端拒绝重定向。请按[客户端说明](../README.md)配置服务地址。

## 接口约定

- 登录、注册、健康检查可匿名访问。业务请求携带 `Authorization: Bearer <token>`，账号必须与会话匹配。会话有效期为 24 小时，退出可撤销。旧密码在验证成功后升级为 Argon2id。
- 批量同步使用 `POST /api/sync/batch`。调用方需检查业务结果与各类回执，重试时保留原记录 ID。训练、餐食及用药删除会保留标记，独立补剂打卡暂未接入。
- 睡眠按本地醒来日归档。读取时传入 `through_date`，缺少可靠基线时评分为空。409 表示记录冲突，422 表示请求数据无效，503 表示暂时无法确认读写。请先处理冲突再重试。

## 运行回归测试

```bash
python3 -m pip install -r requirements-test.txt
python3 -m unittest discover -s tests -v
```

[测试套件](tests)使用隔离的 SQLite 和应用内请求，覆盖账号、同步、睡眠及营养逻辑。MySQL 锁、时间精度、索引及旧库迁移仍需在独立 MySQL 实例验收。详见[本轮验证和待办](../docs/UPDATE-03.md)。
