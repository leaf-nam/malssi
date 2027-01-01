import base64
import json
import unittest

from preflight import check


def encoded(value):
    return base64.b64encode(value.encode()).decode()


class PreflightTest(unittest.TestCase):
    def setUp(self):
        self.props = "keyAlias=a\nkeyPassword=b\nstorePassword=c\nstoreFile="
        self.env = {
            "PLAY_SERVICE_ACCOUNT_JSON": json.dumps(
                dict(type="service_account", client_email="test", private_key="test")
            ),
            "UPLOAD_KEYSTORE_BASE64": encoded("a" * 128),
            "ANDROID_KEY_PROPERTIES_BASE64": encoded(self.props + "upload-keystore.jks"),
        }

    def test_android_credentials_are_sufficient(self):
        check(self.env)

    def test_every_android_secret_is_required(self):
        for name in self.env:
            with self.subTest(name=name), self.assertRaises(KeyError):
                check({k: v for k, v in self.env.items() if k != name})

    def test_only_ci_signing_path_allowed(self):
        with self.assertRaises(ValueError):
            check(dict(self.env, ANDROID_KEY_PROPERTIES_BASE64=encoded(self.props + "/local/path")))
