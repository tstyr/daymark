"""Read Google web client configuration on stdin and install it privately."""

import json
import os
import re
import subprocess
import sys
from pathlib import Path

os.umask(0o077)
path = Path("/etc/daymark")
base = "https://daymark.hakaa.dev"
payload = json.load(sys.stdin)
email = payload["testEmail"].strip().lower()
if not re.fullmatch(r"[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9.-]+\.[a-z]{2,}", email):
    raise ValueError("The tester email does not have a supported format")


def credentials(key, callback):
    options = payload[key]["web"]
    client = options["client_id"]
    secret = options["client_secret"]
    if not re.fullmatch(r"[0-9A-Za-z_-]+\.apps\.googleusercontent\.com", client):
        raise ValueError("Invalid Google OAuth client ID")
    if not re.fullmatch(r"[0-9A-Za-z_-]{16,200}", secret):
        raise ValueError("Invalid Google OAuth client secret")
    if callback not in options.get("redirect_uris", []):
        raise ValueError("Google OAuth configuration has an unexpected callback")
    return client, secret


login_callback = base + "/auth/v1/callback"
sync_callback = base + "/functions/v1/google/callback"
login_client, login_secret = credentials("login", login_callback)
sync_client, sync_secret = credentials("sync", sync_callback)
if login_client == sync_client:
    raise ValueError("A separate OAuth client is required for each purpose")

install_sql = Path("/opt/daymark-db/app/packaging/linux/allow-google-tester.sql").read_text()
sql_email = email.replace("'", "''")
sql = install_sql.replace("__DAYMARK_TEST_EMAIL__", sql_email)
subprocess.run(
    ["runuser", "-u", "postgres", "--", "psql", "-Xq", "-p", "5544",
     "-d", "daymark", "-v", "ON_ERROR_STOP=1"],
    input=sql, text=True, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
)


def write_env(filename, values):
    file = path / filename
    new = file.with_suffix(".new")
    new.write_text(
        "".join(f"{name}={value}\n" for name, value in values.items()),
        encoding="ascii",
    )
    os.replace(new, file)


write_env("auth-google.env", {
    "GOTRUE_EXTERNAL_GOOGLE_ENABLED": "true",
    "GOTRUE_EXTERNAL_GOOGLE_CLIENT_ID": login_client,
    "GOTRUE_EXTERNAL_GOOGLE_SECRET": login_secret,
    "GOTRUE_EXTERNAL_GOOGLE_REDIRECT_URI": login_callback,
    "GOTRUE_HOOK_BEFORE_USER_CREATED_ENABLED": "true",
    "GOTRUE_HOOK_BEFORE_USER_CREATED_URI": (
        "pg-functions://postgres/daymark_private/allow_google_tester"
    ),
})
write_env("sync-google.env", {
    "DAYMARK_GOOGLE_CLIENT_ID": sync_client,
    "DAYMARK_GOOGLE_CLIENT_SECRET": sync_secret,
})
print("Google login and sync settings were installed privately.")
