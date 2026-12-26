-- 【可靠性 03｜修正】此路径已停用，避免旧表定义和演示数据覆盖现有记录。
-- 新建数据库只使用 backend/sql/init.sql。已有数据库请在备份后按版本执行 backend/sql/migrations/ 中的升级脚本。
SELECT 'Use backend/sql/init.sql for a new database or backend/sql/migrations/ for upgrades.' AS setup_instructions;
