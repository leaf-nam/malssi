"""Validate secret formats on the production runner. Never print secret values."""
import base64
import json
import os
import re

def check(env):
    account = json.loads(env["PLAY_SERVICE_ACCOUNT_JSON"])
    if account["type"] != "service_account" or not account["client_email"] or not account["private_key"]:
        raise ValueError("Play credentials")
    if len(base64.b64decode(env["UPLOAD_KEYSTORE_BASE64"], validate=True)) < 100:
        raise ValueError("Keystore")
    properties = base64.b64decode(env["ANDROID_KEY_PROPERTIES_BASE64"], validate=True).decode()
    if not re.search(r"(?m)^storeFile=upload-keystore\.jks\s*$", properties):
        raise ValueError("Expected storeFile=upload-keystore.jks")
    for field in ("keyAlias", "keyPassword", "storePassword"):
        if not re.search(rf"(?m)^{field}=\S+", properties):
            raise ValueError(field)


if __name__ == "__main__":
    try:
        check(os.environ)
    except (KeyError, ValueError, TypeError):
        raise SystemExit("Check store-production Android secrets against the runbook")
