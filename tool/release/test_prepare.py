import unittest
from prepare import validate


class ReleaseTest(unittest.TestCase):
    def check_release(self, branch="release/1.1.4", old="1.1.3+10", note="말씨 1.1.4입니다.", extra=""):
        return validate(branch, "version: 1.1.4+11", f"version: {old}", f"```\n{note}\n```\n{extra}")

    def test_common_and_separate_store_notes(self):
        _, _, play, ios = self.check_release()
        self.assertEqual(play, ios)
        self.assertEqual(self.check_release(extra="```\n1.1.4 iOS\n```")[3], "1.1.4 iOS")
        with self.assertRaises(ValueError):
            self.check_release(extra="```\n1.1.3 iOS\n```")

    def test_block_invalid_releases(self):
        for params in (dict(branch="main"), dict(branch="release/1.1.5"),
                       dict(old="1.1.4+9"), dict(old="1.1.3+11"), dict(note=""),
                       dict(note="1.1.4" + "가" * 496), dict(note="1.1.3")):
            with self.subTest(params=params), self.assertRaises(ValueError):
                self.check_release(**params)
