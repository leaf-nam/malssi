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
    if len(blocks) not in (1, 2):
        raise ValueError("Provide one shared note or Play then App Store notes")
    play, apple = blocks[0].strip(), blocks[-1].strip()
    for note, limit in ((play, 500), (apple, 4000)):
        if not note or len(note) > limit or version not in note.splitlines()[0]:
            raise ValueError(f"Check version and length of notes (max {limit})")
    return version, build, play, apple


def prepare():
    pubspec = Path("pubspec.yaml").read_text()
    version, _ = version_of(pubspec)
    base = os.getenv("BASE_SHA")
    previous = None
    if base:
        if not re.fullmatch("[0-9a-f]{40}", base):
            raise ValueError("Invalid base revision")
        previous = subprocess.check_output(["git", "show", base + ":pubspec.yaml"], text=True)
    branch = os.environ["RELEASE_BRANCH"]
    if branch == "main" and os.getenv("GITHUB_EVENT_NAME") == "workflow_dispatch":
        branch = f"release/{version}"
    version, build, play, apple = validate(
        branch, pubspec, previous,
        Path(f"docs/releases/{version}.md").read_text())
    root = Path("build/release-notes")
    changes = root / "android/ko-KR/changelogs"
    changes.mkdir(parents=True, exist_ok=True)
    (changes / f"{build}.txt").write_text(play)
    (root / "ios.txt").write_text(apple)
    pr = os.getenv("RELEASE_PR", "")
    suffix = f"\n\n포함: #{int(pr)} 말씨 {version} 릴리스" if pr else ""
    (root / "github.md").write_text(play + suffix + "\n")
    if os.getenv("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print(f"version={version}\nbuild={build}", file=out)
    print(f"Release {version}+{build}, Play {len(play)}, App Store {len(apple)}")


if __name__ == "__main__":
    prepare()
