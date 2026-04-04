#!/usr/bin/env python3

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Any

from backlog_lib import label_metadata, load_issues_for_upload, update_issue_upload_state


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Upload generated backlog issues to GitHub and add them to an organization project."
    )
    parser.add_argument(
        "--db",
        type=Path,
        default=Path("data/github_planning.db"),
        help="Path to the generated SQLite backlog database.",
    )
    parser.add_argument(
        "--repo",
        default="BlackBox-Cam/blackbox-ios",
        help="Target repository in OWNER/REPO form.",
    )
    parser.add_argument(
        "--org",
        default="BlackBox-Cam",
        help="Target GitHub organization login.",
    )
    parser.add_argument(
        "--project-title",
        default="BlackBox Phase 1",
        help="Organization Project V2 title to create or reuse.",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print the actions that would be taken without mutating GitHub.",
    )
    return parser.parse_args()


def run_command(
    args: list[str],
    *,
    input_text: str | None = None,
    check: bool = True,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        args,
        input=input_text,
        text=True,
        capture_output=True,
        check=check,
    )


def command_error_output(error: subprocess.CalledProcessError) -> str:
    return (error.stderr or error.stdout or "").strip()


def gh_json(command: list[str], payload: dict[str, Any] | None = None) -> Any:
    full_command = ["gh", *command]
    input_text = json.dumps(payload) if payload is not None else None
    completed = run_command(full_command, input_text=input_text)
    return json.loads(completed.stdout) if completed.stdout.strip() else {}


def gh_graphql(query: str, variables: dict[str, Any]) -> Any:
    payload = {"query": query, "variables": variables}
    response = gh_json(["api", "graphql", "--method", "POST", "--input", "-"], payload)
    if "errors" in response:
        raise RuntimeError(json.dumps(response["errors"], indent=2))
    return response["data"]


def ensure_auth(org: str) -> None:
    try:
        run_command(["gh", "api", "user"])
        run_command(["gh", "project", "list", "--owner", org, "--limit", "1", "--format", "json"])
        return
    except subprocess.CalledProcessError as error:
        failure_output = command_error_output(error)
        status = run_command(["gh", "auth", "status"], check=False)
        status_output = status.stderr.strip() or status.stdout.strip()

        if status.returncode == 0:
            raise RuntimeError(
                "GitHub CLI appears authenticated, but the uploader could not reach or use the GitHub API. "
                "This usually means a network-restricted environment or a GitHub project access problem.\n"
                f"Command failure: {failure_output}"
            ) from error

        raise RuntimeError(
            "GitHub CLI authentication is invalid. Re-authenticate with "
            "`gh auth login -h github.com` and then refresh project scope with "
            "`gh auth refresh -s project`.\n"
            f"Details: {status_output or failure_output}"
        ) from error


def parse_repo(repo: str) -> tuple[str, str]:
    owner, name = repo.split("/", maxsplit=1)
    return owner, name


def ensure_project(org: str, project_title: str) -> tuple[str, int]:
    query = """
    query($org: String!) {
      organization(login: $org) {
        id
        projectsV2(first: 100) {
          nodes {
            id
            number
            title
            closed
          }
        }
      }
    }
    """
    data = gh_graphql(query, {"org": org})
    organization = data["organization"]
    for project in organization["projectsV2"]["nodes"]:
        if project["title"] == project_title and not project["closed"]:
            return project["id"], int(project["number"])

    mutation = """
    mutation($ownerId: ID!, $title: String!) {
      createProjectV2(input: {ownerId: $ownerId, title: $title}) {
        projectV2 {
          id
          number
          title
        }
      }
    }
    """
    result = gh_graphql(
        mutation,
        {"ownerId": organization["id"], "title": project_title},
    )
    project = result["createProjectV2"]["projectV2"]
    return project["id"], int(project["number"])


def ensure_labels(repo: str, labels: set[str]) -> None:
    for label in sorted(labels):
        color, description = label_metadata(label)
        run_command(
            [
                "gh",
                "label",
                "create",
                label,
                "--repo",
                repo,
                "--color",
                color,
                "--description",
                description,
                "--force",
            ]
        )


def rest_issue_details(repo: str, issue_number: int) -> dict[str, Any]:
    return gh_json(["api", f"repos/{repo}/issues/{issue_number}"])


def find_existing_issue_by_title(repo: str, title: str) -> dict[str, Any] | None:
    response = gh_json(
        [
            "issue",
            "list",
            "--repo",
            repo,
            "--state",
            "all",
            "--search",
            f'in:title "{title}"',
            "--limit",
            "20",
            "--json",
            "number,title,url",
        ]
    )
    for item in response:
        if item["title"] == title:
            details = rest_issue_details(repo, int(item["number"]))
            return {
                "number": int(details["number"]),
                "url": details["html_url"],
                "node_id": details["node_id"],
            }
    return None


