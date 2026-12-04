"""Initialize the Linux service settings without printing any credentials."""

import base64
import hashlib
import hmac
import json
import os
import secrets
import time
from pathlib import Path

os.umask(0o077)
directory = Path("/etc/daymark")
directory.mkdir(exist_ok=True, mode=0o700)
site = "https://daymark.hakaa.dev"


def retained(name, generate):
    path = directory / name
    try:
        with path.open("x", encoding="ascii") as stream:
            stream.write(generate())
    except FileExistsError:
        pass
    return path.read_text(encoding="ascii").strip()


def env_file(name, values):
    path = directory / name
    temporary = path.with_suffix(".new")
    temporary.write_text(
        "".join(f"{key}={value}\n" for key, value in values.items()),
        encoding="ascii",
    )
    os.replace(temporary, path)


def base64_url(value):
    return base64.urlsafe_b64encode(value).decode("ascii").rstrip("=")


secret = retained("jwt-secret", lambda: secrets.token_hex(32))
provider_key = retained(
    "google-token-key", lambda: base64.b64encode(secrets.token_bytes(32)).decode("ascii")
)


def issue(role):
    now = int(time.time())
    header = base64_url(b'{"alg":"HS256","typ":"JWT"}')
    payload = base64_url(
        json.dumps(
            {
                "role": role,
                "iss": "supabase",
                "aud": "authenticated",
                "iat": now,
                "exp": now + 5 * 365 * 86400,
            },
            separators=(",", ":"),
        ).encode("ascii")
    )
    message = f"{header}.{payload}"
    signature = hmac.new(secret.encode("ascii"), message.encode("ascii"), hashlib.sha256)
    return f"{message}.{base64_url(signature.digest())}"


anon = retained("anon-token", lambda: issue("anon"))
service_role = retained("service-role-token", lambda: issue("service_role"))
socket = "host=/var/run/postgresql&sslmode=disable"
env_file(
    "auth.env",
    {
        "GOTRUE_DB_DRIVER": "postgres",
        "GOTRUE_DB_DATABASE_URL": (
            f"postgresql://supabase_auth_admin@localhost:5544/daymark?{socket}"
            "&options=-c%20search_path%3Dauth%2Cextensions"
        ),
        "GOTRUE_DB_NAMESPACE": "auth",
        "GOTRUE_DB_MAX_POOL_SIZE": 3,
        "GOTRUE_API_HOST": "127.0.0.1",
        "GOTRUE_API_PORT": 18374,
        "PORT": 18374,
        "GOTRUE_SITE_URL": site,
        "API_EXTERNAL_URL": site + "/auth/v1",
        "GOTRUE_URI_ALLOW_LIST": (
            site + "/auth/callback,http://127.0.0.1:43837/auth/callback,dev.daymark.app://auth/callback"
        ),
        "GOTRUE_JWT_SECRET": secret,
        "GOTRUE_JWT_AUD": "authenticated",
        "GOTRUE_JWT_ADMIN_ROLES": "service_role",
        "GOTRUE_JWT_DEFAULT_GROUP_NAME": "authenticated",
        "GOTRUE_JWT_EXP": 3600,
        "GOTRUE_SECURITY_REFRESH_TOKEN_ROTATION_ENABLED": "true",
        "GOTRUE_EXTERNAL_GOOGLE_ENABLED": "false",
        "GOTRUE_EXTERNAL_EMAIL_ENABLED": "false",
        "GOTRUE_EXTERNAL_PHONE_ENABLED": "false",
        "GOTRUE_EXTERNAL_ANONYMOUS_USERS_ENABLED": "false",
        "GOTRUE_DISABLE_SIGNUP": "false",
        "LOG_LEVEL": "warn",
    },
)
env_file(
    "rest.env",
    {
        "PGRST_DB_URI": f"postgresql://authenticator@localhost:5544/daymark?{socket}",
        "PGRST_DB_SCHEMAS": "public",
        "PGRST_DB_EXTRA_SEARCH_PATH": "public,extensions",
        "PGRST_DB_ANON_ROLE": "anon",
        "PGRST_DB_POOL": 3,
        "PGRST_DB_MAX_ROWS": 1000,
        "PGRST_DB_CONFIG": "false",
        "PGRST_SERVER_HOST": "127.0.0.1",
        "PGRST_SERVER_PORT": 18375,
        "PGRST_JWT_SECRET": secret,
        "PGRST_LOG_LEVEL": "warn",
    },
)
env_file(
    "google.env",
    {
        "SUPABASE_URL": "http://127.0.0.1:18377",
        "SUPABASE_ANON_KEY": anon,
        "SUPABASE_SERVICE_ROLE_KEY": service_role,
        "DAYMARK_WEB_ORIGINS": site,
        "DAYMARK_GOOGLE_REDIRECT_URL": site + "/functions/v1/google/callback",
        "DAYMARK_GOOGLE_TOKEN_KEY": provider_key,
    },
)
public_file = directory / "public-connection.json"
public_file.write_text(
    json.dumps(
        {
            "supabaseUrl": site,
            "publishableKey": anon,
            "realtime": False,
            "googleLoginEnabled": False,
        }
    )
    + "\n",
    encoding="ascii",
)
