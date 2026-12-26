#!/usr/bin/env python3
"""递增 Tietiezhi Harness 版本号（0.1.x 末位 +1），同步 Info.plist，并向 changelog.json 追加 PR 更新公告（保留最近 100 条）。

用法：
  python3 .agents/scripts/bump_version.py --pr 1 --title "简短标题" --category 新增 --item "变更说明1" [--item "变更说明2"]
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VERSION_FILE = ROOT / "VERSION"
INFO_PLIST = ROOT / "Resources" / "App" / "Info.plist"
CHANGELOG_JSON = ROOT / "changelog.json"
REPO_URL = "https://github.com/tietiezhi-1216/tietiezhi-harness"
MAX_ENTRIES = 100
VERSION_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")


def parse_version(version: str) -> tuple[int, int, int]:
    m = VERSION_RE.fullmatch(version.strip())
    if not m:
        raise SystemExit(f"Invalid version format: {version!r} (expected X.Y.Z)")
    return int(m.group(1)), int(m.group(2)), int(m.group(3))


def bump_patch(version: str) -> str:
    major, minor, patch = parse_version(version)
    return f"{major}.{minor}.{patch + 1}"


def update_version_and_plist(explicit_version: str | None = None) -> tuple[str, str, int]:
    if not VERSION_FILE.is_file():
        raise SystemExit(f"Missing VERSION file: {VERSION_FILE}")
    old_ver = VERSION_FILE.read_text(encoding="utf-8").strip()
    new_ver = explicit_version.strip() if explicit_version else bump_patch(old_ver)
    _, _, new_patch = parse_version(new_ver)

    VERSION_FILE.write_text(f"{new_ver}\n", encoding="utf-8")

    plist_text = INFO_PLIST.read_text(encoding="utf-8")

    short_re = re.compile(
        r"(<key>CFBundleShortVersionString</key>\s*<string>)([^<]+)(</string>)"
    )
    if not short_re.search(plist_text):
        raise SystemExit("Could not locate CFBundleShortVersionString in Info.plist")
    plist_text = short_re.sub(rf"\g<1>{new_ver}\g<3>", plist_text, count=1)

    build_re = re.compile(
        r"(<key>CFBundleVersion</key>\s*<string>)(\d+)(</string>)"
    )
    m_build = build_re.search(plist_text)
    if not m_build:
        raise SystemExit("Could not locate numeric CFBundleVersion in Info.plist")
    old_build = int(m_build.group(2))
    new_build = max(old_build + 1, new_patch + 1)
    plist_text = build_re.sub(rf"\g<1>{new_build}\g<3>", plist_text, count=1)

    INFO_PLIST.write_text(plist_text, encoding="utf-8")
    return old_ver, new_ver, new_build


def main() -> int:
    parser = argparse.ArgumentParser(description="Bump 0.1.x patch version, sync Info.plist, and prepend changelog entry")
    parser.add_argument("--pr", type=int, required=True, help="PR number")
    parser.add_argument("--title", required=True, help="Short release title")
    parser.add_argument("--category", default="优化", choices=["新增", "优化", "修复", "文档", "变更"])
    parser.add_argument("--item", action="append", required=True, help="Bullet item (repeatable)")
    parser.add_argument(
        "--date",
        default=dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        help="Release timestamp (ISO 8601 UTC; default: current UTC time)",
    )
    parser.add_argument("--version", default=None, help="Explicit version override (default: patch +1)")
    args = parser.parse_args()

    old_ver, new_ver, new_build = update_version_and_plist(args.version)

    data = {"max_entries": MAX_ENTRIES, "entries": []}
    if CHANGELOG_JSON.is_file():
        data = json.loads(CHANGELOG_JSON.read_text(encoding="utf-8"))

    entries = [e for e in data.get("entries", []) if e.get("version") != new_ver]
    entries.insert(
        0,
        {
            "version": new_ver,
            "date": args.date,
            "title": args.title.strip(),
            "prs": [{"number": args.pr, "url": f"{REPO_URL}/pull/{args.pr}"}],
            "categories": [
                {
                    "label": args.category,
                    "items": [item.strip() for item in args.item if item.strip()],
                }
            ],
        },
    )
    data["max_entries"] = MAX_ENTRIES
    data["entries"] = entries[:MAX_ENTRIES]
    CHANGELOG_JSON.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"version: {old_ver} -> {new_ver} (build {new_build}, PR #{args.pr}, entries={len(data['entries'])}/{MAX_ENTRIES})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
