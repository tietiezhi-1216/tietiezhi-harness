#!/usr/bin/env python3
"""Tietiezhi Harness directory memory, modularity, secret, and version hygiene gate.

Usage:
  python3 .agents/scripts/check_memory.py
  python3 .agents/scripts/check_memory.py --check-staged
  python3 .agents/scripts/check_memory.py --warn-stale
  python3 .agents/scripts/check_memory.py --skip-swift-line-check
"""

from __future__ import annotations

import argparse
import json
import os
import plistlib
import re
import subprocess
import sys
from pathlib import Path

MAX_AGENTS_BYTES = 20_480
DEFAULT_MAX_SWIFT_LINES = 750
VERSION_RE = re.compile(r"^0\.1\.\d+$")

# Construct secret pattern prefixes dynamically so this script never triggers naive scanners.
PREFIX_ANTHROPIC = "sk-" + "ant-"
PREFIX_OPENAI_PROJ = "sk-" + "proj-"
PREFIX_GOOGLE = "AIza" + "Sy"
PRIVATE_KEY_RE = re.compile(
    r"-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----"
)
REAL_TEST_TOKEN_RE = re.compile(
    rf"(?:{re.escape(PREFIX_ANTHROPIC)}[A-Za-z0-9_-]{{20,}}"
    rf"|{re.escape(PREFIX_OPENAI_PROJ)}[A-Za-z0-9_-]{{20,}}"
    rf"|{re.escape(PREFIX_GOOGLE)}[A-Za-z0-9_-]{{25,}})"
)
STRICT_PREFIX_RE = re.compile(
    rf"(?:{re.escape(PREFIX_ANTHROPIC)}|{re.escape(PREFIX_OPENAI_PROJ)}|{re.escape(PREFIX_GOOGLE)})"
)

BINARY_EXTENSIONS = {
    ".png", ".jpg", ".jpeg", ".webp", ".gif", ".icns", ".ico",
    ".pdf", ".zip", ".tar", ".gz", ".sqlite", ".db", ".xcuserstate",
}

CODE_TO_SKILL_MAP: list[tuple[str, str]] = [
    ("Package.swift", ".agents/skills/architecture/SKILL.md"),
    ("scripts/test.sh", ".agents/skills/architecture/SKILL.md"),
    ("scripts/bundle-app.sh", ".agents/skills/architecture/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Providers/", ".agents/skills/providers-and-auth/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Models/ProviderModels.swift", ".agents/skills/providers-and-auth/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Persistence/", ".agents/skills/persistence-and-runtime/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Runtime/", ".agents/skills/persistence-and-runtime/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Diagnostics/", ".agents/skills/persistence-and-runtime/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Models/ConversationModels.swift", ".agents/skills/persistence-and-runtime/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Tools/", ".agents/skills/tools-and-macos/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Terminal/", ".agents/skills/tools-and-macos/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Models/AgentAndToolModels.swift", ".agents/skills/tools-and-macos/SKILL.md"),
    ("Resources/App/Info.plist", ".agents/skills/tools-and-macos/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Automation/", ".agents/skills/ui-workspace-and-automation/SKILL.md"),
    ("Sources/TietiezhiHarnessCore/Models/AutomationModels.swift", ".agents/skills/ui-workspace-and-automation/SKILL.md"),
    ("Sources/TietiezhiHarness/", ".agents/skills/ui-workspace-and-automation/SKILL.md"),
    (".agents/scripts/check_memory.py", ".agents/skills/memory-maintenance/SKILL.md"),
    (".github/workflows/ci.yml", ".agents/skills/memory-maintenance/SKILL.md"),
]


def resolve_root(explicit: str | None) -> Path:
    if explicit:
        return Path(explicit).expanduser().resolve()
    return Path(__file__).resolve().parents[2]


def parse_frontmatter(text: str) -> dict[str, str] | None:
    lines = text.splitlines()
    if not lines or lines[0].strip() != "---":
        return None
    end_idx = None
    for idx in range(1, len(lines)):
        if lines[idx].strip() == "---":
            end_idx = idx
            break
    if end_idx is None:
        return None

    meta: dict[str, str] = {}
    for line in lines[1:end_idx]:
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if ":" not in stripped:
            continue
        key, value = stripped.split(":", 1)
        meta[key.strip()] = value.strip().strip("\"'")
    return meta


def check_agents_md(root: Path, errors: list[str]) -> str:
    agents_path = root / "AGENTS.md"
    if not agents_path.is_file():
        errors.append("Missing AGENTS.md at repository root.")
        return ""
    raw = agents_path.read_bytes()
    if len(raw) > MAX_AGENTS_BYTES:
        errors.append(f"AGENTS.md exceeds {MAX_AGENTS_BYTES} bytes ({len(raw)} bytes).")
    text = raw.decode("utf-8", errors="replace")
    if not text.strip():
        errors.append("AGENTS.md is empty.")
    return text


