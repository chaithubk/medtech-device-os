#!/usr/bin/env python3
"""Write the job summary of one Yocto build job as Markdown.

Reads what bitbake left in the build directory: one log per image, buildstats, and the
package manifest and image file in the deploy directory. Each image gets its own row, so
building a second image never hides the first.

Order: result per image, failures, warnings, package changes, layers, slowest tasks.
Nothing is collapsed: the summary has to be readable without opening anything.
"""
import argparse
import re
import subprocess
from collections import Counter
from pathlib import Path

LOG_LINES = 20  # lines shown per failed task
SLOWEST = 25


def read(path):
    return path.read_text(errors="replace") if path.is_file() else ""


def number(pattern, text):
    """Last match of a pattern with one numeric group, or None."""
    found = re.findall(pattern, text)
    return float(found[-1]) if found else None


def failures(log):
    """[(recipe, task, last log lines)] from bitbake's 'Log data follows' blocks."""
    found = []
    blocks = re.finditer(
        r"^ERROR: Logfile of failure stored in: \S*?/([^/\s]+)/[^/\s]+/temp/log\.(do_\w+)\S*\n"
        r"(?:Log data follows:\n((?:[ ]?\|.*\n?)*))?",
        log,
        re.M,
    )
    for block in blocks:
        lines = [re.sub(r"^ ?\| ?", "", line) for line in (block[3] or "").splitlines()]
        found.append((block[1], block[2], lines[-LOG_LINES:]))
    return found


def other_errors(log):
    """Errors without a task log, such as a parse error."""
    lines = re.findall(r"^ERROR: (.+)", log, re.M)
    return [line for line in dict.fromkeys(lines) if not line.startswith("Task (")][:LOG_LINES]


def warnings(log):
    """Each warning once, with its count. The recipe prefix is dropped to merge repeats."""
    lines = re.findall(r"^(?:.*\.\.\.)?WARNING: (.+)", log, re.M)
    return Counter(re.sub(r"^(\S+\.bb(append)?|\S+ do_\w+): ", "", line).strip() for line in lines)


def packages(manifest):
    """{package: version} from an image manifest ('name arch version' per line)."""
    rows = (line.split() for line in manifest.splitlines())
    return {row[0]: row[2] for row in rows if len(row) == 3}


def package_changes(old, new):
    rows = []
    for name in sorted(old.keys() | new.keys()):
        if old.get(name) != new.get(name):
            rows.append(f"| {name} | {old.get(name, 'not installed')} | {new.get(name, 'removed')} |")
    return rows


def stats_dir(build, image):
    """Buildstats of the bitbake run that built this image."""
    runs = sorted((build / "tmp/buildstats").glob(f"*/{image}-[0-9]*"))
    return runs[-1].parent if runs else None


def slowest(stats):
    tasks = []
    for path in stats.glob("*/do_*"):
        seconds = number(r"Elapsed time: ([\d.]+)", read(path))
        if seconds is not None:
            tasks.append((seconds, path.parent.name, path.name))
    return sorted(tasks, reverse=True)[:SLOWEST]


def megabytes(size):
    return f"{size / 1e6:.1f} MB"


def size_cell(size, old):
    if size is None:
        return "n/a"
    if old is None:
        return megabytes(size)
    change = size - old
    return f"{megabytes(size)} ({'no change' if change == 0 else f'{change / 1e6:+.1f} MB'})"


