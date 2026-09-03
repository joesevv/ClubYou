-- ClassChat schema. Applied on every start; every statement is IF NOT EXISTS.

CREATE TABLE IF NOT EXISTS users (
  id            TEXT PRIMARY KEY,
  google_sub    TEXT UNIQUE,
  email         TEXT UNIQUE NOT NULL,
  name          TEXT NOT NULL,
  picture_url   TEXT,
  role          TEXT NOT NULL CHECK (role IN ('teacher','student')),
  created_at    TEXT NOT NULL,
  last_login_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
  token_hash   TEXT PRIMARY KEY,
  user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at   TEXT NOT NULL,
  expires_at   TEXT NOT NULL,
  last_seen_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions(user_id);
CREATE INDEX IF NOT EXISTS idx_sessions_expires ON sessions(expires_at);

CREATE TABLE IF NOT EXISTS classes (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  section     TEXT,
  description TEXT,
  color       TEXT NOT NULL,
  join_code   TEXT NOT NULL UNIQUE,
  owner_id    TEXT NOT NULL REFERENCES users(id),
  chat_mode   TEXT NOT NULL DEFAULT 'open' CHECK (chat_mode IN ('open','react_only')),
  created_at  TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS memberships (
  class_id      TEXT NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
  user_id       TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role_in_class TEXT NOT NULL CHECK (role_in_class IN ('teacher','student')),
  joined_at     TEXT NOT NULL,
  PRIMARY KEY (class_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_memberships_user ON memberships(user_id);

CREATE TABLE IF NOT EXISTS messages (
  id         TEXT PRIMARY KEY,
  class_id   TEXT NOT NULL REFERENCES classes(id) ON DELETE CASCADE,
  author_id  TEXT NOT NULL REFERENCES users(id),
  parent_id  TEXT REFERENCES messages(id),
  kind       TEXT NOT NULL CHECK (kind IN ('message','announcement')),
  body       TEXT NOT NULL,
  created_at TEXT NOT NULL,
  deleted_at TEXT
);
CREATE INDEX IF NOT EXISTS idx_messages_class_parent_created
  ON messages(class_id, parent_id, created_at);

CREATE TABLE IF NOT EXISTS votes (
  message_id TEXT NOT NULL REFERENCES messages(id) ON DELETE CASCADE,
  user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  value      INTEGER NOT NULL CHECK (value IN (-1,1)),
  created_at TEXT NOT NULL,
  PRIMARY KEY (message_id, user_id)
);
CREATE INDEX IF NOT EXISTS idx_votes_user ON votes(user_id);