def check_skills(root: Path, agents_text: str, errors: list[str]) -> None:
    skills_dir = root / ".agents" / "skills"
    if not skills_dir.is_dir():
        errors.append("Missing .agents/skills/ directory.")
        return

    topic_dirs = sorted(
        p for p in skills_dir.iterdir()
        if p.is_dir() and not p.name.startswith(".")
    )
    if not topic_dirs:
        errors.append("No topic directories found under .agents/skills/.")
        return

    found_rel_paths: set[str] = set()
    for topic_dir in topic_dirs:
        skill_file = topic_dir / "SKILL.md"
        rel_path = f".agents/skills/{topic_dir.name}/SKILL.md"
        if not skill_file.is_file():
            errors.append(f"Missing SKILL.md in {topic_dir.relative_to(root)}")
            continue
        content = skill_file.read_text(encoding="utf-8", errors="replace")
        if not content.strip():
            errors.append(f"Empty skill file: {rel_path}")
            continue
        meta = parse_frontmatter(content)
        if not meta:
            errors.append(f"{rel_path}: missing valid YAML frontmatter (--- ... ---).")
        else:
            if not meta.get("name"):
                errors.append(f"{rel_path}: YAML frontmatter missing non-empty 'name'.")
            elif meta["name"] != topic_dir.name:
                errors.append(
                    f"{rel_path}: frontmatter name {meta['name']!r} does not match directory {topic_dir.name!r}."
                )
            if not meta.get("description"):
                errors.append(f"{rel_path}: YAML frontmatter missing non-empty 'description'.")

        found_rel_paths.add(rel_path)
        if rel_path not in agents_text and f"{topic_dir.name}/SKILL.md" not in agents_text:
            errors.append(f"{rel_path} is not referenced in AGENTS.md index.")

    # Also ensure AGENTS.md has no dangling references to missing SKILL.md files.
    for match in re.findall(r"\.agents/skills/([A-Za-z0-9._-]+)/SKILL\.md", agents_text):
        referenced_rel = f".agents/skills/{match}/SKILL.md"
        if referenced_rel not in found_rel_paths and not (root / referenced_rel).is_file():
            errors.append(f"AGENTS.md references missing skill file: {referenced_rel}")


def check_swift_line_limits(root: Path, max_lines: int, errors: list[str]) -> list[tuple[str, int]]:
    checked: list[tuple[str, int]] = []
    for target_rel in ("Sources/TietiezhiHarnessCore", "Sources/TietiezhiHarness"):
        target_dir = root / target_rel
        if not target_dir.is_dir():
            continue
        for swift_file in sorted(target_dir.rglob("*.swift")):
            line_count = len(swift_file.read_text(encoding="utf-8", errors="replace").splitlines())
            rel = str(swift_file.relative_to(root))
            checked.append((rel, line_count))
            if line_count > max_lines:
                errors.append(
                    f"Swift file exceeds {max_lines} line limit: {rel} ({line_count} lines)"
                )
    return checked


def list_candidate_files(root: Path) -> list[Path]:
    res = subprocess.run(
        ["git", "-C", str(root), "ls-files", "--cached", "--others", "--exclude-standard", "-z"],
        capture_output=True,
        check=False,
    )
    if res.returncode == 0:
        paths: list[Path] = []
        for entry in res.stdout.split(b"\0"):
            if not entry:
                continue
            rel = entry.decode("utf-8", errors="replace")
            candidate = root / rel
            if candidate.is_file():
                paths.append(candidate)
        return paths

    ignored_roots = {".git", ".build", ".worktrees", "dist", "node_modules"}
    paths = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in ignored_roots]
        for fname in filenames:
            paths.append(Path(dirpath) / fname)
    return paths


def check_secrets(root: Path, errors: list[str]) -> None:
    self_rel = ".agents/scripts/check_memory.py"
    for file_path in list_candidate_files(root):
        rel = str(file_path.relative_to(root)).replace("\\", "/")
        if rel == self_rel:
            continue
        if file_path.suffix.lower() in BINARY_EXTENSIONS:
            continue
        try:
            raw = file_path.read_bytes()
        except OSError:
            continue
        if b"\x00" in raw[:4096]:
            continue
        text = raw.decode("utf-8", errors="replace")

        if PRIVATE_KEY_RE.search(text):
            errors.append(f"Private key header detected in {rel}")
            continue

        is_test_file = rel.startswith("Tests/")
        if is_test_file:
            if REAL_TEST_TOKEN_RE.search(text):
                errors.append(f"Possible hardcoded API key token detected in {rel}")
        else:
            if STRICT_PREFIX_RE.search(text):
                errors.append(f"Hardcoded API key prefix detected in {rel}")