def create_issue(repo: str, title: str, body: str, labels: list[str]) -> dict[str, Any]:
    payload = {"title": title, "body": body, "labels": labels}
    response = gh_json(
        ["api", f"repos/{repo}/issues", "--method", "POST", "--input", "-"],
        payload,
    )
    return {
        "number": int(response["number"]),
        "url": response["html_url"],
        "node_id": response["node_id"],
    }


def update_issue(repo: str, issue_number: int, title: str, body: str, labels: list[str]) -> dict[str, Any]:
    payload = {"title": title, "body": body, "labels": labels}
    response = gh_json(
        ["api", f"repos/{repo}/issues/{issue_number}", "--method", "PATCH", "--input", "-"],
        payload,
    )
    return {
        "number": int(response["number"]),
        "url": response["html_url"],
        "node_id": response["node_id"],
    }


def find_project_item_id(issue_node_id: str, project_id: str) -> str | None:
    query = """
    query($issueId: ID!) {
      node(id: $issueId) {
        ... on Issue {
          projectItems(first: 100) {
            nodes {
              id
              project {
                ... on ProjectV2 {
                  id
                }
              }
            }
          }
        }
      }
    }
    """
    data = gh_graphql(query, {"issueId": issue_node_id})
    node = data.get("node")
    if not node:
        return None
    for item in node["projectItems"]["nodes"]:
        project = item.get("project")
        if project and project.get("id") == project_id:
            return item["id"]
    return None


def ensure_project_item(project_id: str, issue_node_id: str) -> str:
    existing_item_id = find_project_item_id(issue_node_id, project_id)
    if existing_item_id:
        return existing_item_id

    mutation = """
    mutation($projectId: ID!, $contentId: ID!) {
      addProjectV2ItemById(input: {projectId: $projectId, contentId: $contentId}) {
        item {
          id
        }
      }
    }
    """
    data = gh_graphql(
        mutation,
        {"projectId": project_id, "contentId": issue_node_id},
    )
    return data["addProjectV2ItemById"]["item"]["id"]


def dry_run(issues: list[dict[str, Any]], project_title: str, repo: str) -> None:
    print(f"Dry run for project '{project_title}' in repo '{repo}':")
    for issue in issues:
        action = "update" if issue["github_issue_number"] else "create"
        print(
            f"- {action.upper():6} {issue['title']} "
            f"[module={issue['module_name']}, labels={','.join(issue['labels'])}]"
        )


def main() -> int:
    args = parse_args()
    if not args.db.exists():
        raise FileNotFoundError(f"Database not found: {args.db}")

    issues = load_issues_for_upload(args.db)
    if args.dry_run:
        dry_run(issues, args.project_title, args.repo)
        return 0

    ensure_auth(args.org)
    project_id, project_number = ensure_project(args.org, args.project_title)
    all_labels = {label for issue in issues for label in issue["labels"]}
    ensure_labels(args.repo, all_labels)

    uploaded = 0
    updated = 0
    for issue in issues:
        try:
            if issue["github_issue_number"]:
                result = update_issue(
                    args.repo,
                    int(issue["github_issue_number"]),
                    issue["title"],
                    issue["body"],
                    issue["labels"],
                )
                updated += 1
            else:
                existing = find_existing_issue_by_title(args.repo, issue["title"])
                if existing:
                    result = update_issue(
                        args.repo,
                        existing["number"],
                        issue["title"],
                        issue["body"],
                        issue["labels"],
                    )
                    updated += 1
                else:
                    result = create_issue(
                        args.repo,
                        issue["title"],
                        issue["body"],
                        issue["labels"],
                    )
                    uploaded += 1

            project_item_id = ensure_project_item(project_id, result["node_id"])
            update_issue_upload_state(
                args.db,
                issue["id"],
                github_issue_number=result["number"],
                github_issue_url=result["url"],
                github_node_id=result["node_id"],
                project_item_id=project_item_id,
                upload_status="uploaded",
                upload_error=None,
            )
            print(f"Synced issue #{result['number']} -> project {project_number}: {issue['title']}")
        except Exception as error:  # noqa: BLE001
            update_issue_upload_state(
                args.db,
                issue["id"],
                github_issue_number=issue["github_issue_number"],
                github_issue_url=issue["github_issue_url"],
                github_node_id=issue["github_node_id"],
                project_item_id=issue["project_item_id"],
                upload_status="error",
                upload_error=str(error),
            )
            print(f"Failed to sync {issue['title']}: {error}", file=sys.stderr)
            raise

    print(
        f"Finished syncing {len(issues)} issues to project '{args.project_title}'. "
        f"Created={uploaded} Updated={updated}."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
