#!/usr/bin/env python3
"""Move the service recipes to the versions that medtech-platform runs on main.

Reads the image tags in the platform's docker-compose.yml, then sets PV and SRCREV in
each service recipe that is behind. medtech-system.bb follows the newest telemetry
contract that those services pin, so the image never installs older schemas than a
service was built for. A recipe is never moved back to an older version. Repositories
come from SRC_URI in the recipes, and the platform has the same owner as the services.

Writes the pull request text to BODY_FILE and prints its title, or prints nothing when
every recipe is current. Used by .github/workflows/update-versions.yml. Needs gh.

Usage: update-services.py BODY_FILE
"""
import json
import re
import subprocess
import sys
from pathlib import Path

LAYER = Path(__file__).parents[1] / "yocto/meta-medtech"
SERVICES = {  # recipe: name in the pull request title
    "medtech-vitals-publisher": "publisher",
    "medtech-edge-analytics": "edge",
    "medtech-clinician-ui": "ui",
}
CONTRACT_RECIPE = "recipes-core/medtech-system/medtech-system.bb"

BODY = """\
## Summary
- Ships the service versions that `medtech-platform` runs on `main`, where its system tests passed.

| Component | Before | After | Changes |
|---|---|---|---|
{rows}

## Related Issues
- None

## Before the Change
- The image ships older versions than `medtech-platform`.

## After the Change
- The image ships the versions in the table, each pinned to the commit of its release tag.

## Changes Made
{files}

## Testing & Verification
- `CI Status` covers the full image build, QEMU smoke, fault scenarios and device to cloud.

## Checklist
- [ ] `CI Status` is green
- [ ] Release notes read: a new dependency, setting, file or MQTT topic also needs a recipe or access list change here
"""


def gh(path):
    command = ["gh", "api", "-H", "Accept: application/vnd.github.raw+json", path]
    return subprocess.run(command, check=True, stdout=subprocess.PIPE, text=True).stdout


def parse(version):
    match = re.fullmatch(r"v?(\d+)\.(\d+)\.(\d+)", version)
    if not match:
        raise SystemExit(f"not a release version: {version!r}")
    return tuple(map(int, match.groups()))


def source(text):
    """The GitHub owner/repo that a recipe fetches."""
    return re.search(r"git://github\.com/([\w.-]+/[\w.-]+?)\.git;", text).group(1)


def platform_tag(compose, repo):
    tags = re.findall(rf"^\s*image:\s*ghcr\.io/{re.escape(repo)}:([^\s#]+)", compose, re.M)
    if len(set(tags)) != 1:
        raise SystemExit(f"expected one {repo} image in docker-compose.yml, found {tags}")
    return tags[0]


def pinned(text, variable):
    return re.search(rf'^{variable} = "([^"]+)"$', text, re.M).group(1)


def pin(text, **values):
    """Set each variable, which must be assigned exactly once."""
    for variable, value in values.items():
        text, count = re.subn(rf'^{variable} = "[^"]*"$', f'{variable} = "{value}"', text, flags=re.M)
        if count != 1:
            raise SystemExit(f"expected one {variable} line, found {count}")
    return text


def update(layer, fetch):
    """Edit the recipes under layer. Return [(repo, old, new, old_rev, new_rev, recipe)]."""
    changes, edits, contracts, compose = [], {}, [], None

    for name in SERVICES:
        recipe = f"recipes-services/{name}/{name}_1.0.bb"
        text = (layer / recipe).read_text()
        repo = source(text)
        if compose is None:
            owner = repo.split("/")[0]
            compose = fetch(f"repos/{owner}/medtech-platform/contents/docker-compose.yml?ref=main")
        old, rev, tag = pinned(text, "PV"), pinned(text, "SRCREV"), platform_tag(compose, repo)
        if parse(tag) > parse(old):
            new_rev = json.loads(fetch(f"repos/{repo}/commits/{tag}"))["sha"]
            edits[recipe] = pin(text, PV=tag.lstrip("v"), SRCREV=new_rev)
            changes.append((repo, f"v{old}", tag, rev, new_rev, recipe))
            rev = new_rev
        contracts.append(json.loads(fetch(f"repos/{repo}/contents/contracts/contract-pin.json?ref={rev}")))

    if not changes:
        return []

    contract = max(contracts, key=lambda c: parse(c["tag"]))
    text = (layer / CONTRACT_RECIPE).read_text()
    old, tag, new_rev = pinned(text, "VITALS_CONTRACT_VERSION"), contract["tag"], contract["commit_sha"]
    if parse(tag) > parse(old):
        edits[CONTRACT_RECIPE] = pin(text, PV=tag.lstrip("v"), SRCREV=new_rev, VITALS_CONTRACT_VERSION=tag)
        changes.append((source(text), old, tag, pinned(text, "SRCREV"), new_rev, CONTRACT_RECIPE))

    for recipe, text in edits.items():
        (layer / recipe).write_text(text)
    return changes


def title(changes):
    names = [(repo.split("/")[1], new.lstrip("v")) for repo, _, new, *_ in changes]
    parts = [f"{SERVICES[name]} {version}" for name, version in names if name in SERVICES]
    return "chore(deps): bump " + ", ".join(parts)


def body(changes):
    url = "https://github.com"
    return BODY.format(
        rows="\n".join(
            f"| `{repo.split('/')[1]}` | {old} | [{new}]({url}/{repo}/releases/tag/{new}) "
            f"| [compare]({url}/{repo}/compare/{old_rev}...{new_rev}) |"
            for repo, old, new, old_rev, new_rev, _ in changes
        ),
        files="\n".join(f"- `yocto/meta-medtech/{recipe}`: version and commit" for *_, recipe in changes),
    )


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    found = update(LAYER, gh)
    if found:
        Path(sys.argv[1]).write_text(body(found))
        print(title(found))
