CREATE TABLE IF NOT EXISTS school_timetable_day_period_counts (
    school_id INT NOT NULL,
    day ENUM('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday') NOT NULL,
    period_count TINYINT UNSIGNED NOT NULL,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (school_id, day),
    CONSTRAINT chk_day_period_count CHECK (period_count BETWEEN 1 AND 8),
    FOREIGN KEY (school_id) REFERENCES schools(id) ON DELETE CASCADE
) ENGINE=InnoDB;

INSERT IGNORE INTO school_timetable_day_period_counts
(school_id, day, period_count)
SELECT d.school_id, d.day,
       CASE
           WHEN d.day = 'Friday' THEN
               CASE
                   WHEN (SELECT COUNT(*) FROM school_timetable_periods p
                         WHERE p.school_id = d.school_id) > 5
                   THEN 5
                   ELSE (SELECT COUNT(*) FROM school_timetable_periods p
                         WHERE p.school_id = d.school_id)
               END
           ELSE (SELECT COUNT(*) FROM school_timetable_periods p
                 WHERE p.school_id = d.school_id)
       END
FROM school_timetable_days d
WHERE EXISTS (
    SELECT 1 FROM school_timetable_periods p
    WHERE p.school_id = d.school_id
);
