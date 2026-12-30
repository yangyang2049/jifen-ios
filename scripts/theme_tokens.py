#!/usr/bin/env python3
"""Theme token ratchet audit and same-value padding migration for iOS.

Subcommands:
  audit              Compare current raw-value counts against the checked-in baseline.
                     Fails when a file exceeds its baseline or a new file introduces raw values.
  baseline           Rewrite scripts/theme_token_baseline.json from the current tree.
  migrate [paths]    Dry-run same-value padding replacement (4/8/12/16/24 -> Theme tokens).
                     Pass --apply to write files and create a backup; --backup-dir overrides
                     the default artifact location.
  undo <backup-dir>  Restore files from a backup created by `migrate --apply`.
  report [value]     Print the raw padding literal histogram (count, files); pass a literal
                     value to list every occurrence path:line for manual off-scale review.

Rules intentionally mirror the HarmonyOS approach: only same-value literals are replaced,
so rendering is unchanged. Base scale is 4/8/12/16/24; off-scale optical corrections such
as 6/10/14/18 (documented in docs/audits/layout-spacing-2026-10-19/ios.md) and dynamic
scoreboard palettes are left alone.
"""

from __future__ import annotations

import argparse
import datetime as _dt
import json
import os
import re
import shutil
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_ROOT = ROOT / "jifen"
THEME_DIR = SRC_ROOT / "Core" / "Theme"
BASELINE_PATH = Path(__file__).resolve().parent / "theme_token_baseline.json"

DEFAULT_MIGRATION_PATHS = [
    "jifen/Core/Components",
    "jifen/Features/Home",
    "jifen/Features/Records",
    "jifen/Features/Feedback",
    "jifen/Features/Membership",
    "jifen/Features/Account",
]

# Same-value tokens only. Base scale: 4/8/12/16/24.
PADDING_TOKENS = {
    "4": "Theme.xs",
    "8": "Theme.sm",
    "12": "Theme.spacing",
    "16": "Theme.padding",
    "24": "Theme.lg",
}

EDGE = r"(?:(?:\.[A-Za-z_][A-Za-z0-9_]*|\[[^\]]*\])\s*,\s*)?"
PADDING_RE = re.compile(
    r"(\.padding\(\s*" + EDGE + r")([0-9]+(?:\.[0-9]+)?)(\s*\))"
)
RAW_PADDING_AUDIT_RE = re.compile(
    r"\.padding\(\s*" + EDGE + r"[0-9]+(?:\.[0-9]+)?\s*\)"
)
HEX_COLOR_RE = re.compile(r'(?:Color|UIColor)\(\s*hex:\s*"#?[0-9A-Fa-f]{6,8}"\s*\)')
CHROME_BLACK_RE = re.compile(r"Color\.black\.opacity\(0\.(?:25|35)\)")


def blank_comments_and_strings(text: str) -> str:
    """Return text with comments/string contents replaced by spaces (same length)."""
    out = list(text)
    i = 0
    n = len(text)
    state = "code"
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if state == "code":
            if c == "/" and nxt == "/":
                out[i] = out[i + 1] = " "
                i += 2
                state = "line_comment"
                continue
            if c == "/" and nxt == "*":
                out[i] = out[i + 1] = " "
                i += 2
                state = "block_comment"
                continue
            if c == '"':
                state = "string"
                i += 1
                continue
            i += 1
        elif state == "line_comment":
            if c == "\n":
                state = "code"
            else:
                out[i] = " "
            i += 1
        elif state == "block_comment":
            if c == "*" and nxt == "/":
                out[i] = out[i + 1] = " "
                i += 2
                state = "code"
                continue
            if c != "\n":
                out[i] = " "
            i += 1
        else:  # string
            if c == "\\":
                out[i] = " "
                if i + 1 < n and text[i + 1] != "\n":
                    out[i + 1] = " "
                i += 2
                continue
            if c == '"':
                state = "code"
                i += 1
                continue
            if c != "\n":
                out[i] = " "
            i += 1
    return "".join(out)


def blank_comments_only(text: str) -> str:
    """Return text with comments replaced by spaces, keeping string literals intact."""
    out = list(text)
    i = 0
    n = len(text)
    state = "code"
    while i < n:
        c = text[i]
        nxt = text[i + 1] if i + 1 < n else ""
        if state == "code":
            if c == "/" and nxt == "/":
                out[i] = out[i + 1] = " "
                i += 2
                state = "line_comment"
                continue
            if c == "/" and nxt == "*":
                out[i] = out[i + 1] = " "
                i += 2
                state = "block_comment"
                continue
            if c == '"':
                state = "string"
            i += 1
        elif state == "line_comment":
            if c == "\n":
                state = "code"
            else:
                out[i] = " "
            i += 1
        elif state == "block_comment":
            if c == "*" and nxt == "/":
                out[i] = out[i + 1] = " "
                i += 2
                state = "code"
                continue
            if c != "\n":
                out[i] = " "
            i += 1
        else:  # string
            if c == "\\":
                i += 2
                continue
            if c == '"':
                state = "code"
            i += 1
    return "".join(out)


