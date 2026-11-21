-- Remove GR access while retaining audit and enrollment records.
UPDATE users u
SET u.user_type = (
    SELECT ur.user_type
    FROM user_roles ur
    WHERE ur.user_id = u.id
      AND ur.school_id = u.school_id
      AND ur.user_type <> 'GR_Office'
    ORDER BY FIELD(ur.user_type, 'IT_Admin', 'Principal', 'Finance', 'FA', 'Teacher', 'Student')
    LIMIT 1
)
WHERE u.user_type = 'GR_Office'
  AND EXISTS (
      SELECT 1
      FROM user_roles ur
      WHERE ur.user_id = u.id
        AND ur.school_id = u.school_id
        AND ur.user_type <> 'GR_Office'
  );

DELETE FROM user_roles WHERE user_type = 'GR_Office';

UPDATE users
SET is_active = 0
WHERE user_type = 'GR_Office' AND is_super_admin = 0;

UPDATE announcements
SET target_role = 'IT_Admin'
WHERE target_role = 'GR_Office';

ALTER TABLE user_roles
    MODIFY user_type ENUM('IT_Admin','Principal','Finance','FA','Teacher','Student') NOT NULL;

ALTER TABLE announcements
    MODIFY target_role ENUM('All','Student','Teacher','FA','Finance','Principal','IT_Admin')
    NOT NULL DEFAULT 'All';
