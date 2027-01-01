import base64
import json
import unittest

from preflight import check


def encoded(value):
    return base64.b64encode(value.encode()).decode()


class PreflightTest(unittest.TestCase):
    def test_only_ci_signing_path_allowed(self):
        props = "keyAlias=a\nkeyPassword=b\nstorePassword=c\nstoreFile="
        env = dict(ASC_KEY_ID="test", RELEASE_EMAIL="me@example.com", GMAIL_APP_PASSWORD="test",
                   XCODE_WORKFLOW_ID="11111111-1111-1111-1111-111111111111", ASC_ISSUER_ID="22222222-2222-2222-2222-222222222222",
                   PLAY_SERVICE_ACCOUNT_JSON=json.dumps(dict(type="service_account", client_email="test", private_key="test")),
                   ASC_KEY_P8_BASE64=encoded("BEGIN PRIVATE KEY"),
                   UPLOAD_KEYSTORE_BASE64=encoded("a" * 128),
                   ANDROID_KEY_PROPERTIES_BASE64=encoded(props + "upload-keystore.jks"))
        check(env)
        with self.assertRaises(ValueError):
            check(dict(env, ANDROID_KEY_PROPERTIES_BASE64=encoded(props + "/local/path")))
        with self.assertRaises(ValueError):
            check({})
