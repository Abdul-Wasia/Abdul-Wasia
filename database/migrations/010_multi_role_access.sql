CREATE TABLE IF NOT EXISTS `user_roles` (
    `user_id` INT NOT NULL,
    `school_id` INT NOT NULL,
    `user_type` ENUM('IT_Admin','GR_Office','Principal','FA','Teacher','Student') NOT NULL,
    `assigned_by` INT NULL,
    `assigned_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`user_id`, `user_type`),
    KEY `idx_user_roles_school_user` (`school_id`, `user_id`),
    KEY `idx_user_roles_school_type` (`school_id`, `user_type`),
    CONSTRAINT `fk_user_roles_user` FOREIGN KEY (`user_id`) REFERENCES `users` (`id`) ON DELETE CASCADE,
    CONSTRAINT `fk_user_roles_school` FOREIGN KEY (`school_id`) REFERENCES `schools` (`id`) ON DELETE CASCADE,
    CONSTRAINT `fk_user_roles_assigned_by` FOREIGN KEY (`assigned_by`) REFERENCES `users` (`id`) ON DELETE SET NULL
) ENGINE=InnoDB;

INSERT IGNORE INTO `user_roles` (`user_id`, `school_id`, `user_type`)
SELECT `id`, `school_id`, `user_type` FROM `users`;