def check_version_consistency(root: Path, errors: list[str]) -> None:
    version_path = root / "VERSION"
    plist_path = root / "Resources" / "App" / "Info.plist"
    changelog_path = root / "changelog.json"

    if not version_path.is_file():
        errors.append("Missing VERSION file.")
        return
    ver = version_path.read_text(encoding="utf-8").strip()
    if not VERSION_RE.fullmatch(ver):
        errors.append(f"VERSION must match 0.1.<n>, got {ver!r}")

    if not plist_path.is_file():
        errors.append("Missing Resources/App/Info.plist.")
    else:
        try:
            with plist_path.open("rb") as f:
                plist = plistlib.load(f)
            short_ver = plist.get("CFBundleShortVersionString")
            build_ver = plist.get("CFBundleVersion")
            if short_ver != ver:
                errors.append(
                    f"Info.plist CFBundleShortVersionString ({short_ver!r}) != VERSION ({ver!r})"
                )
            if not isinstance(build_ver, str) or not build_ver.isdigit():
                errors.append(
                    f"Info.plist CFBundleVersion must be a numeric string, got {build_ver!r}"
                )
        except Exception as exc:
            errors.append(f"Failed to parse Resources/App/Info.plist: {exc}")

    if not changelog_path.is_file():
        errors.append("Missing changelog.json.")
    else:
        try:
            changelog = json.loads(changelog_path.read_text(encoding="utf-8"))
            entries = changelog.get("entries")
            max_entries = changelog.get("max_entries", 100)
            if not isinstance(entries, list):
                errors.append("changelog.json 'entries' must be a list.")
            else:
                if len(entries) > max_entries:
                    errors.append(
                        f"changelog.json has {len(entries)} entries, exceeding max_entries={max_entries}"
                    )
                if entries and entries[0].get("version") != ver:
                    errors.append(
                        f"changelog.json latest entry version ({entries[0].get('version')!r}) != VERSION ({ver!r})"
                    )
        except Exception as exc:
            errors.append(f"Failed to parse changelog.json: {exc}")


def changed_files(root: Path, staged_only: bool) -> list[str]:
    if staged_only:
        cmd = ["git", "-C", str(root), "diff", "--cached", "--name-only", "--diff-filter=ACMR"]
        res = subprocess.run(cmd, text=True, capture_output=True, check=False)
        if res.returncode != 0:
            return []
        return [line.strip() for line in res.stdout.splitlines() if line.strip()]

    res = subprocess.run(
        ["git", "-C", str(root), "status", "--porcelain", "-uall"],
        text=True,
        capture_output=True,
        check=False,
    )
    if res.returncode != 0:
        return []
    files: list[str] = []
    for line in res.stdout.splitlines():
        if len(line) >= 4:
            path_part = line[3:].strip()
            if " -> " in path_part:
                path_part = path_part.split(" -> ", 1)[1].strip()
            files.append(path_part)
    return files


def recommend_skill_updates(paths: list[str]) -> set[str]:
    recommended: set[str] = set()
    for p in paths:
        for prefix, skill_rel in CODE_TO_SKILL_MAP:
            if p == prefix or p.startswith(prefix):
                recommended.add(skill_rel)
    return recommended


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Verify Tietiezhi Harness memory, modularity, secrets, and version sync")
    parser.add_argument("--root", default=None, help="Repository root override")
    parser.add_argument("--max-swift-lines", type=int, default=DEFAULT_MAX_SWIFT_LINES)
    parser.add_argument("--skip-swift-line-check", action="store_true", help="Skip Swift source file line limit check")
    parser.add_argument("--check-staged", action="store_true", help="Print memory maintenance hints for staged git changes")
    parser.add_argument("--warn-stale", action="store_true", help="Warn if working tree code changes have untouched skill docs")
    args = parser.parse_args(argv)

    root = resolve_root(args.root)
    errors: list[str] = []
    warnings: list[str] = []

    agents_text = check_agents_md(root, errors)
    check_skills(root, agents_text, errors)

    swift_stats: list[tuple[str, int]] = []
    if not args.skip_swift_line_check:
        swift_stats = check_swift_line_limits(root, args.max_swift_lines, errors)

    check_secrets(root, errors)
    check_version_consistency(root, errors)

    if args.check_staged:
        staged = changed_files(root, staged_only=True)
        recommended = recommend_skill_updates(staged)
        untouched = sorted(s for s in recommended if s not in staged)
        if untouched:
            warnings.append(
                "Staged code changes may require updating skill docs: " + ", ".join(untouched)
            )

    if args.warn_stale:
        dirty = changed_files(root, staged_only=False)
        recommended = recommend_skill_updates(dirty)
        untouched = sorted(s for s in recommended if s not in dirty)
        if untouched:
            warnings.append(
                "Working tree code changes detected without updates to: " + ", ".join(untouched)
            )

    for w in warnings:
        print(f"[WARN] {w}", file=sys.stderr)

    if errors:
        print("Memory & Hygiene Check FAILED:", file=sys.stderr)
        for err in errors:
            print(f"  - {err}", file=sys.stderr)
        return 1

    agents_bytes = (root / "AGENTS.md").stat().st_size
    swift_summary = f"{len(swift_stats)} Swift files <= {args.max_swift_lines} lines" if not args.skip_swift_line_check else "Swift line check skipped"
    print(f"OK: AGENTS.md={agents_bytes}/{MAX_AGENTS_BYTES}B, {swift_summary}, skills & version & secrets verified.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
