#!/usr/bin/env python3
"""Tietiezhi Harness Git worktree 管理器（APFS COW 单模板零拷贝克隆 + PR 合入后安全收尾）。

用法：
  python3 .agents/scripts/worktree.py create <slug> [--base origin/main] [--sparse <dirs...>]
  python3 .agents/scripts/worktree.py finish <worktree-path> [--force-branch]
  python3 .agents/scripts/worktree.py sync-template [--base origin/main] [--no-fetch]
  python3 .agents/scripts/worktree.py status
"""

from __future__ import annotations

import argparse
import datetime as dt
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

TEMPLATE_NAME = "_template"
LOCK_REL = Path(".harness-locks/worktree-template.lock")
SLUG_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,80}$")


def run(
    cmd: list[str],
    cwd: Path | None = None,
    check: bool = True,
    capture: bool = True,
) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        text=True,
        capture_output=capture,
        check=check,
    )


def resolve_base_repo(explicit: str | None = None) -> Path:
    if explicit:
        return Path(explicit).expanduser().resolve()
    probe = Path.cwd()
    res = run(["git", "-C", str(probe), "rev-parse", "--git-common-dir"], check=False)
    if res.returncode == 0 and res.stdout.strip():
        common = Path(res.stdout.strip())
        if not common.is_absolute():
            common = (probe / common).resolve()
        if common.name == ".git":
            return common.parent
    return Path(__file__).resolve().parents[2]


def _open_lock(base_repo: Path):
    lock_path = base_repo / LOCK_REL
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    return open(lock_path, "a+", encoding="utf-8")


def _remove_path(p: Path) -> None:
    if p.is_symlink() or p.is_file():
        p.unlink(missing_ok=True)
    elif p.is_dir():
        shutil.rmtree(p)


def _clean_untracked_in_template(template: Path) -> None:
    res = run(
        ["git", "-C", str(template), "status", "--porcelain", "--ignored", "-uall", "-z"],
        check=False,
    )
    if res.returncode != 0 or not res.stdout:
        return
    for entry in res.stdout.split("\0"):
        if len(entry) >= 4 and entry[:2] in ("??", "!!"):
            target = template / entry[3:]
            if target.exists() or target.is_symlink():
                _remove_path(target)


def _template_is_ready(template: Path, target_sha: str) -> bool:
    if not (template.is_dir() and (template / ".git").exists()):
        return False
    head = run(["git", "-C", str(template), "rev-parse", "HEAD"], check=False)
    if head.returncode != 0 or head.stdout.strip() != target_sha:
        return False
    st = run(["git", "-C", str(template), "status", "--porcelain", "--ignored"], check=False)
    return st.returncode == 0 and not st.stdout.strip()


def _ensure_template_locked(base_repo: Path, target_sha: str) -> Path:
    wt_root = base_repo / ".worktrees"
    wt_root.mkdir(parents=True, exist_ok=True)
    template = wt_root / TEMPLATE_NAME
    if template.exists() and not (template / ".git").exists():
        shutil.rmtree(template)
    if not template.exists():
        run(["git", "-C", str(base_repo), "worktree", "prune"], check=False)
        run(["git", "-C", str(base_repo), "worktree", "add", "--detach", str(template), target_sha])
        run(
            ["git", "-C", str(base_repo), "worktree", "lock", str(template), "--reason", "APFS COW read-only template"],
            check=False,
        )
        return template
    run(
        ["git", "-C", str(base_repo), "worktree", "lock", str(template), "--reason", "APFS COW read-only template"],
        check=False,
    )
    if not _template_is_ready(template, target_sha):
        _clean_untracked_in_template(template)
        run(["git", "-C", str(template), "checkout", "--detach", "--force", target_sha])
        _clean_untracked_in_template(template)
    return template


def _cow_clone_tree(template: Path, dst: Path) -> bool:
    entries = [e.path for e in os.scandir(template) if e.name != ".git"]
    if not entries:
        return False
    if sys.platform == "darwin":
        return run(["cp", "-cRp", *entries, str(dst)], check=False).returncode == 0
    if sys.platform.startswith("linux"):
        return run(["cp", "-a", "--reflink=always", *entries, str(dst)], check=False).returncode == 0
    return False


def _clear_keep_git(wt_path: Path) -> None:
    for e in os.scandir(wt_path):
        if e.name != ".git":
            _remove_path(Path(e.path))


def _resolve_sha(base_repo: Path, ref: str) -> str:
    return run(["git", "-C", str(base_repo), "rev-parse", "--verify", f"{ref}^{{commit}}"]).stdout.strip()


