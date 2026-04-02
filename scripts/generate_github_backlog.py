#!/usr/bin/env python3

from __future__ import annotations

import argparse
from pathlib import Path

from backlog_lib import parse_implementation_plan, write_backlog_database


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Generate a SQLite-backed GitHub planning backlog from the BlackBox planning documents."
    )
    parser.add_argument(
        "--prd",
        type=Path,
        default=Path("files/BlackBox_PRD_Phase1.md"),
        help="Path to the Phase 1 PRD markdown file.",
    )
    parser.add_argument(
        "--plan",
        type=Path,
        default=Path("files/BlackBox_Implementation_Plan.md"),
        help="Path to the implementation plan markdown file.",
    )
    parser.add_argument(
        "--db",
        type=Path,
        default=Path("data/github_planning.db"),
        help="Path to the SQLite database to create or update.",
    )
    parser.add_argument(
        "--schema",
        type=Path,
        default=Path("scripts/sql/schema.sql"),
        help="Path to the SQLite schema file.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    for path in (args.prd, args.plan, args.schema):
        if not path.exists():
            raise FileNotFoundError(f"Required file not found: {path}")

    modules, issues = parse_implementation_plan(args.plan)
    summary = write_backlog_database(
        db_path=args.db,
        schema_path=args.schema,
        source_paths=[args.prd, args.plan],
        modules=modules,
        issues=issues,
    )

    print(
        "Generated backlog database "
        f"at {args.db} with {summary['modules']} modules and {summary['issues']} task issues."
    )
    print(
        f"Rows written: inserted={summary['inserted']} updated={summary['updated']}."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
