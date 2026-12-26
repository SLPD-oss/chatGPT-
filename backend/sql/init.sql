-- ===========================================================
-- FitQuant 数据库初始化脚本
-- 仅用于空库。已有数据库请先备份，再按说明运行增量迁移。
-- 使用方式: mysql -u root < sql/init.sql
-- ===========================================================

CREATE DATABASE IF NOT EXISTS fitquant_db DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE fitquant_db;

-- ===========================================================
-- 1. 用户表
-- ===========================================================
CREATE TABLE IF NOT EXISTS `users` (
  `user_id` char(36) NOT NULL,
  `phone` varchar(20) NOT NULL,
  `password_hash` varchar(128) NOT NULL,
  `nickname` varchar(50) DEFAULT NULL,
  `avatar_url` varchar(256) DEFAULT NULL,
  `identity` enum('beginner','enthusiast','coach') DEFAULT NULL,
  `device_id` varchar(64) DEFAULT NULL,
  `created_at` datetime DEFAULT (now()),
  `updated_at` datetime DEFAULT (now()),
  PRIMARY KEY (`user_id`),
  UNIQUE KEY `ix_users_phone` (`phone`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ===========================================================
-- 2. 身体数据记录表
-- ===========================================================
CREATE TABLE IF NOT EXISTS `body_records` (
  `id` char(36) NOT NULL,
  `user_id` char(36) NOT NULL,
  `height_cm` float NOT NULL,
  `weight_kg` float NOT NULL,
  `age` int NOT NULL,
  `sex` enum('male','female') NOT NULL,
  `chest_cm` float DEFAULT NULL,
  `waist_cm` float DEFAULT NULL,
  `neck_cm` float DEFAULT NULL,
  `hip_cm` float DEFAULT NULL,
  `body_fat_percent` float DEFAULT NULL,
  `activity_level` varchar(20) DEFAULT NULL,
  `recorded_at` datetime(6) NOT NULL,
  `created_at` datetime DEFAULT (now()),
  PRIMARY KEY (`id`),
  KEY `ix_body_records_user_id` (`user_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ===========================================================
-- 3. 饮食记录表
-- ===========================================================
CREATE TABLE IF NOT EXISTS `meal_records` (
  `id` char(36) NOT NULL,
  `user_id` char(36) NOT NULL,
  `food_name` varchar(100) NOT NULL,
  `meal_type` varchar(20) NOT NULL,
  `protein_g` float DEFAULT NULL,
  `fat_g` float DEFAULT NULL,
  `carbs_g` float DEFAULT NULL,
  `fiber_g` float DEFAULT NULL,
  `kcal` float DEFAULT NULL,
  `details` JSON NULL,
  `recorded_at` datetime NOT NULL,
  `created_at` datetime DEFAULT (now()),
  PRIMARY KEY (`id`),
  KEY `ix_meal_records_user_id` (`user_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ===========================================================
-- 4. 训练记录表
-- ===========================================================
CREATE TABLE IF NOT EXISTS `training_records` (
  `id` char(36) NOT NULL,
  `user_id` char(36) NOT NULL,
  `exercise_name` varchar(100) NOT NULL,
  `training_type` varchar(20) NOT NULL,
  `sets` int DEFAULT NULL,
  `reps` int DEFAULT NULL,
  `weight_kg` float DEFAULT NULL,
  `duration_minutes` int DEFAULT NULL,
  `estimated_kcal` float DEFAULT NULL,
  `details` JSON NULL,
  `recorded_at` datetime NOT NULL,
  `created_at` datetime DEFAULT (now()),
  PRIMARY KEY (`id`),
  KEY `ix_training_records_user_id` (`user_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ===========================================================
-- 5. 用药记录表
-- ===========================================================
CREATE TABLE IF NOT EXISTS `drug_records` (
  `id` char(36) NOT NULL,
  `user_id` char(36) NOT NULL,
  `drug_name` varchar(100) NOT NULL,
  `category` varchar(20) DEFAULT NULL,
  `status` varchar(20) DEFAULT NULL,
  `dosage` varchar(50) DEFAULT NULL,
  `unit` varchar(20) DEFAULT NULL,
  `frequency` varchar(50) DEFAULT NULL,
  `notes` TEXT NULL,
  `recorded_at` datetime NOT NULL,
  `created_at` datetime DEFAULT (now()),
  PRIMARY KEY (`id`),
  KEY `ix_drug_records_user_id` (`user_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

-- ===========================================================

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

-- 11. 睡眠记录表（按用户的本地醒来日汇总，每夜 1 条）
-- 说明：recovery_score / consecutive_low_score_days 为派生指标，
--       由后端 sleep_score 算法实时计算，不落库（保持算法可迭代）。
-- ===========================================================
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
