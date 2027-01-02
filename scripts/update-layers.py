#!/usr/bin/env python3
"""Move the Yocto layer pins in yocto/layers*.lock to their newest commits.

poky follows its newest point release tag of the same series (yocto-5.0.x). Every other
layer has no releases, so it follows the tip of its pinned branch.

Writes the pull request text to BODY_FILE and prints its title, or prints nothing when
every pin is current. Used by .github/workflows/update-versions.yml.

Usage: update-layers.py BODY_FILE
"""
import re
import subprocess
import sys
from pathlib import Path

YOCTO = Path(__file__).parents[1] / "yocto"
LOCKS = ("layers.lock", "layers-raspberrypi.lock")
POKY_SERIES = {"scarthgap": "5.0"}
LAYER = re.compile(r"^(?P<name>[^#\s]\S*)\s+(?P<url>\S+)\s+(?P<branch>\S+)\s+(?P<commit>[0-9a-f]{40})$", re.M)

BODY = """\
## Summary
- Brings upstream fixes from the same Yocto release series into both images.

| Layer | Before | After | Changes |
|---|---|---|---|
{rows}

## Related Issues
- None

## Before the Change
- The images build from older layer commits.

## After the Change
- The images build from the commits in the table.

## Changes Made
{files}

## Testing & Verification
- `CI Status` covers the QEMU image build, smoke, fault scenarios and device to cloud.
- `Build all targets` builds the Raspberry Pi 4 image, because this PR has the `build-all-targets` label.
- Most packages rebuild, so CI takes longer than usual.

## Checklist
- [ ] `CI Status` is green
- [ ] `Build all targets` is green (not a required check)
"""


def ls_remote(url, pattern):
    """Return {ref: commit} for the refs of a remote that match pattern."""
    command = ["git", "ls-remote", url, pattern]
    lines = subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True).stdout.splitlines()
    return {ref: commit for commit, ref in (line.split("\t") for line in lines)}


def newest(name, url, branch, refs):
    """Return (label, commit) of the version to pin."""
    if name != "poky":
        commit = refs(url, f"refs/heads/{branch}")[f"refs/heads/{branch}"]
        return commit[:12], commit
    series = POKY_SERIES[branch]
    tags = refs(url, f"refs/tags/yocto-{series}.*")
    points = [int(m.group(1)) for t in tags if (m := re.fullmatch(rf"refs/tags/yocto-{re.escape(series)}\.(\d+)", t))]
    tag = f"yocto-{series}.{max(points)}"
    # The ^{} entry is the commit that an annotated tag points at.
    return tag, tags.get(f"refs/tags/{tag}^{{}}") or tags[f"refs/tags/{tag}"]


def update(yocto, refs):
    """Edit the lock files. Return [(name, url, old, label, new, lock)]."""
    changes = []
    for lock in LOCKS:
        text = (yocto / lock).read_text()
        for layer in LAYER.finditer(text):
            name, url, branch, old = layer.group("name", "url", "branch", "commit")
            label, new = newest(name, url, branch, refs)
            if new != old:
                text = text.replace(old, new)
                changes.append((name, url.removesuffix(".git"), old, label, new, lock))
        (yocto / lock).write_text(text)
    return changes


def body(changes):
    return BODY.format(
        rows="\n".join(
            f"| `{name}` | `{old[:12]}` | `{label}` | [compare]({url}/compare/{old}...{new}) |"
            for name, url, old, label, new, _ in changes
        ),
        files="\n".join(f"- `yocto/{lock}`: layer commits" for lock in dict.fromkeys(c[-1] for c in changes)),
    )


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    found = update(YOCTO, ls_remote)
    if found:
        Path(sys.argv[1]).write_text(body(found))
        print("build(deps): bump yocto layers")
