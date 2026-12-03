-- READ ONLY. Prepared for an authorized DBA; NOT executed against Azure.
-- Run using a read-only account on the verified `schoolsync` database.
-- No OTPs, password hashes, names, emails, connection strings or keys are returned.
-- If a referenced table/column is absent, stop and review the schema privately.

SELECT VERSION() AS mysql_version, DATABASE() AS selected_database,
       @@sql_mode AS sql_mode, @@character_set_server AS server_character_set,
       @@collation_server AS server_collation;

SELECT TABLE_SCHEMA, TABLE_NAME, ENGINE, TABLE_ROWS AS estimated_rows,
       DATA_LENGTH, INDEX_LENGTH
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'schoolsync' AND TABLE_NAME = 'otp_codes';

SELECT COLUMN_NAME, COLUMN_TYPE, IS_NULLABLE,
       CHARACTER_MAXIMUM_LENGTH, CHARACTER_OCTET_LENGTH,
       CHARACTER_SET_NAME, COLLATION_NAME,
       (COLUMN_DEFAULT IS NOT NULL) AS has_custom_default,
       (COLUMN_COMMENT <> '') AS has_comment, EXTRA
FROM information_schema.COLUMNS
WHERE TABLE_SCHEMA = 'schoolsync' AND TABLE_NAME = 'otp_codes'
ORDER BY ORDINAL_POSITION;

SELECT COUNT(*) AS otp_rows,
       COALESCE(MAX(CHAR_LENGTH(code)), 0) AS maximum_code_characters,
       COALESCE(SUM(code IS NULL), 0) AS null_code_rows,
       COALESCE(SUM(CHAR_LENGTH(code) > 64), 0) AS rows_wider_than_target,
       COALESCE(SUM(code REGEXP '^[0-9a-f]{64}$'), 0) AS sha256_shaped_rows
FROM schoolsync.otp_codes;

SELECT INDEX_NAME, NON_UNIQUE, SEQ_IN_INDEX, COLUMN_NAME, SUB_PART
FROM information_schema.STATISTICS
WHERE TABLE_SCHEMA = 'schoolsync' AND TABLE_NAME = 'otp_codes'
ORDER BY INDEX_NAME, SEQ_IN_INDEX;

SELECT TABLE_NAME
FROM information_schema.TABLES
WHERE TABLE_SCHEMA = 'schoolsync'
  AND TABLE_NAME IN (
    'schools', 'users', 'user_roles', 'otp_codes', 'activity_log',
    'finance_office', 'student_fees', 'teacher_payroll_profiles',
    'teacher_leave_requests', 'payroll_runs', 'payroll_items',
    'admission_applications', 'admission_documents', 'admission_audit_log'
  )
ORDER BY TABLE_NAME;

-- A nonzero legacy count means startup migration 011 may change account access.
SELECT user_type, is_active, COUNT(*) AS account_count
FROM schoolsync.users
GROUP BY user_type, is_active;

-- Prefix/shape screening only, not proof of password strength or hash validity.
SELECT COUNT(*) AS active_accounts,
       COALESCE(SUM(password NOT REGEXP '^[$]2[aby][$][0-9]{2}[$]'), 0)
         AS active_accounts_without_bcrypt_prefix
FROM schoolsync.users
WHERE is_active = 1;
