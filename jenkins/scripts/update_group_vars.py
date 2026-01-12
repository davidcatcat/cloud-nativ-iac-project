#!/usr/bin/env python3
"""Override group_vars/<env>.yml using Jenkins parameters."""

import argparse
from pathlib import Path
import sys


def parse_args():
    parser = argparse.ArgumentParser(description="Replace group_vars/<env>.yml contents")
    parser.add_argument("--env", required=True, help="Environment name (e.g. dev)")
    parser.add_argument("--content", help="YAML content to write")
    parser.add_argument("--content-file", help="Path to a file containing YAML content")
    return parser.parse_args()


def main():
    args = parse_args()
    env_slug = args.env.strip().lower()
    if not env_slug:
        print("ENV cannot be empty", file=sys.stderr)
        return 1
    group_vars_dir = Path("setup-ansible/group_vars")
    target_file = group_vars_dir / f"{env_slug.upper()}.yml"

    content = None
    if args.content and args.content_file:
        print("specify either --content or --content-file", file=sys.stderr)
        return 1
    if args.content_file:
        try:
            content = Path(args.content_file).read_text()
        except Exception as exc:  # pylint: disable=broad-except
            print(f"failed to read {args.content_file}: {exc}", file=sys.stderr)
            return 1
    else:
        content = args.content or ""

    if not content.strip():
        print("CONTENT cannot be empty", file=sys.stderr)
        return 1

    if not content.endswith("\n"):
        content = content + "\n"

    try:
        target_file.write_text(content)
    except Exception as exc:  # pylint: disable=broad-except
        print(f"failed to write {target_file}: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
