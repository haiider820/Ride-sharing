-- Account gender, asked at sign-up (migration).
-- Apply with: mysql co_ride < php/migrate_user_gender.sql

ALTER TABLE users
  ADD COLUMN gender ENUM('male','female','other') NULL AFTER bio;
