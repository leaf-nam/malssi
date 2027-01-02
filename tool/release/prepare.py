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
    apple = blocks[1].strip() if len(blocks) > 1 else play
    if not apple or len(apple) > 4000 or version not in apple.splitlines()[0]:
        raise ValueError("Check App Store release notes version and length (max 4000)")
    return version, build, play, apple


# v1.1.4 was already submitted to Play by #282. Only the Apple pipeline
# may catch up from this exact base with unchanged app sources.
PLAY_BASE = "5e136de56d3260b46f933b7c7e5d8e35418c3773"


def apple_only(base, version, paths):
    return (base == PLAY_BASE and version == ("1.1.4", "11")
            and bool(paths) and all(
                path in {".github/workflows/store-release.yml", "fastlane/Fastfile",
                         "fastlane/cloud_build.rb", "AGENTS.md",
                         "ios/MalssiWidget/Info.plist", "ios/Runner.xcodeproj/project.pbxproj"}
                or path.startswith(("tool/release/", "docs/workflow/", "docs/progress/"))
                for path in paths))


def prepare():
    pubspec = Path("pubspec.yaml").read_text()
    version, _ = version_of(pubspec)
    base = os.getenv("BASE_SHA")
    previous = None
    existing_sha = ""
    if base:
        if not re.fullmatch("[0-9a-f]{40}", base):
            raise ValueError("Invalid base revision")
        previous = subprocess.check_output(["git", "show", base + ":pubspec.yaml"], text=True)
        if base == PLAY_BASE and version_of(previous) == version_of(pubspec):
            paths = subprocess.check_output(
                ["git", "diff", "--no-renames", "--name-only", base, "HEAD"], text=True
            ).splitlines()
            if apple_only(base, version_of(pubspec), paths):
                tag = subprocess.check_output(["git", "rev-parse", "refs/tags/v1.1.4^{commit}"], text=True).strip()
                if tag != PLAY_BASE:
                    raise ValueError("Unexpected v1.1.4 tag")
                existing_sha = "2bfa964d32c88443814f6e87d66d1fadb094b805"
                ios = subprocess.check_output(
                    ["git", "rev-parse", "refs/tags/v1.1.4-ios.1^{commit}"], text=True
                ).strip()
                if ios != existing_sha:
                    raise ValueError("Unexpected iOS recovery tag")
                subprocess.run(["git", "diff", "--exit-code", ios, "HEAD", "--", "ios"], check=True)
                print("v1.1.4 already submitted to Play. Only App Store submission will run.")
                previous = None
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
            print(f"existing_sha={existing_sha}", file=out)
            print(f"version={version}\nbuild={build}", file=out)
    print(f"Release {version}+{build}, Play {len(play)}")


if __name__ == "__main__":
    prepare()
