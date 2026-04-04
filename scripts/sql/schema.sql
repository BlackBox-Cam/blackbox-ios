PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS source_documents (
    id INTEGER PRIMARY KEY,
    path TEXT NOT NULL UNIQUE,
    sha256 TEXT NOT NULL,
    loaded_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS modules (
    id INTEGER PRIMARY KEY,
    code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    milestone TEXT NOT NULL,
    section TEXT,
    sort_order INTEGER NOT NULL UNIQUE,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS issues (
    id INTEGER PRIMARY KEY,
    task_id TEXT NOT NULL UNIQUE,
    module_id INTEGER NOT NULL REFERENCES modules(id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    estimate_hours REAL NOT NULL,
    dependency_task_ids TEXT NOT NULL,
    labels TEXT NOT NULL,
    github_issue_number INTEGER,
    github_issue_url TEXT,
    github_node_id TEXT,
    project_item_id TEXT,
    upload_status TEXT NOT NULL,
    upload_error TEXT,
    content_hash TEXT NOT NULL,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_issues_module_id ON issues(module_id);
CREATE INDEX IF NOT EXISTS idx_issues_upload_status ON issues(upload_status);
