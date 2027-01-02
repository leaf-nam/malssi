import copy
import unittest

from merged import release_pr
from prepare import PLAY_BASE, apple_only


class MergedReleaseTest(unittest.TestCase):
    repo = "leaf-nam/malssi"
    pr = {
        "number": 282, "merged_at": "2027-01-01T13:51:55Z",
        "merge_commit_sha": PLAY_BASE,
        "base": {"ref": "main", "repo": {"full_name": repo}},
        "head": {"ref": "release/1.1.4", "repo": {"full_name": repo}},
    }

    def test_merged_release(self):
        self.assertEqual(release_pr([self.pr], self.repo, PLAY_BASE), (282, "release/1.1.4"))

    def test_direct_push_wrong_commit_unmerged_and_fork_do_not_publish(self):
        self.assertIsNone(release_pr([], self.repo, PLAY_BASE))
        self.assertIsNone(release_pr([self.pr], self.repo, "a" * 40))
        for field, value in (("merged_at", None), ("head.repo", None),
                             ("head.repo.full_name", "fork/malssi"), ("head.ref", "fix/app"),
                             ("base.ref", "release/1.1.4")):
            pr = copy.deepcopy(self.pr)
            target = pr
            *parents, key = field.split(".")
            for part in parents:
                target = target[part]
            target[key] = value
            self.assertIsNone(release_pr([pr], self.repo, PLAY_BASE))

    def test_apple_only_requires_exact_tag_base_and_unchanged_app(self):
        version = ("1.1.4", "11")
        paths = ["fastlane/Fastfile", ".github/workflows/store-release.yml"]
        paths += ["ios/MalssiWidget/Info.plist", "ios/Runner.xcodeproj/project.pbxproj"]
        self.assertFalse(apple_only(PLAY_BASE, version, paths + ["ios/Runner/Info.plist"]))
        self.assertTrue(apple_only(PLAY_BASE, version, paths))
        self.assertFalse(apple_only("a" * 40, version, paths))
        self.assertFalse(apple_only(PLAY_BASE, ("1.1.4", "12"), paths))
        self.assertFalse(apple_only(PLAY_BASE, version, paths + ["lib/app.dart"]))
        self.assertFalse(apple_only(PLAY_BASE, version, []))
