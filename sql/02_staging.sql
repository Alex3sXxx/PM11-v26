-- 02_staging.sql
-- Промежуточный слой (TEXT-поля CSV) + журнал import_issue

USE pm11_v26;
SET NAMES utf8mb4;

DROP TABLE IF EXISTS import_issue;
DROP TABLE IF EXISTS stg_orders;
DROP TABLE IF EXISTS stg_users;
DROP TABLE IF EXISTS stg_stock;
DROP TABLE IF EXISTS stg_sizes;
DROP TABLE IF EXISTS stg_products;

CREATE TABLE stg_products (
  stg_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  category TEXT NULL,
  subcategory TEXT NULL,
  image_path TEXT NULL,
  name TEXT NULL,
  manufacturer TEXT NULL,
  description TEXT NULL,
  composition TEXT NULL,
  price TEXT NULL,
  source_file VARCHAR(255) NULL,
  source_row INT NULL,
  PRIMARY KEY (stg_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE stg_sizes (
  stg_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  label TEXT NULL,
  source_file VARCHAR(255) NULL,
  source_row INT NULL,
  PRIMARY KEY (stg_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE stg_stock (
  stg_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  name TEXT NULL,
  manufacturer TEXT NULL,
  size TEXT NULL,
  available TEXT NULL,
  source_file VARCHAR(255) NULL,
  source_row INT NULL,
  PRIMARY KEY (stg_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE stg_users (
  stg_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  last_name TEXT NULL,
  first_name TEXT NULL,
  patronymic TEXT NULL,
  login TEXT NULL,
  role TEXT NULL,
  source_file VARCHAR(255) NULL,
  source_row INT NULL,
  PRIMARY KEY (stg_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE stg_orders (
  stg_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  order_id TEXT NULL,
  ordered_at TEXT NULL,
  full_name TEXT NULL,
  category TEXT NULL,
  name TEXT NULL,
  manufacturer TEXT NULL,
  size TEXT NULL,
  quantity TEXT NULL,
  unit_price TEXT NULL,
  source_file VARCHAR(255) NULL,
  source_row INT NULL,
  PRIMARY KEY (stg_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;

CREATE TABLE import_issue (
  issue_id INT UNSIGNED NOT NULL AUTO_INCREMENT,
  source_file VARCHAR(255) NOT NULL,
  source_row INT NOT NULL,
  issue_code VARCHAR(100) NOT NULL,
  reason VARCHAR(500) NOT NULL,
  disposition VARCHAR(50) NOT NULL,
  old_value TEXT NULL,
  new_value TEXT NULL,
  created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (issue_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin;