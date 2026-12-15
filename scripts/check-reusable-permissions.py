#!/usr/bin/env python3
"""Fail when a caller of a local reusable workflow grants less than its nested jobs request.

GitHub rejects such a run at start ("The nested job 'x' is requesting 'actions: write',
but is only allowed 'actions: read'"), and only when that caller runs. actionlint does
not check it, so a workflow that runs rarely (release.yml) can break unnoticed.

Usage: check-reusable-permissions.py [workflows-dir]
"""
import sys
from pathlib import Path

import yaml

LEVEL = {"none": 0, "read": 1, "write": 2}


def scopes(perms):
    """Normalise a permissions block to {scope: level}. None means 'not set'."""
    if perms is None:
        return None
    if isinstance(perms, str):  # read-all / write-all
        level = LEVEL["write" if perms == "write-all" else "read"]
        return {"*": level}
    return {k: LEVEL.get(str(v), 0) for k, v in perms.items()}


def allowed(ceiling, scope):
    if ceiling is None:
        return None  # unknown: repository default applies; not checked
    return ceiling.get(scope, ceiling.get("*", 0))


def main():
    wf_dir = Path(sys.argv[1] if len(sys.argv) > 1 else ".github/workflows")
    docs = {p.name: yaml.safe_load(p.read_text()) for p in sorted(wf_dir.glob("*.yml"))}
    errors = []
    for caller, doc in docs.items():
        top = scopes(doc.get("permissions"))
        for job_id, job in (doc.get("jobs") or {}).items():
            uses = job.get("uses", "")
            if not uses.startswith("./.github/workflows/"):
                continue
            callee = docs.get(Path(uses).name)
            if callee is None:
                continue
            ceiling = scopes(job.get("permissions"))
            if ceiling is None:
                ceiling = top
            for nested_id, nested in (callee.get("jobs") or {}).items():
                requested = scopes(nested.get("permissions")) or {}
                for scope, level in requested.items():
                    cap = allowed(ceiling, scope)
                    if cap is not None and level > cap:
                        errors.append(
                            f"{caller}: job '{job_id}' calls {Path(uses).name}, whose job "
                            f"'{nested_id}' requests {scope}: "
                            f"{[k for k, v in LEVEL.items() if v == level][0]} "
                            f"but the caller allows only "
                            f"{[k for k, v in LEVEL.items() if v == cap][0]}"
                        )
    for e in errors:
        print(f"::error::{e}")
    if errors:
        return 1
    print("Reusable workflow permissions: callers grant everything their nested jobs request.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
