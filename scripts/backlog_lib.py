#!/usr/bin/env python3

from __future__ import annotations

import hashlib
import json
import re
import sqlite3
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


MILESTONE_RE = re.compile(r"^##\s+\d+\.\s+(M\d+)\s+[\-\u2013\u2014]\s+(.*?)(?:\s+\(.*\))?$")
SECTION_RE = re.compile(r"^###\s+(\d+\.\d+)\s+(.*)$")
TASK_ID_RE = re.compile(r"^\d+\.\d+$")
WEEK_PREFIX_RE = re.compile(r"^Week\s+\d+:\s*", re.IGNORECASE)


PRD_REFERENCES: dict[str, list[str]] = {
    "M1": [
        "PRD 3.1 Session Management",
        "PRD 6 Data Model",
        "PRD 7.2 iOS Architecture: MVVM-C",
        "PRD 8 Required Permissions",
    ],
    "M2": [
        "PRD 3.1 Session Management",
        "PRD 3.2 Video Recording",
        "PRD 3.5 Video Compression and Storage",
        "PRD 4 Non-Functional Requirements",
        "PRD 7.3 Video Pipeline",
        "PRD 7.5 Background Execution",
        "PRD 8 Required Permissions",
        "PRD 9 Risks and Mitigations",
        "PRD 10 Success Metrics",
    ],
    "M3": [
        "PRD 3.1 Session Management",
        "PRD 3.3 Location Tracking",
        "PRD 3.4 Speed Tracking and Analytics",
        "PRD 4 Non-Functional Requirements",
        "PRD 5.1 Screens: Session Summary",
        "PRD 7.4 Location and Speed Service",
        "PRD 10 Success Metrics",
    ],
    "M4": [
        "PRD 3.6 Video Playback and Editing",
        "PRD 4 Non-Functional Requirements",
        "PRD 5.1 Screens: Video Player and Saved Clips",
        "PRD 7.7 Video Playback and Editing Pipeline",
    ],
    "M5": [
        "PRD 3.5 Video Compression and Storage",
        "PRD 3.7 Sharing and Export",
        "PRD 5 User Interface Overview",
        "PRD 5.2 Design Principles",
        "PRD 7.8 Sharing and Export",
        "PRD 9 Risks and Mitigations",
    ],
    "M6": [
        "PRD 4 Non-Functional Requirements",
        "PRD 7.6 Thermal Management",
        "PRD 7.6.1 iOS Thermal Thresholds",
        "PRD 9 Risks and Mitigations",
        "PRD 10 Success Metrics",
    ],
    "M7": [
        "PRD 8 Required Permissions",
        "PRD 10 Success Metrics",
        "PRD 11 Phase 1 Milestones",
    ],
}


MILESTONE_COLORS = {
    "M1": "0E8A16",
    "M2": "1D76DB",
    "M3": "5319E7",
    "M4": "D93F0B",
    "M5": "FBCA04",
    "M6": "BFD4F2",
    "M7": "C5DEF5",
}


EFFORT_COLORS = {
    "effort:xs": "C2E0C6",
    "effort:s": "BFDADC",
    "effort:m": "F9D0C4",
    "effort:l": "D4C5F9",
}


@dataclass(frozen=True)
class ModuleRecord:
    code: str
    name: str
    milestone: str
    section: str | None
    sort_order: int


@dataclass(frozen=True)
class IssueRecord:
    task_id: str
    module_code: str
    milestone: str
    title: str
    body: str
    estimate_hours: float
    dependency_task_ids: list[str]
    labels: list[str]
    content_hash: str


def utc_now() -> str:
    return datetime.now(timezone.utc).replace(microsecond=0).isoformat()


def slugify(value: str) -> str:
    normalized = re.sub(r"[^a-zA-Z0-9]+", "-", value.lower()).strip("-")
    return normalized or "item"


