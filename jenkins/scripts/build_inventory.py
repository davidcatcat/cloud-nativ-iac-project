#!/usr/bin/env python3
"""Generate an Ansible INI inventory from a JSON payload.

Usage:
    python build_inventory.py --json <json-file> --output <output-file> --env <env>

- JSON file must contain a list of host definitions.
- Each host accepts keys: name, address/ansible_host, port/ansible_port, groups, vars.
"""

import argparse
import json
import re
import sys
from pathlib import Path


def sanitize(name: str) -> str:
    return re.sub(r"[^A-Za-z0-9_-]", "-", name)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Render INI inventory from JSON")
    parser.add_argument("--json", required=True, help="Path to JSON hosts file")
    parser.add_argument("--output", required=True, help="Destination inventory file")
    parser.add_argument("--env", required=True, help="Environment slug (lowercase)")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    json_path = Path(args.json)
    inventory_path = Path(args.output)
    env_slug = args.env.strip().lower()

    try:
        raw = json_path.read_text()
    except Exception as exc:  # pylint: disable=broad-except
        sys.stderr.write(f"無法讀取 BOOTSTRAP_HOSTS_JSON: {exc}\n")
        return 1

    try:
        hosts = json.loads(raw)
    except Exception as exc:  # pylint: disable=broad-except
        sys.stderr.write(f"BOOTSTRAP_HOSTS_JSON 解析失敗: {exc}\n")
        return 1

    if not isinstance(hosts, list) or not hosts:
        sys.stderr.write("BOOTSTRAP_HOSTS_JSON 需為至少一筆的陣列\n")
        return 1

    groups = {}
    all_lines = []

    for idx, host in enumerate(hosts, start=1):
        if not isinstance(host, dict):
            sys.stderr.write(f"第 {idx} 筆節點必須是物件\n")
            return 1
        address = host.get("address") or host.get("ansible_host")
        if not address:
            sys.stderr.write(f"第 {idx} 筆節點缺少 address/ansible_host\n")
            return 1
        name = host.get("name") or sanitize(str(address))
        port = host.get("port") or host.get("ansible_port")
        host_vars = host.get("vars") if isinstance(host.get("vars"), dict) else {}
        host_line = f"{name} ansible_host={address}"
        if port:
            host_line += f" ansible_port={port}"
        for key, value in host_vars.items():
            host_line += f" {key}={value}"
        all_lines.append(host_line)
        for group in host.get("groups") or []:
            if not group:
                continue
            g_name = str(group).strip().upper()
            if not g_name:
                continue
            groups.setdefault(g_name, set()).add(host_line)

    lines = []
    if env_slug:
        lines.append("[all:vars]")
        lines.append(f"target_env={env_slug}")
        lines.append("")

    lines.append("[all]")
    lines.extend(all_lines)

    for group, group_hosts in groups.items():
        lines.append("")
        lines.append(f"[{group}]")
        lines.extend(sorted(group_hosts))

    if env_slug and groups:
        lines.append("")
        lines.append(f"[{env_slug.upper()}:children]")
        for group in sorted(groups.keys()):
            lines.append(group)

    lines.append("")

    inventory_path.parent.mkdir(parents=True, exist_ok=True)
    inventory_path.write_text("\n".join(lines))
    return 0


if __name__ == "__main__":
    sys.exit(main())