def _is_branch_merged(base_repo: Path, branch: str) -> bool:
    # 1) 普通 merge/rebase 祖先判断
    anc = run(["git", "-C", str(base_repo), "merge-base", "--is-ancestor", branch, "origin/main"], check=False)
    if anc.returncode == 0:
        return True
    # 2) squash merge 兼容：查 GitHub PR 状态是否为 MERGED
    if shutil.which("gh"):
        pr = run(
            ["gh", "pr", "view", branch, "--json", "state"],
            cwd=base_repo,
            check=False,
        )
        if pr.returncode == 0 and pr.stdout.strip():
            try:
                if json.loads(pr.stdout).get("state") == "MERGED":
                    return True
            except json.JSONDecodeError:
                pass
    return False


def _ff_main_if_clean(base_repo: Path) -> str:
    run(["git", "-C", str(base_repo), "fetch", "origin", "main"], check=False)
    cur = run(["git", "-C", str(base_repo), "branch", "--show-current"], check=False).stdout.strip()
    if cur != "main":
        return f"skipped (main repo on {cur or 'detached'})"
    st = run(["git", "-C", str(base_repo), "status", "--porcelain"], check=False).stdout.strip()
    if st:
        return "skipped (main repo has uncommitted changes)"
    ff = run(["git", "-C", str(base_repo), "merge", "--ff-only", "origin/main"], check=False)
    if ff.returncode == 0:
        return "updated to origin/main"
    return f"failed: {ff.stderr.strip()}"


def cmd_sync_template(args: argparse.Namespace) -> int:
    base_repo = resolve_base_repo(args.repo)
    if not args.no_fetch and args.base == "origin/main":
        run(["git", "-C", str(base_repo), "fetch", "origin", "main"])
    target_sha = _resolve_sha(base_repo, args.base)
    with _open_lock(base_repo) as lf:
        fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
        template = _ensure_template_locked(base_repo, target_sha)
    print(f"template synced: {template} @ {target_sha[:10]}")
    return 0


def cmd_create(args: argparse.Namespace) -> int:
    base_repo = resolve_base_repo(args.repo)
    slug = args.slug.strip()
    if not SLUG_RE.match(slug) or slug == TEMPLATE_NAME:
        raise SystemExit(f"create: invalid slug {slug!r}")
    if not args.no_fetch and args.base == "origin/main":
        run(["git", "-C", str(base_repo), "fetch", "origin", "main"])
    target_sha = _resolve_sha(base_repo, args.base)

    utc = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    folder_name = slug if args.no_timestamp else f"{slug}-{utc}"
    wt_path = base_repo / ".worktrees" / folder_name
    if wt_path.exists():
        raise SystemExit(f"create: path already exists: {wt_path}")

    branch = args.branch or f"task/{folder_name}"
    (base_repo / ".worktrees").mkdir(parents=True, exist_ok=True)
    add_cmd = ["git", "-C", str(base_repo), "worktree", "add", "--no-checkout", "-b", branch, str(wt_path), target_sha]

    mode = "standard"
    created = False
    try:
        if args.sparse:
            run(add_cmd)
            created = True
            run(["git", "-C", str(wt_path), "sparse-checkout", "init", "--cone"])
            run(["git", "-C", str(wt_path), "sparse-checkout", "set", "--cone", *args.sparse])
            run(["git", "-C", str(wt_path), "checkout", "HEAD"])
            mode = f"sparse ({', '.join(args.sparse)})"
        elif not args.no_cow and (sys.platform == "darwin" or sys.platform.startswith("linux")):
            with _open_lock(base_repo) as lf:
                fcntl.flock(lf.fileno(), fcntl.LOCK_EX)
                template = _ensure_template_locked(base_repo, target_sha)
                run(add_cmd)
                created = True
                if _cow_clone_tree(template, wt_path):
                    run(["git", "-C", str(wt_path), "read-tree", "HEAD"])
                    run(["git", "-C", str(wt_path), "update-index", "-q", "--refresh"], check=False)
                    diff_res = run(["git", "-C", str(wt_path), "diff-index", "--name-only", "-z", "HEAD"], check=False)
                    changed = [p for p in diff_res.stdout.split("\0") if p]
                    if changed:
                        run(["git", "-C", str(wt_path), "checkout", "HEAD", "--", *changed])
                    st = run(["git", "-C", str(wt_path), "status", "--porcelain"], check=False)
                    if st.returncode != 0 or st.stdout.strip():
                        _clear_keep_git(wt_path)
                        run(["git", "-C", str(wt_path), "checkout", "-f", "HEAD"])
                        mode = "standard (cow-fallback)"
                    else:
                        mode = "apfs-cow" if sys.platform == "darwin" else "reflink-cow"
                else:
                    _clear_keep_git(wt_path)
                    run(["git", "-C", str(wt_path), "checkout", "-f", "HEAD"])
                    mode = "standard (cow-fallback)"
        else:
            run(add_cmd)
            created = True
            run(["git", "-C", str(wt_path), "checkout", "HEAD"])
    except Exception:
        if created:
            run(["git", "-C", str(base_repo), "worktree", "remove", "--force", str(wt_path)], check=False)
            run(["git", "-C", str(base_repo), "branch", "-D", branch], check=False)
        raise

    print(f"WORKTREE={wt_path}")
    print(f"BRANCH={branch}")
    print(f"COMMIT={target_sha[:10]}")
    print(f"MODE={mode}")
    print(f"SWIFT_SCRATCH_PATH={base_repo / '.build'}")
    return 0