def effort_label(hours: float) -> str:
    if hours <= 1:
        return "effort:xs"
    if hours <= 1.5:
        return "effort:s"
    if hours <= 2.5:
        return "effort:m"
    return "effort:l"


def task_sort_key(task_id: str) -> tuple[int, int]:
    major, minor = task_id.split(".", maxsplit=1)
    return int(major), int(minor)


def parse_dependencies(raw_value: str) -> list[str]:
    raw_value = raw_value.strip()
    if not raw_value or raw_value.lower() == "none":
        return []
    dependencies = [item.strip() for item in raw_value.split(",")]
    return [item for item in dependencies if item]


def normalize_module_name(milestone_title: str, section_title: str | None) -> str:
    if section_title:
        return WEEK_PREFIX_RE.sub("", section_title).strip()
    return milestone_title.strip()


def extract_task_points(description: str) -> list[str]:
    normalized = re.sub(r"\s+", " ", description.strip())
    sentences = re.split(r"(?<=[.!?])\s+", normalized)
    points: list[str] = []
    for sentence in sentences:
        cleaned = sentence.strip().rstrip(".")
        if not cleaned:
            continue
        points.append(cleaned + ".")
    return points or [normalized + "."]


def issue_title_for_task(milestone: str, task_id: str, task_title: str) -> str:
    return f"[{milestone}][{task_id}] {task_title}"


def issue_body_for_task(
    module_name: str,
    task_id: str,
    task_title: str,
    description: str,
    estimate_hours: float,
    dependencies: list[str],
    milestone: str,
    implementation_section: str | None,
) -> str:
    dependency_text = ", ".join(dependencies) if dependencies else "None"
    acceptance_points = extract_task_points(description)
    acceptance_points.append("Dependencies are complete or explicitly reconciled as part of implementation.")
    acceptance_points.append("Relevant PRD constraints and architecture expectations for this milestone remain satisfied.")

    reference_lines = [
        "- `files/BlackBox_Implementation_Plan.md`",
        f"- Implementation task: `{task_id}`",
    ]
    if implementation_section:
        reference_lines.append(f"- Implementation section: `{implementation_section}`")
    for reference in PRD_REFERENCES.get(milestone, []):
        reference_lines.append(f"- {reference}")

    acceptance_section = "\n".join(f"- {point}" for point in acceptance_points)
    references_section = "\n".join(reference_lines)

    return "\n".join(
        [
            "## Summary",
            f"- Module: `{module_name}`",
            f"- Estimate: `{estimate_hours:g}h`",
            f"- Dependencies: `{dependency_text}`",
            "",
            "## Source Task",
            f"- Title: `{task_title}`",
            f"- Description: {description}",
            "",
            "## Acceptance Criteria",
            acceptance_section,
            "",
            "## References",
            references_section,
        ]
    )


def issue_labels_for_task(milestone: str, module_code: str, estimate_hours: float) -> list[str]:
    module_label = module_label_name(milestone, module_code)
    labels = [
        "planning",
        f"milestone:{milestone.lower()}",
        module_label,
        effort_label(estimate_hours),
    ]
    return labels


def module_label_name(milestone: str, module_code: str) -> str:
    prefix = "module:"
    max_length = 50
    available = max_length - len(prefix)
    module_slug = slugify(module_code)
    parts = module_slug.split("-")
    if not parts:
        return f"{prefix}{milestone.lower()}"

    kept_parts: list[str] = []
    current = ""
    for part in parts:
        candidate = "-".join([*kept_parts, part]) if kept_parts else part
        if len(candidate) > available:
            break
        kept_parts.append(part)
        current = candidate

    if not current:
        current = module_slug[:available]

    return f"{prefix}{current[:available]}"


