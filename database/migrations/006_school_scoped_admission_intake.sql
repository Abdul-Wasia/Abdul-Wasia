-- Give each school an independent admission intake setting.
-- Preserve the existing singleton's state for the default school (id=1).

ALTER TABLE admission_intake
    ADD COLUMN school_id INT NOT NULL DEFAULT 1 AFTER id;

ALTER TABLE admission_intake
    DROP PRIMARY KEY,
    MODIFY COLUMN id INT UNSIGNED NOT NULL AUTO_INCREMENT,
    ADD PRIMARY KEY (school_id),
    ADD UNIQUE KEY unique_admission_intake_id (id),
    ADD CONSTRAINT fk_admission_intake_school
        FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE;

INSERT INTO admission_intake (school_id, is_open)
SELECT s.id, 0
FROM schools s
LEFT JOIN admission_intake i ON i.school_id = s.id
WHERE i.school_id IS NULL;
