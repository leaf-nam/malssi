import copy
import unittest

from merged import release_pr
from prepare import FAILED_BASE, recovery_allowed


class MergedReleaseTest(unittest.TestCase):
    repo = "leaf-nam/malssi"
    pr = {
        "number": 278, "merged_at": "2027-01-01T13:51:55Z",
        "merge_commit_sha": FAILED_BASE,
        "base": {"ref": "main", "repo": {"full_name": repo}},
        "head": {"ref": "release/1.1.4", "repo": {"full_name": repo}},
    }

    def test_merged_release(self):
        self.assertEqual(release_pr([self.pr], self.repo, FAILED_BASE), (278, "release/1.1.4"))

    def test_direct_push_wrong_commit_unmerged_and_fork_do_not_publish(self):
        self.assertIsNone(release_pr([], self.repo, FAILED_BASE))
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
            self.assertIsNone(release_pr([pr], self.repo, FAILED_BASE))

    def test_only_unchanged_failed_release_can_retry(self):
        version = ("1.1.4", "11")
        paths = ["fastlane/Fastfile", ".github/workflows/store-release.yml"]
        self.assertTrue(recovery_allowed(FAILED_BASE, version, paths))
        self.assertFalse(recovery_allowed("a" * 40, version, paths))
        self.assertFalse(recovery_allowed(FAILED_BASE, ("1.1.4", "12"), paths))
        self.assertFalse(recovery_allowed(FAILED_BASE, version, paths + ["lib/app.dart"]))
        self.assertFalse(recovery_allowed(FAILED_BASE, version, []))