def label_metadata(label_name: str) -> tuple[str, str]:
    if label_name == "planning":
        return "6E7781", "Planning issue generated from the Phase 1 PRD and implementation plan."
    if label_name.startswith("milestone:"):
        milestone = label_name.split(":", maxsplit=1)[1].upper()
        color = MILESTONE_COLORS.get(milestone, "6E7781")
        return color, f"Backlog item assigned to {milestone}."
    if label_name.startswith("module:"):
        return "5319E7", "Backlog module bucket derived from the implementation plan section."
    if label_name in EFFORT_COLORS:
        return EFFORT_COLORS[label_name], "Estimated implementation effort for the task."
    return "6E7781", "Generated label."


def sha256_for_path(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _table_rows_from_lines(lines: list[str], start_index: int) -> tuple[list[list[str]], int]:
    rows: list[list[str]] = []
    index = start_index
    while index < len(lines):
        line = lines[index]
        if not line.startswith("|"):
            break
        stripped = line.strip()
        if stripped.startswith("|---"):
            index += 1
            continue
        cells = [cell.strip() for cell in stripped.strip("|").split("|")]
        rows.append(cells)
        index += 1
    return rows, index


def parse_implementation_plan(plan_path: Path) -> tuple[list[ModuleRecord], list[IssueRecord]]:
    lines = plan_path.read_text(encoding="utf-8").splitlines()
    milestone_code: str | None = None
    milestone_title: str | None = None
    section_code: str | None = None
    section_title: str | None = None
    module_order: list[str] = []
    module_map: dict[str, ModuleRecord] = {}
    issues: list[IssueRecord] = []

    index = 0
    while index < len(lines):
        line = lines[index]
        milestone_match = MILESTONE_RE.match(line)
        if milestone_match:
            milestone_code = milestone_match.group(1)
            milestone_title = milestone_match.group(2).strip()
            section_code = None
            section_title = None
            index += 1
            continue

        section_match = SECTION_RE.match(line)
        if section_match:
            section_code = section_match.group(1)
            section_title = section_match.group(2).strip()
            index += 1
            continue

        if line.strip() == "| # | Task | Description | Hrs | Deps |":
            if not milestone_code or not milestone_title:
                raise ValueError("Encountered task table before a milestone heading.")
            rows, next_index = _table_rows_from_lines(lines, index)
            for cells in rows[1:]:
                if len(cells) < 5:
                    continue
                task_id, task_title, description, hours_raw, deps_raw = cells[:5]
                if not TASK_ID_RE.match(task_id):
                    continue
                module_name = normalize_module_name(milestone_title, section_title)
                module_key = f"{milestone_code}-{section_code or 'root'}-{slugify(module_name)}"
                if module_key not in module_map:
                    module_order.append(module_key)
                    module_map[module_key] = ModuleRecord(
                        code=module_key,
                        name=module_name,
                        milestone=milestone_code,
                        section=section_code,
                        sort_order=len(module_order),
                    )

                estimate_hours = float(hours_raw)
                dependencies = parse_dependencies(deps_raw)
                labels = issue_labels_for_task(milestone_code, module_key, estimate_hours)
                title = issue_title_for_task(milestone_code, task_id, task_title)
                body = issue_body_for_task(
                    module_name=module_name,
                    task_id=task_id,
                    task_title=task_title,
                    description=description,
                    estimate_hours=estimate_hours,
                    dependencies=dependencies,
                    milestone=milestone_code,
                    implementation_section=section_code,
                )
                content_hash = hashlib.sha256(
                    json.dumps(
                        {
                            "title": title,
                            "body": body,
                            "labels": labels,
                            "estimate_hours": estimate_hours,
                            "dependencies": dependencies,
                        },
                        sort_keys=True,
                    ).encode("utf-8")
                ).hexdigest()
                issues.append(
                    IssueRecord(
                        task_id=task_id,
                        module_code=module_key,
                        milestone=milestone_code,
                        title=title,
                        body=body,
                        estimate_hours=estimate_hours,
                        dependency_task_ids=dependencies,
                        labels=labels,
                        content_hash=content_hash,
                    )
                )
            index = next_index
            continue

        index += 1

    modules = [module_map[key] for key in module_order]
    issues.sort(key=lambda item: task_sort_key(item.task_id))
    return modules, issues


def initialize_database(connection: sqlite3.Connection, schema_path: Path) -> None:
    connection.executescript(schema_path.read_text(encoding="utf-8"))


def write_backlog_database(
    db_path: Path,
    schema_path: Path,
    source_paths: list[Path],
    modules: list[ModuleRecord],
    issues: list[IssueRecord],
) -> dict[str, int]:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(db_path)
    connection.row_factory = sqlite3.Row
    initialize_database(connection, schema_path)

    timestamp = utc_now()

    with connection:
        for source_path in source_paths:
            connection.execute(
                """
                INSERT INTO source_documents (path, sha256, loaded_at)
                VALUES (?, ?, ?)
                ON CONFLICT(path) DO UPDATE SET
                    sha256 = excluded.sha256,
                    loaded_at = excluded.loaded_at
                """,
                (str(source_path), sha256_for_path(source_path), timestamp),
            )

        valid_module_codes = {module.code for module in modules}
        valid_task_ids = {issue.task_id for issue in issues}

        if valid_task_ids:
            placeholders = ", ".join("?" for _ in valid_task_ids)
            connection.execute(
                f"DELETE FROM issues WHERE task_id NOT IN ({placeholders})",
                tuple(valid_task_ids),
            )
        else:
            connection.execute("DELETE FROM issues")

        if valid_module_codes:
            placeholders = ", ".join("?" for _ in valid_module_codes)
            connection.execute(
                f"DELETE FROM modules WHERE code NOT IN ({placeholders})",
                tuple(valid_module_codes),
            )
        else:
            connection.execute("DELETE FROM modules")

        for module in modules:
            connection.execute(
                """
                INSERT INTO modules (code, name, milestone, section, sort_order, created_at, updated_at)
                VALUES (?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(code) DO UPDATE SET
                    name = excluded.name,
                    milestone = excluded.milestone,
                    section = excluded.section,
                    sort_order = excluded.sort_order,
                    updated_at = excluded.updated_at
                """,
                (
                    module.code,
                    module.name,
                    module.milestone,
                    module.section,
                    module.sort_order,
                    timestamp,
                    timestamp,
                ),
            )

        module_id_map = {
            row["code"]: row["id"]
            for row in connection.execute("SELECT id, code FROM modules")
        }

        inserted = 0
        updated = 0
        for issue in issues:
            existing = connection.execute(
                """
                SELECT github_issue_number, github_issue_url, github_node_id, project_item_id, upload_status, content_hash
                FROM issues
                WHERE task_id = ?
                """,
                (issue.task_id,),
            ).fetchone()

            if existing is None:
                upload_status = "pending"
                github_issue_number = None
                github_issue_url = None
                github_node_id = None
                project_item_id = None
                created_at = timestamp
                inserted += 1
            else:
                github_issue_number = existing["github_issue_number"]
                github_issue_url = existing["github_issue_url"]
                github_node_id = existing["github_node_id"]
                project_item_id = existing["project_item_id"]
                created_at = connection.execute(
                    "SELECT created_at FROM issues WHERE task_id = ?",
                    (issue.task_id,),
                ).fetchone()[0]
                if github_issue_number and existing["content_hash"] != issue.content_hash:
                    upload_status = "needs_update"
                elif github_issue_number:
                    upload_status = "uploaded"
                else:
                    upload_status = "pending"
                updated += 1

            connection.execute(
                """
                INSERT INTO issues (
                    task_id,
                    module_id,
                    title,
                    body,
                    estimate_hours,
                    dependency_task_ids,
                    labels,
                    github_issue_number,
                    github_issue_url,
                    github_node_id,
                    project_item_id,
                    upload_status,
                    upload_error,
                    content_hash,
                    created_at,
                    updated_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(task_id) DO UPDATE SET
                    module_id = excluded.module_id,
                    title = excluded.title,
                    body = excluded.body,
                    estimate_hours = excluded.estimate_hours,
                    dependency_task_ids = excluded.dependency_task_ids,
                    labels = excluded.labels,
                    github_issue_number = excluded.github_issue_number,
                    github_issue_url = excluded.github_issue_url,
                    github_node_id = excluded.github_node_id,
                    project_item_id = excluded.project_item_id,
                    upload_status = excluded.upload_status,
                    upload_error = excluded.upload_error,
                    content_hash = excluded.content_hash,
                    updated_at = excluded.updated_at
                """,
                (
                    issue.task_id,
                    module_id_map[issue.module_code],
                    issue.title,
                    issue.body,
                    issue.estimate_hours,
                    json.dumps(issue.dependency_task_ids),
                    json.dumps(issue.labels),
                    github_issue_number,
                    github_issue_url,
                    github_node_id,
                    project_item_id,
                    upload_status,
                    None,
                    issue.content_hash,
                    created_at,
                    timestamp,
                ),
            )

    total_issues = connection.execute("SELECT COUNT(*) FROM issues").fetchone()[0]
    total_modules = connection.execute("SELECT COUNT(*) FROM modules").fetchone()[0]
    connection.close()
    return {
        "modules": total_modules,
        "issues": total_issues,
        "inserted": inserted,
        "updated": updated,
    }


def load_issues_for_upload(db_path: Path) -> list[dict[str, Any]]:
    connection = sqlite3.connect(db_path)
    connection.row_factory = sqlite3.Row
    rows = connection.execute(
        """
        SELECT
            issues.id,
            issues.task_id,
            issues.title,
            issues.body,
            issues.estimate_hours,
            issues.dependency_task_ids,
            issues.labels,
            issues.github_issue_number,
            issues.github_issue_url,
            issues.github_node_id,
            issues.project_item_id,
            issues.upload_status,
            issues.content_hash,
            modules.code AS module_code,
            modules.name AS module_name,
            modules.milestone AS milestone,
            modules.sort_order AS module_sort_order
        FROM issues
        INNER JOIN modules ON modules.id = issues.module_id
        ORDER BY modules.sort_order ASC
        """
    ).fetchall()
    connection.close()

    payload = []
    for row in rows:
        payload.append(
            {
                "id": row["id"],
                "task_id": row["task_id"],
                "title": row["title"],
                "body": row["body"],
                "estimate_hours": row["estimate_hours"],
                "dependency_task_ids": json.loads(row["dependency_task_ids"]),
                "labels": json.loads(row["labels"]),
                "github_issue_number": row["github_issue_number"],
                "github_issue_url": row["github_issue_url"],
                "github_node_id": row["github_node_id"],
                "project_item_id": row["project_item_id"],
                "upload_status": row["upload_status"],
                "content_hash": row["content_hash"],
                "module_code": row["module_code"],
                "module_name": row["module_name"],
                "milestone": row["milestone"],
                "module_sort_order": row["module_sort_order"],
            }
        )
    payload.sort(key=lambda item: (item["module_sort_order"], task_sort_key(item["task_id"])))
    return payload


def update_issue_upload_state(
    db_path: Path,
    issue_id: int,
    *,
    github_issue_number: int | None,
    github_issue_url: str | None,
    github_node_id: str | None,
    project_item_id: str | None,
    upload_status: str,
    upload_error: str | None,
) -> None:
    connection = sqlite3.connect(db_path)
    with connection:
        connection.execute(
            """
            UPDATE issues
            SET
                github_issue_number = ?,
                github_issue_url = ?,
                github_node_id = ?,
                project_item_id = ?,
                upload_status = ?,
                upload_error = ?,
                updated_at = ?
            WHERE id = ?
            """,
            (
                github_issue_number,
                github_issue_url,
                github_node_id,
                project_item_id,
                upload_status,
                upload_error,
                utc_now(),
                issue_id,
            ),
        )
    connection.close()
