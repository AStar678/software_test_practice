#!/usr/bin/env python3
"""Verify the administrator web resource graph and, optionally, the packaged Spring Boot jar.

The legacy employee web console has been removed: index.html now redirects to admin.html and the
employee experience lives in the Flutter app. This check keeps the administrator console self-contained
and proves the Maven resource whitelist ships every referenced file without resurrecting old modules.

    python3 scripts/check_web_resources.py --repo .. --jar target/pandora-backend-0.1.0.jar
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import zipfile
from datetime import datetime, timezone
from pathlib import Path

RESULTS: list[dict] = []
SCRIPT_ORDER = [
    "admin/core.js",
    "admin/employees.js",
    "admin/organization.js",
    "admin/company.js",
    "admin/hr.js",
    "admin/store-import.js",
    "admin/boot.js",
]
REQUIRED_FILES = [
    "admin.html",
    "index.html",
    *SCRIPT_ORDER,
    "admin/admin.css",
    "admin/潘多拉-手账主题.css",
    "admin/潘多拉-手账标记.svg",
]
REMOVED_LEGACY_FILES = [
    "潘多拉-交互原型.html",
    "潘多拉-交互原型.js",
    "潘多拉-交互原型.css",
    "潘多拉-api.js",
    "潘多拉-个人资料.js",
    "潘多拉-每日事项.js",
    "潘多拉-日程视图.js",
    "潘多拉-任务表单.js",
    "潘多拉-标签评论.js",
]


def check(name: str, condition: bool, evidence=None) -> None:
    RESULTS.append({"check": name, "pass": bool(condition), "evidence": evidence})
    print(("PASS  " if condition else "FAIL  ") + name + ("" if condition else f"  -> {evidence}"))


def references(html: str) -> list[tuple[str, str]]:
    """Return (kind, path) for local stylesheets, scripts and images, in document order."""
    found: list[tuple[str, str]] = []
    for match in re.finditer(r'<(link|script|img)\b[^>]*?(?:href|src)="([^"]+)"', html):
        kind, path = match.group(1), match.group(2)
        if re.match(r"^(https?:|data:|//)", path):
            continue
        found.append((kind, path))
    return found


def without_query(path: str) -> tuple[str, str | None]:
    if "?" not in path:
        return path, None
    name, query = path.split("?", 1)
    version = None
    for part in query.split("&"):
        if part.startswith("v="):
            version = part[2:]
    return name, version


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo", type=Path, default=Path(".."))
    parser.add_argument("--jar", type=Path, default=None)
    parser.add_argument("--output", type=Path, default=None)
    args = parser.parse_args()
    repo = args.repo.resolve()
    admin = repo / "admin.html"
    index = repo / "index.html"
    pom = repo / "backend" / "pom.xml"
    admin_html = admin.read_text(encoding="utf-8")
    index_html = index.read_text(encoding="utf-8")
    pom_text = pom.read_text(encoding="utf-8")

    missing_required = [name for name in REQUIRED_FILES if not (repo / name).is_file()]
    check("10.1 the administrator console and its own assets exist", not missing_required, {"missing": missing_required})

    refs = references(admin_html)
    names = [without_query(path)[0] for _, path in refs]
    check(
        "10.1 the administrator page references real local resources only",
        all((repo / name).is_file() for name in names),
        {"missing": [name for name in names if not (repo / name).is_file()]},
    )
    check(
        "10.1 the administrator page does not depend on removed employee modules",
        not any(name.startswith("潘多拉-") for name in names),
        {"references": names},
    )
    matches = []
    for _, path in refs:
        name, version = without_query(path)
        if not name.endswith((".css", ".js", ".svg", ".png", ".jpg", ".jpeg", ".webp")):
            continue
        actual = hashlib.sha256((repo / name).read_bytes()).hexdigest()[:12]
        matches.append({
            "file": name,
            "query": version,
            "sha256Prefix": actual,
            "matches": version is None or version == actual,
        })
    check(
        "10.1 every cache-busting version equals the current file hash",
        all(row["matches"] for row in matches),
        {"mismatched": [row for row in matches if not row["matches"]], "files": matches},
    )
    scripts = [without_query(path)[0] for kind, path in refs if kind == "script"]
    check(
        "10.1 the administrator modules load in dependency order",
        scripts == SCRIPT_ORDER,
        {"scripts": scripts, "expected": SCRIPT_ORDER},
    )
    check(
        "10.1 index.html redirects to the administrator console without legacy modules",
        "admin.html" in index_html
        and "潘多拉-" not in index_html
        and all(name not in index_html for name in REMOVED_LEGACY_FILES),
        {"index": index_html.strip()[:300]},
    )
    check(
        "10.1 the administrator page has no retired role/scope editor",
        all(marker not in admin_html for marker in ("角色与授权", "updateRoleScopes", "grantRoles", "fManager", "fLevel")),
        {},
    )
    required_includes = ["<include>index.html</include>", "<include>admin.html</include>",
                         "<include>admin/**/*.css</include>", "<include>admin/**/*.js</include>",
                         "<include>admin/**/*.svg</include>"]
    check(
        "10.1 the Maven resource whitelist covers the administrator console",
        all(token in pom_text for token in required_includes),
        {"missing": [token for token in required_includes if token not in pom_text]},
    )
    check(
        "10.1 the Maven resource whitelist no longer ships legacy employee pages",
        "潘多拉-交互原型" not in pom_text and "潘多拉-api.js" not in pom_text,
        {},
    )

    if args.jar:
        jar = args.jar.resolve()
        check("10.1 the built backend jar exists", jar.is_file(), {"jar": str(jar)})
        if jar.is_file():
            with zipfile.ZipFile(jar) as archive:
                packed = set(archive.namelist())
                missing = [name for name in set(names) if "BOOT-INF/classes/static/" + name not in packed]
                differing = []
                for name in set(names):
                    entry = "BOOT-INF/classes/static/" + name
                    if entry in packed and archive.read(entry) != (repo / name).read_bytes():
                        differing.append(name)
                check("10.1 the built jar contains every referenced web resource", not missing, {"missing": sorted(missing)})
                check("10.1 packaged resources are byte-identical to the sources", not differing, {"differing": sorted(differing)})
                legacy_packed = [name for name in REMOVED_LEGACY_FILES if "BOOT-INF/classes/static/" + name in packed]
                check("10.1 the built jar does not ship removed employee web modules", not legacy_packed, {"legacy": legacy_packed})
                required_static = {"BOOT-INF/classes/static/" + name for name in REQUIRED_FILES}
                check(
                    "10.1 the built jar serves the administrator entry and redirect",
                    {"BOOT-INF/classes/static/admin.html", "BOOT-INF/classes/static/index.html"} <= packed
                    and all(entry in packed for entry in required_static),
                    {"missing": sorted(required_static - packed)},
                )
                if "BOOT-INF/classes/static/admin.html" in packed:
                    check(
                        "10.1 the built jar contains the current administrator markup",
                        "admin/hr.js".encode() in archive.read("BOOT-INF/classes/static/admin.html"),
                        {},
                    )

    passed = sum(1 for row in RESULTS if row["pass"])
    print(f"\n{passed}/{len(RESULTS)} checks passed")
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps({
            "generatedAt": datetime.now(timezone.utc).isoformat(),
            "passed": passed,
            "total": len(RESULTS),
            "checks": RESULTS,
        }, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"wrote {args.output}")
    return 0 if passed == len(RESULTS) else 1


if __name__ == "__main__":
    raise SystemExit(main())
