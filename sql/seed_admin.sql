-- Erlang admin (password: password)
-- Prefer: escript scripts/seed.escript --count=5000
USE iptv_erlang;

INSERT INTO users (name, last_name, email, password)
VALUES (
  'Erlang',
  'Admin',
  'erlang-admin@iptv.local',
  '$2y$10$R/eiaD2fn.pQ/7SRn7UoBe/4FqA9TYc9AFoJrPJzE0PpH4WK.ZgNe'
)
ON DUPLICATE KEY UPDATE email = email;
