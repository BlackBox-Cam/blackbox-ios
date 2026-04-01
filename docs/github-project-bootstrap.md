# GitHub Planning Backlog

This repo now includes a small backlog toolchain that turns the Phase 1 PRD and implementation plan into task-level GitHub issues stored in SQLite.

## Files

- `scripts/generate_github_backlog.py`: Parses the planning markdown and writes `data/github_planning.db`.
- `scripts/upload_github_issues.py`: Creates or reuses an organization Project V2, then syncs backlog issues into GitHub.
- `scripts/sql/schema.sql`: SQLite schema for source documents, modules, and generated issues.
- `data/github_planning.db`: Generated backlog database.

## Generate the database

```bash
python3 scripts/generate_github_backlog.py
```

This reads:

- `files/BlackBox_PRD_Phase1.md`
- `files/BlackBox_Implementation_Plan.md`

And writes:

- `data/github_planning.db`

You can inspect it with:

```bash
sqlite3 data/github_planning.db "select task_id, title, upload_status from issues order by task_id;"
```

## Dry-run the uploader

```bash
python3 scripts/upload_github_issues.py --dry-run
```

This prints the create or update actions without mutating GitHub.

## Upload to GitHub

The uploader targets:

- Org: `BlackBox-Cam`
- Repo: `BlackBox-Cam/blackbox-ios`
- Project title: `BlackBox Phase 1`

Before a real upload, fix GitHub authentication and grant project scope:

```bash
gh auth login -h github.com
gh auth refresh -s project
```

Or set a token before running the script:

```bash
export GH_TOKEN=...
```

Then run:

```bash
python3 scripts/upload_github_issues.py
```

## Sync behavior

- Issue titles use the form `[M2][2.10] Five-minute segmentation`.
- Existing rows with `github_issue_number` are updated in place.
- If a row has not been uploaded yet, the script looks for an exact title match in the repo before creating a new issue.
- Every issue is labeled with `planning`, a milestone label, a module label, and an effort label.
- Every issue is added to the org project after creation or update.
