"""Resolve a main push to its merged release PR. Direct pushes cannot publish."""
import json
import os
import re
import sys


def release_pr(pulls, repo, sha):
    matches = [
        pr for pr in pulls
        if pr.get("merged_at") and pr["merge_commit_sha"] == sha
        and pr["base"]["ref"] == "main"
        and pr["base"]["repo"]["full_name"] == repo
        and (pr["head"]["repo"] or {}).get("full_name") == repo
        and re.fullmatch(r"release/\d+\.\d+\.\d+", pr["head"]["ref"])
    ]
    if len(matches) > 1:
        raise ValueError("Ambiguous release PR")
    if matches:
        return int(matches[0]["number"]), matches[0]["head"]["ref"]


if __name__ == "__main__":
    result = release_pr(json.load(sys.stdin), os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_SHA"])
    if result:
        number, branch = result
        print(f"pr={number}")
        print(f"branch={branch}")
