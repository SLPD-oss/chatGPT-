-- 【可靠性 03】先备份并选定应用数据库。逐列检查，允许中断后重复执行。

-- 同一秒内先后保存的身体档案也必须能按时间排序。
SET @time_sql = IF(
  EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = DATABASE()
          AND table_name = 'body_records' AND column_name = 'recorded_at' AND datetime_precision = 6),
  'SELECT 1', 'ALTER TABLE body_records MODIFY COLUMN recorded_at DATETIME(6) NOT NULL'
);
PREPARE time_stmt FROM @time_sql;
EXECUTE time_stmt;
DEALLOCATE PREPARE time_stmt;

SET @add_column_sql = IF(
  EXISTS (SELECT 1 FROM information_schema.columns
          WHERE table_schema = DATABASE() AND table_name = 'training_records' AND column_name = 'details'),
  'SELECT 1', 'ALTER TABLE training_records ADD COLUMN details JSON NULL'
);
PREPARE add_column_stmt FROM @add_column_sql;
EXECUTE add_column_stmt;
DEALLOCATE PREPARE add_column_stmt;

SET @add_column_sql = IF(
  EXISTS (SELECT 1 FROM information_schema.columns
          WHERE table_schema = DATABASE() AND table_name = 'meal_records' AND column_name = 'details'),
  'SELECT 1', 'ALTER TABLE meal_records ADD COLUMN details JSON NULL'
);
PREPARE add_column_stmt FROM @add_column_sql;
EXECUTE add_column_stmt;
DEALLOCATE PREPARE add_column_stmt;

SET @add_column_sql = IF(
  EXISTS (SELECT 1 FROM information_schema.columns
          WHERE table_schema = DATABASE() AND table_name = 'drug_records' AND column_name = 'notes'),
  'SELECT 1', 'ALTER TABLE drug_records ADD COLUMN notes TEXT NULL'
);
PREPARE add_column_stmt FROM @add_column_sql;
EXECUTE add_column_stmt;
DEALLOCATE PREPARE add_column_stmt;

-- 可靠性 03。会话只存令牌摘要，已删除记录只存所属账号、分类与 ID。
CREATE TABLE IF NOT EXISTS user_sessions (
  token_hash CHAR(64) PRIMARY KEY,
  user_id CHAR(36) NOT NULL,
  expires_at DATETIME NOT NULL,
  KEY ix_user_sessions_user_id (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS sync_tombstones (
  user_id CHAR(36) NOT NULL,
  kind VARCHAR(12) NOT NULL,
  record_id CHAR(36) NOT NULL,
  PRIMARY KEY (user_id, kind, record_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