def swift_files(paths: list[str] | None = None) -> list[Path]:
    if paths:
        roots = [ROOT / p for p in paths]
    else:
        roots = [SRC_ROOT]
    files: list[Path] = []
    for root in roots:
        if root.is_file() and root.suffix == ".swift":
            files.append(root)
        elif root.is_dir():
            files.extend(sorted(root.rglob("*.swift")))
    return sorted(set(files))


def rel(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def count_metrics(path: Path) -> dict[str, int]:
    text = path.read_text(encoding="utf-8")
    code = blank_comments_and_strings(text)
    code_keep_strings = blank_comments_only(text)
    metrics = {
        "raw_padding": len(RAW_PADDING_AUDIT_RE.findall(code)),
        "raw_hex_color": 0,
        "hardcoded_chrome": len(CHROME_BLACK_RE.findall(code_keep_strings)),
    }
    if THEME_DIR not in path.parents:
        metrics["raw_hex_color"] = len(HEX_COLOR_RE.findall(code_keep_strings))
    return metrics


def collect_counts() -> dict[str, dict[str, int]]:
    result: dict[str, dict[str, int]] = {}
    for path in swift_files():
        m = count_metrics(path)
        if any(m.values()):
            result[rel(path)] = m
    return dict(sorted(result.items()))


def load_baseline() -> dict[str, dict[str, int]]:
    if not BASELINE_PATH.exists():
        return {}
    return json.loads(BASELINE_PATH.read_text(encoding="utf-8"))


def cmd_baseline(_args: argparse.Namespace) -> int:
    counts = collect_counts()
    BASELINE_PATH.write_text(json.dumps(counts, ensure_ascii=False, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    totals = Counter()
    for m in counts.values():
        totals.update(m)
    print(f"Wrote {rel(BASELINE_PATH)} with {len(counts)} files")
    for key in ("raw_padding", "raw_hex_color", "hardcoded_chrome"):
        print(f"  {key}: {totals[key]}")
    return 0


def cmd_audit(_args: argparse.Namespace) -> int:
    baseline = load_baseline()
    current = collect_counts()
    violations: list[str] = []
    totals = Counter()
    base_totals = Counter()
    for path, m in current.items():
        totals.update(m)
        allowed = baseline.get(path, {})
        base_totals.update(allowed)
        for key, value in m.items():
            limit = allowed.get(key, 0)
            if value > limit:
                if path not in baseline:
                    violations.append(f"{path}: new file adds {key}={value} (baseline 0)")
                else:
                    violations.append(f"{path}: {key} {limit} -> {value}")
    print("Theme token ratchet audit")
    for key in ("raw_padding", "raw_hex_color", "hardcoded_chrome"):
        print(f"  {key}: {totals[key]} (baseline {base_totals[key]})")
    if violations:
        print(f"\nFAIL: {len(violations)} regression(s):")
        for v in violations[:80]:
            print(f"  - {v}")
        if len(violations) > 80:
            print(f"  ... and {len(violations) - 80} more")
        print("\nReplace new literals with Theme tokens, or run `python3 scripts/theme_tokens.py baseline` only for intentional changes.")
        return 1
    print("\nOK: no new raw padding/hex colors/hardcoded chrome buttons beyond baseline.")
    return 0


def migrate_file(path: Path, apply: bool, backup_dir: Path | None) -> tuple[int, Counter, str | None]:
    original = path.read_text(encoding="utf-8")
    code = blank_comments_and_strings(original)
    pieces: list[str] = []
    last = 0
    replaced = Counter()
    for m in PADDING_RE.finditer(code):
        literal = m.group(2)
        token = PADDING_TOKENS.get(literal)
        if token is None:
            continue
        pieces.append(original[last:m.start()])
        pieces.append(m.group(1) + token + m.group(3))
        last = m.end()
        replaced[literal] += 1
    if not replaced:
        return 0, replaced, None
    pieces.append(original[last:])
    updated = "".join(pieces)
    if apply:
        assert backup_dir is not None
        dest = backup_dir / rel(path)
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(path, dest)
        path.write_text(updated, encoding="utf-8")
    return sum(replaced.values()), replaced, updated if not apply else None


def cmd_migrate(args: argparse.Namespace) -> int:
    paths = args.paths or DEFAULT_MIGRATION_PATHS
    files = swift_files(paths)
    backup_dir: Path | None = None
    if args.apply:
        stamp = _dt.datetime.now().strftime("%Y%m%d-%H%M%S")
        backup_dir = Path(args.backup_dir).expanduser() if args.backup_dir else Path.home() / "Library/Developer/jifen-ios-test-artifacts/theme-token-migration" / stamp
        backup_dir.mkdir(parents=True, exist_ok=True)

    total = 0
    total_by_value = Counter()
    changed_files: list[tuple[str, int, Counter]] = []
    for path in files:
        count, replaced, _ = migrate_file(path, args.apply, backup_dir)
        if count:
            total += count
            total_by_value.update(replaced)
            changed_files.append((rel(path), count, replaced))

    mode = "APPLIED" if args.apply else "DRY-RUN"
    print(f"Theme token padding migration ({mode})")
    for path, count, replaced in changed_files:
        detail = ", ".join(f"{k}->{PADDING_TOKENS[k]} x{v}" for k, v in sorted(replaced.items(), key=lambda kv: int(kv[0])))
        print(f"  {path}: {count} ({detail})")
    print(f"\n{len(changed_files)} files, {total} replacements")
    for literal in sorted(PADDING_TOKENS, key=int):
        print(f"  {literal} -> {PADDING_TOKENS[literal]}: {total_by_value[literal]}")
    if args.apply:
        manifest = {
            "createdAt": _dt.datetime.now().isoformat(timespec="seconds"),
            "paths": paths,
            "replacements": total,
            "files": [p for p, _, _ in changed_files],
        }
        assert backup_dir is not None
        (backup_dir / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"\nBackup written to {backup_dir}")
        print(f"Undo with: python3 scripts/theme_tokens.py undo {backup_dir}")
    else:
        print("\nNo files written. Re-run with --apply to write (backup is created automatically).")
    return 0


def cmd_undo(args: argparse.Namespace) -> int:
    backup_dir = Path(args.backup_dir).expanduser()
    manifest_path = backup_dir / "manifest.json"
    if not manifest_path.exists():
        print(f"Missing manifest: {manifest_path}", file=sys.stderr)
        return 1
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    restored = 0
    for relpath in manifest.get("files", []):
        src = backup_dir / relpath
        dst = ROOT / relpath
        if not src.exists():
            print(f"Missing backup file: {src}", file=sys.stderr)
            return 1
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        restored += 1
    print(f"Restored {restored} files from {backup_dir}")
    return 0


def cmd_report(args: argparse.Namespace) -> int:
    """Print raw padding literal distribution; list occurrences for one value."""
    occurrences: dict[str, list[str]] = {}
    for path in swift_files():
        text = path.read_text(encoding="utf-8")
        code = blank_comments_and_strings(text)
        for m in PADDING_RE.finditer(code):
            literal = m.group(2)
            line = text[:m.start()].count("\n") + 1
            occurrences.setdefault(literal, []).append(f"{rel(path)}:{line}: {m.group(0).strip()}")
    if args.value is not None:
        literal = args.value
        entries = occurrences.get(literal, [])
        print(f"Raw padding literal {literal}: {len(entries)} occurrence(s)")
        for entry in entries:
            print(f"  {entry}")
        return 0
    print("Raw padding literal histogram (literal | occurrences | files | token)")
    for literal in sorted(occurrences, key=float):
        entries = occurrences[literal]
        files = {entry.split(":", 1)[0] for entry in entries}
        token = PADDING_TOKENS.get(literal, "off-scale (keep)")
        print(f"  {literal:>5} | {len(entries):4d} | {len(files):3d} | {token}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("audit", help="ratchet audit against baseline").set_defaults(func=cmd_audit)
    sub.add_parser("baseline", help="rewrite baseline from current tree").set_defaults(func=cmd_baseline)

    m = sub.add_parser("migrate", help="same-value padding migration")
    m.add_argument("--apply", action="store_true", help="write changes (default is dry-run)")
    m.add_argument("--backup-dir", help="backup directory for --apply")
    m.add_argument("paths", nargs="*", help="file or directory paths (defaults to prioritized modules)")
    m.set_defaults(func=cmd_migrate)

    u = sub.add_parser("undo", help="restore from a migration backup")
    u.add_argument("backup_dir")
    u.set_defaults(func=cmd_undo)

    r = sub.add_parser("report", help="raw padding literal histogram / occurrence list")
    r.add_argument("value", nargs="?", help="literal value to list (e.g. 10)")
    r.set_defaults(func=cmd_report)

    args = parser.parse_args()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