def layer_rows(yocto):
    for git_dir in sorted(yocto.glob("*/.git")):
        commit = subprocess.run(
            ["git", "-C", git_dir.parent, "rev-parse", "HEAD"], capture_output=True, text=True, check=True
        ).stdout.strip()
        yield f"| {git_dir.parent.name} | `{commit}` |"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--title", required=True)
    parser.add_argument("--build-dir", type=Path, default=Path("yocto/build"))
    parser.add_argument("--machine", required=True)
    parser.add_argument("--image-ext", required=True, help="image file to measure, such as ext4 or wic.gz")
    parser.add_argument("--job-status", required=True, help="success, failure or cancelled")
    parser.add_argument("--baseline", type=Path, required=True, help="manifests and sizes of the last main build")
    parser.add_argument("--save-baseline", type=Path, help="write this build's manifests and sizes here")
    parser.add_argument("images", nargs="+", metavar="IMAGE=LOG", help="log name is relative to the build directory")
    args = parser.parse_args()

    icon = {"success": "✅", "cancelled": "⚪"}.get(args.job_status, "❌")
    out = [
        f"## {icon} {args.title}",
        "",
        "| Image | Result | Build time | Reused from cache | Size (change from `main`) |",
        "|---|---|---:|---:|---:|",
    ]
    logs = read(args.build_dir / "preflight.log")
    changes, timings, all_built = [], [], True

    for image, _, log_name in (item.partition("=") for item in args.images):
        log = read(args.build_dir / log_name)
        logs += "\n" + log
        name = f"{image}-{args.machine}.rootfs"
        deploy = args.build_dir / "tmp/deploy/images" / args.machine
        file = deploy / f"{name}.{args.image_ext}"
        size = file.stat().st_size if file.is_file() else None
        manifest = read(deploy / f"{name}.manifest")
        stats = stats_dir(args.build_dir, image)

        built = "Tasks Summary" in log and "all succeeded" in log and size is not None
        all_built &= built
        seconds = number(r"Elapsed time: ([\d.]+)", read(stats / "build_stats")) if stats else None
        time = f"{int(seconds // 60)}m {int(seconds % 60):02d}s" if seconds is not None else "n/a"
        reuse = number(r"Sstate summary: .*\((\d+)% match", log)
        old_size = number(r"(\d+)", read(args.baseline / f"{image}.size"))
        out.append(
            f"| `{image}` | {'✅ built' if built else '❌ not built'} | {time} "
            f"| {'n/a' if reuse is None else f'{reuse:.0f}%'} | {size_cell(size, old_size)} |"
        )

        old_manifest = read(args.baseline / f"{image}.manifest")
        if manifest and old_manifest:
            rows = package_changes(packages(old_manifest), packages(manifest))
            changes += [f"\n`{image}`: {len(rows) or 'no'} package changes"]
            if rows:
                changes += ["", "| Package | `main` | This build |", "|---|---|---|", *rows]
        elif manifest:
            changes += [f"\n`{image}`: {len(packages(manifest))} packages, no `main` build to compare with"]
        if stats:
            rows = [f"| {s:.0f} | {recipe} | {task} |" for s, recipe, task in slowest(stats)]
            timings += ["", f"## Yocto build timing: `{image}`", "", "| Seconds | Recipe | Task |", "|---:|---|---|", *rows]
            tasks = [path.name for path in stats.glob("*/do_*")]
            restored = sum(name.endswith("_setscene") for name in tasks)
            timings += ["", f"Tasks executed: {len(tasks) - restored}; restored from sstate (setscene): {restored}"]
            timings += ["", *re.findall(r"Sstate summary: .*", log)[-1:]]
        if args.save_baseline and built:
            args.save_baseline.mkdir(parents=True, exist_ok=True)
            (args.save_baseline / f"{image}.manifest").write_text(manifest)
            (args.save_baseline / f"{image}.size").write_text(f"{size}\n")

    failed = failures(logs)
    errors = [] if failed else other_errors(logs)
    if failed or errors:
        out += ["", "### Failures"]
        for recipe, task, lines in failed:
            out += ["", f"**{recipe}** `{task}`", "", "````text", *lines, "````"]
        if errors:
            out += ["", "````text", *errors, "````"]
    elif args.job_status == "failure":
        where = "after the images were built" if all_built else "outside bitbake"
        out += ["", f"The job failed {where}. Open the red step in the job log."]

    warned = warnings(logs)
    if warned:
        out += ["", "### Warnings", "", "| Count | Warning |", "|---:|---|"]
        out += [f"| {count} | {text.replace('|', chr(92) + '|')} |" for text, count in warned.most_common()]
    if changes:
        out += ["", "### Packages", *changes]
    layers = list(layer_rows(args.build_dir.parent))
    if layers:
        out += ["", "## Yocto layers", "", "| Layer | Commit |", "|---|---|", *layers]
    out += timings
    print("\n".join(out) + "\n")


if __name__ == "__main__":
    main()