def cmd_finish(args: argparse.Namespace) -> int:
    base_repo = resolve_base_repo(args.repo)
    wt_path = Path(args.worktree).expanduser().resolve()
    if wt_path == base_repo:
        raise SystemExit("finish: refusing to remove main checkout")
    if wt_path.name == TEMPLATE_NAME:
        raise SystemExit("finish: refusing to remove COW template")
    if not wt_path.is_dir() or not (wt_path / ".git").exists():
        raise SystemExit(f"finish: not a valid worktree: {wt_path}")

    st = run(["git", "-C", str(wt_path), "status", "--porcelain"], check=False)
    if st.returncode != 0 or st.stdout.strip():
        raise SystemExit(f"finish: worktree has uncommitted changes:\n{st.stdout}")

    branch = run(["git", "-C", str(wt_path), "branch", "--show-current"], check=False).stdout.strip()
    run(["git", "-C", str(base_repo), "fetch", "origin", "main"], check=False)
    if branch and not args.force_branch and not _is_branch_merged(base_repo, branch):
        raise SystemExit(
            f"finish: branch {branch!r} does not appear merged into origin/main; "
            "merge PR first or pass --force-branch"
        )

    run(["git", "-C", str(base_repo), "worktree", "remove", str(wt_path)])
    if branch:
        run(["git", "-C", str(base_repo), "branch", "-D", branch], check=False)
    run(["git", "-C", str(base_repo), "worktree", "prune"], check=False)

    main_status = _ff_main_if_clean(base_repo)
    print(f"REMOVED={wt_path}")
    print(f"BRANCH_DELETED={branch or '(detached)'}")
    print(f"MAIN={main_status}")
    return 0


def cmd_status(args: argparse.Namespace) -> int:
    base_repo = resolve_base_repo(args.repo)
    free_gb = shutil.disk_usage(base_repo).free / (1024 ** 3)
    raw = run(["git", "-C", str(base_repo), "worktree", "list", "--porcelain"]).stdout.strip()
    blocks = raw.split("\n\n") if raw else []
    template = base_repo / ".worktrees" / TEMPLATE_NAME
    has_template = template.is_dir() and (template / ".git").exists()
    task_wts = max(0, len(blocks) - 1 - (1 if has_template else 0))
    print(f"Base repo:      {base_repo}")
    print(f"Disk free:      {free_gb:.1f} GiB")
    print(f"COW template:   {'ready' if has_template else 'not initialized'}")
    print(f"Task worktrees: {task_wts}")
    if raw:
        print()
        print(run(["git", "-C", str(base_repo), "worktree", "list"]).stdout.strip())
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Tietiezhi Harness Git worktree manager (APFS COW)")
    parser.add_argument("--repo", default=None)
    sub = parser.add_subparsers(dest="command", required=True)

    p_create = sub.add_parser("create", help="Create a task worktree via APFS COW clone")
    p_create.add_argument("slug")
    p_create.add_argument("--base", default="origin/main")
    p_create.add_argument("--branch", default=None)
    p_create.add_argument("--no-timestamp", action="store_true")
    p_create.add_argument("--no-fetch", action="store_true")
    p_create.add_argument("--no-cow", action="store_true")
    p_create.add_argument("--sparse", nargs="+", default=None)
    p_create.set_defaults(func=cmd_create)

    p_finish = sub.add_parser("finish", help="Remove merged worktree, delete branch, ff-pull main")
    p_finish.add_argument("worktree")
    p_finish.add_argument("--force-branch", action="store_true")
    p_finish.set_defaults(func=cmd_finish)

    p_sync = sub.add_parser("sync-template", help="Create or update .worktrees/_template")
    p_sync.add_argument("--base", default="origin/main")
    p_sync.add_argument("--no-fetch", action="store_true")
    p_sync.set_defaults(func=cmd_sync_template)

    p_status = sub.add_parser("status", help="Show worktree and disk status")
    p_status.set_defaults(func=cmd_status)

    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
