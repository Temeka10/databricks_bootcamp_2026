-- platform_setup.sql
-- ОДНОРАЗОВИЙ скрипт. НЕ входить у щоденний прогін bronze -> silver -> gold.
-- Виконайте його один раз (і повторно, якщо зміните правила доступу) як
-- адміністратор каталогу: відкрийте у Databricks SQL Editor або імпортуйте
-- як SQL-ноутбук і натисніть Run All.

-- ============================================================
-- 1. MONITORING: таблиця для логування запусків пайплайну
-- ============================================================
CREATE SCHEMA IF NOT EXISTS workspace.monitoring;

CREATE TABLE IF NOT EXISTS workspace.monitoring.pipeline_runs (
    pipeline_name   STRING,
    status          STRING,      -- SUCCESS | FAILED
    started_at      TIMESTAMP,
    ended_at        TIMESTAMP,
    rows_processed  BIGINT,
    error_message   STRING
);

-- ============================================================
-- 2. ACCESS CONTROL: хто які схеми може читати/змінювати
-- ============================================================
-- Групи можна створити тут же командою CREATE GROUP, або в
-- Admin Console -> Identity and access -> Groups (простіше через UI).
-- CREATE GROUP data_engineers;
-- CREATE GROUP analysts;

GRANT USE CATALOG ON CATALOG workspace TO `data_engineers`;
GRANT USE CATALOG ON CATALOG workspace TO `analysts`;

-- Bronze / Silver: тільки інженери - сирі й напівсирі дані нікому іншому не потрібні
GRANT USE SCHEMA, SELECT, MODIFY ON SCHEMA workspace.bronze TO `data_engineers`;
GRANT USE SCHEMA, SELECT, MODIFY ON SCHEMA workspace.silver TO `data_engineers`;

-- Gold: інженери читають/пишуть, аналітики - тільки читають
GRANT USE SCHEMA, SELECT, MODIFY ON SCHEMA workspace.gold TO `data_engineers`;
GRANT USE SCHEMA, SELECT           ON SCHEMA workspace.gold TO `analysts`;

-- ============================================================
-- 3. ROW-LEVEL SECURITY: аналітик бачить рядки тільки своєї країни
-- ============================================================
CREATE SCHEMA IF NOT EXISTS workspace.governance;

-- Довідник "хто за яку країну відповідає" - заповнюєте вручну
CREATE TABLE IF NOT EXISTS workspace.governance.rep_country_map (
    user_email STRING,
    country    STRING
);
-- приклад заповнення (розкоментуйте й підставте реальні значення):
-- INSERT INTO workspace.governance.rep_country_map VALUES ('analyst1@example.com', 'Germany');

CREATE OR REPLACE FUNCTION workspace.governance.country_row_filter(country STRING)
RETURN
  IS_ACCOUNT_GROUP_MEMBER('data_engineers')   -- інженери бачать усе без обмежень
  OR EXISTS (
       SELECT 1 FROM workspace.governance.rep_country_map m
       WHERE m.user_email = current_user() AND m.country = country_row_filter.country
     );

ALTER TABLE workspace.gold.dim_customers
SET ROW FILTER workspace.governance.country_row_filter ON (country);

-- ============================================================
-- 4. COLUMN MASKING: ховаємо дату народження від сторонніх
-- ============================================================
CREATE OR REPLACE FUNCTION workspace.governance.mask_birthdate(birthdate DATE)
RETURN
  CASE
    WHEN IS_ACCOUNT_GROUP_MEMBER('data_engineers') THEN birthdate
    ELSE NULL
  END;

ALTER TABLE workspace.gold.dim_customers
ALTER COLUMN birthdate SET MASK workspace.governance.mask_birthdate;
