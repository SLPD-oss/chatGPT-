-- 【可靠性 03｜修正】MySQL。先备份并选定现有数据库，停写期间执行。
-- 兼容最早的根目录建库脚本，它没有创建睡眠表。
CREATE TABLE IF NOT EXISTS `sleep_records` (
  `id` char(36) NOT NULL,
  `user_id` char(36) NOT NULL,
  `sleep_date` date NOT NULL COMMENT '所属夜晚（按日期归一夜）',
  `total_sleep_hours` float DEFAULT NULL,
  `core_sleep_hours` float DEFAULT NULL,
  `deep_sleep_hours` float DEFAULT NULL,
  `rem_sleep_hours` float DEFAULT NULL,
  `awake_hours` float DEFAULT NULL,
  `resting_heart_rate` int DEFAULT NULL,
  `avg_hrv` int DEFAULT NULL,
  `source` varchar(20) DEFAULT NULL,
  `input_version` smallint NOT NULL DEFAULT 0 COMMENT '0 未复核，1 当前按夜协议',
  `recorded_at` datetime NOT NULL,
  `created_at` datetime DEFAULT (now()),
  PRIMARY KEY (`id`),
  UNIQUE KEY `ix_sleep_records_user_date` (`user_id`, `sleep_date`),
  KEY `ix_sleep_records_user_id` (`user_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- 出现重复行时唯一索引会创建失败；停止升级并人工复核，脚本不删、合并或覆盖睡眠数据。
SELECT user_id, sleep_date, COUNT(*) AS duplicates
FROM sleep_records GROUP BY user_id, sleep_date HAVING COUNT(*) > 1;

SET @sleep_key_sql = IF(
  EXISTS (
    SELECT index_name FROM information_schema.statistics
    WHERE table_schema = DATABASE() AND table_name = 'sleep_records' AND non_unique = 0
    GROUP BY index_name
    HAVING GROUP_CONCAT(column_name ORDER BY seq_in_index) = 'user_id,sleep_date'
  ),
  'SELECT 1', 'ALTER TABLE sleep_records ADD UNIQUE KEY ix_sleep_records_user_date (user_id, sleep_date)'
);
PREPARE sleep_key FROM @sleep_key_sql;
EXECUTE sleep_key;
DEALLOCATE PREPARE sleep_key;

-- 旧记录可能来自带有 healthkit 标签的演示库。保留原始字段，版本 0 不展示或计入基线。
SET @sleep_version_sql = IF(
  EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = DATABASE() AND table_name = 'sleep_records' AND column_name = 'input_version'
  ),
  'SELECT 1', 'ALTER TABLE sleep_records ADD COLUMN input_version SMALLINT NOT NULL DEFAULT 0'
);
PREPARE sleep_version FROM @sleep_version_sql;
EXECUTE sleep_version;
DEALLOCATE PREPARE sleep_version;
ALTER TABLE sleep_records ALTER COLUMN source DROP DEFAULT;
