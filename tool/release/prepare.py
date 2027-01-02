"""Validate the release branch, version and store notes. No network access."""
import os
import re
import subprocess
from pathlib import Path


def version_of(pubspec):
    match = re.search(r"^version: (\d+\.\d+\.\d+)\+([1-9]\d*)$", pubspec, re.M)
    if not match:
        raise ValueError("Expected version: X.Y.Z+N in pubspec.yaml")
    return match.groups()


def validate(branch, pubspec, previous, markdown):
    version, build = version_of(pubspec)
    if branch != f"release/{version}":
        raise ValueError("Release branch must match pubspec.yaml")
    if previous:
        old, number = version_of(previous)
        if tuple(map(int, version.split("."))) <= tuple(map(int, old.split("."))) or int(build) <= int(number):
            raise ValueError("Both app version and Android build number must increase")
    blocks = re.findall(r"^```(?:text)?\n(.*?)^```[ \t]*$", markdown, re.M | re.S)
    if not blocks:
        raise ValueError("Missing Google Play release notes")
    play = blocks[0].strip()
    if not play or len(play) > 500 or version not in play.splitlines()[0]:
        raise ValueError("Check Google Play release notes version and length (max 500)")
    return version, build, play


# The #278 environment rejection happened before tag creation and Play upload.
# This exact base can be used only until the next main push.
FAILED_BASE = "78ec1538b1017f01726f21013060f10bd5c236cc"


def recovery_allowed(base, version, paths):
    return (base == FAILED_BASE and version == ("1.1.4", "11")
            and bool(paths) and all(
                path in {".github/workflows/store-release.yml", "fastlane/Fastfile", "AGENTS.md"}
                or path.startswith(("tool/release/", "docs/workflow/", "docs/progress/"))
                for path in paths))


def prepare():
    pubspec = Path("pubspec.yaml").read_text()
    version, _ = version_of(pubspec)
    base = os.getenv("BASE_SHA")
    previous = None
    if base:
        if not re.fullmatch("[0-9a-f]{40}", base):
            raise ValueError("Invalid base revision")
        previous = subprocess.check_output(["git", "show", base + ":pubspec.yaml"], text=True)
        if base == FAILED_BASE and version_of(previous) == version_of(pubspec):
            paths = subprocess.check_output(
                ["git", "diff", "--no-renames", "--name-only", base, "HEAD"], text=True
            ).splitlines()
            if recovery_allowed(base, version_of(pubspec), paths):
                print("Recovering unpublished #278 with unchanged app sources")
                previous = None
    branch = os.environ["RELEASE_BRANCH"]
    if branch == "main" and os.getenv("GITHUB_EVENT_NAME") == "workflow_dispatch":
        branch = f"release/{version}"
    version, build, play = validate(
        branch, pubspec, previous,
        Path(f"docs/releases/{version}.md").read_text())
    root = Path("build/release-notes")
    changes = root / "android/ko-KR/changelogs"
    changes.mkdir(parents=True, exist_ok=True)
    (changes / f"{build}.txt").write_text(play)
    pr = os.getenv("RELEASE_PR", "")
    suffix = f"\n\n포함: #{int(pr)} 말씨 {version} 릴리스" if pr else ""
    (root / "github.md").write_text(play + suffix + "\n")
    if os.getenv("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print(f"version={version}\nbuild={build}", file=out)
    print(f"Release {version}+{build}, Play {len(play)}")


if __name__ == "__main__":
    prepare()
