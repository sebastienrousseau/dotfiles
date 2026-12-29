CREATE TABLE runs (id INTEGER PRIMARY KEY, ts TEXT, delegate TEXT, project TEXT, model TEXT,
  exit_code INTEGER, timed_out INTEGER, wrote_nothing INTEGER, files_changed INTEGER,
  duration_secs REAL, tokens_in INTEGER, tokens_out INTEGER, cost_usd REAL);
INSERT INTO runs VALUES
  (1, '2026-11-09T08:00:00Z', 'vibe', 'shop', 'mistral', 0, 0, 0, 3, 10, 1000, 200, 0.25),
  (2, '2026-11-08T09:00:00Z', 'vibe', 'a|b' || char(10) || char(27) || 'c', 'mistral', 2, 0, 1, 0, 20, 10, 2, 0.5),
  (3, '2026-10-20T23:30:00Z', 'kimi', 'shop', 'k|3', 124, 1, 0, 1, 60.5, 0, 0, 0),
  (4, '2026-11-09T09:45:00Z', 'claude', 'shop', 'claude-opus-5-5', 0, 0, 0, 0, 4.5, 9, 9, 9),
  (5, '2026-09-01T09:00:00Z', 'vibe', 'old', 'mistral', 1, 0, 0, 9, 1, 9, 9, 9);
