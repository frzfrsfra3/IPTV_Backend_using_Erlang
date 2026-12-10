-- Example admin user (password: password)
-- bcrypt hash for "password" ($2a$10$...)
INSERT INTO users (name, last_name, email, password)
VALUES (
  'Admin',
  'User',
  'admin@example.com',
  '$2a$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy'
)
ON DUPLICATE KEY UPDATE email = email;
