"""Build one Daymark release candidate and write its checksums."""

import argparse
import base64
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit
from urllib.request import urlopen
from zipfile import ZIP_DEFLATED, ZipFile

from configure_pwa import configure_pwa


ROOT = Path(__file__).resolve().parents[1]
OFFICIAL_SITE = "https://daymark.hakaa.dev"
SIGNING = (
    "DAYMARK_ANDROID_KEYSTORE",
    "DAYMARK_ANDROID_STORE_PASSWORD",
    "DAYMARK_ANDROID_KEY_ALIAS",
    "DAYMARK_ANDROID_KEY_PASSWORD",
)

LOCAL_BUILD_PATHS = {
    spelling.lower().encode(encoding)
    for path in (ROOT, Path.home())
    for spelling in (str(path), path.as_posix(), path.as_uri())
    for encoding in ("utf-8", "utf-16-le")
}


def run(command, env=None):
    subprocess.run(command, cwd=ROOT, env=env, check=True)


def public_key(value):
    if not isinstance(value, str) or len(value) > 1024:
        return False
    if re.fullmatch(r"sb_publishable_[a-zA-Z0-9_-]{8,512}", value):
        return True
    try:
        header, claims, signature = value.split(".")
        decoded = json.loads(base64.urlsafe_b64decode(claims + "=" * (-len(claims) % 4)))
        return bool(header and signature) and isinstance(decoded, dict) and decoded.get("role") == "anon"
    except (UnicodeError, ValueError):
        return False


def official_defines(path, options):
    config_url = OFFICIAL_SITE + "/daymark.connection.json"
    with urlopen(config_url, timeout=10) as response:
        if response.geturl() != config_url:
            raise ValueError("Unexpected redirect for the official connection")
        raw = response.read(8193)
    if len(raw) > 8192:
        raise ValueError("Official connection exceeds 8 KiB")
    connection = json.loads(raw)
    if connection.get("supabaseUrl") != OFFICIAL_SITE or not public_key(connection.get("publishableKey")):
        raise ValueError("Official connection lacks a verified endpoint and public client key")
    if connection.get("googleLoginEnabled") is not True or connection.get("realtime") is not False:
        raise ValueError("Official connection must support Google login and polling")
    defines = {
        "DAYMARK_DISTRIBUTION": "official",
        "SUPABASE_URL": OFFICIAL_SITE,
        "SUPABASE_PUBLISHABLE_KEY": connection["publishableKey"],
        "DAYMARK_REALTIME_ENABLED": "false",
        "DAYMARK_GOOGLE_CALENDAR_ENABLED": "false",
        "DAYMARK_GOOGLE_TASKS_ENABLED": "false",
    }
    for value, name in [(options.privacy_url, "DAYMARK_PRIVACY_URL"), (options.terms_url, "DAYMARK_TERMS_URL")]:
        if value:
            url = urlsplit(value)
            if url.scheme != "https" or url.netloc != urlsplit(OFFICIAL_SITE).netloc or url.query or url.fragment:
                raise ValueError("Service policies must be HTTPS pages on the official domain")
            defines[name] = value
    path.write_text(json.dumps(defines), encoding="utf-8")
    return f"--dart-define-from-file={path}"


def zip_tree(payload, target, folder=""):
    with ZipFile(target, "x", ZIP_DEFLATED, compresslevel=6) as archive:
        for file in sorted(payload.rglob("*")):
            if not file.is_file():
                continue
            name = file.relative_to(payload)
            if any(part.startswith(".") for part in name.parts):
                continue
            if file.is_symlink() or file.name == "daymark.connection.json" or file.suffix in {".pdb", ".jks", ".pem", ".key"}:
                raise ValueError(f"Unexpected package member: {name.as_posix()}")
            check_build_path(file.read_bytes(), name.as_posix())
            archive.write(file, folder + name.as_posix())
    with ZipFile(target) as archive:
        if archive.testzip() is not None:
            raise ValueError("Invalid ZIP output")


def check_build_path(data, name):
    lower = data.lower()
    if any(path in lower for path in LOCAL_BUILD_PATHS):
        raise ValueError(f"Build path present in distribution member: {name}")


def prepare_native_release(flutter):
    dart = str(Path(flutter).with_name("dart.bat")) if flutter.endswith(".bat") else "dart"
    run([dart, "run", "scripts/prepare_release.dart"])


def copy_notice(destination, version, distribution, signing):
    shutil.copyfile(ROOT / "LICENSE", destination / "LICENSE.txt")
    shutil.copyfile(ROOT / "docs/assets.md", destination / "THIRD-PARTY.md")
    template = (ROOT / "docs/install-alpha.md").read_text(encoding="utf-8")
    (destination / "INSTALL.md").write_text(
        f"# Daymark {version}\n\nChannel: {distribution}\n\nSigning: {signing}\n\n" + template,
        encoding="utf-8",
    )


def package_windows(options, flutter, flags, scratch, output, version, build, prefix):
    windows_build = ROOT / "build/windows"
    run([flutter, "build", "windows", *flags, f"--split-debug-info={scratch / 'symbols'}"])
    payload = scratch / "portable"
    shutil.copytree(windows_build / "x64/runner/Release", payload, ignore=shutil.ignore_patterns("*.pdb"))
    if not (payload / "daymark.exe").is_file() or not (payload / "data/app.so").is_file():
        raise ValueError("Missing Windows x64 release files")
    if not options.vc_redist:
        raise ValueError("Provide the Visual Studio app-local x64 CRT directory with --vc-redist")
    for name in ("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll"):
        shutil.copyfile(options.vc_redist / name, payload / name)
    copy_notice(payload, version, options.distribution, "The Daymark executable and MSI are unsigned.")
    zip_tree(payload, output / f"{prefix}-Windows-x64.zip", "Daymark/")
    demo = options.distribution == "demo"
    first, second, _ = version.split("-", 1)[0].split(".")
    product = "Daymark Demo" if demo else "Daymark"
    upgrade = "e9c98d20-d6a0-44d7-ae5d-4cd5a212a34f" if demo else "7a19ef1d-a096-402b-9611-0d2990a4ec5d"
    shortcut = "00c9cf6a-0a1b-4d13-9012-f115832987a2" if demo else "90fe50bc-d4ae-400f-bc07-fb28f1b10922"
    msi = output / f"{prefix}-Windows-x64.msi"
    run([
        options.wix, "build", "-arch", "x64", "-pdbtype", "none",
        "-d", f"BuildRoot={payload}",
        "-d", f"ProductName={product}",
        "-d", f"ProductVersion={first}.{second}.{build}",
        "-d", f"ProductUpgradeCode={upgrade}",
        "-d", f"ShortcutComponentCode={shortcut}",
        "-d", "ProductId=" + options.distribution,
        "packaging/Daymark.wxs", "-o", str(msi),
    ])
    check_build_path(msi.read_bytes(), msi.name)


def package_android(options, flutter, flags, output, scratch, prefix):
    env = os.environ.copy()
    for key in SIGNING:
        if not options.android_signed:
            env.pop(key, None)
    if options.android_signed and (options.distribution != "official" or not all(env.get(key) for key in SIGNING)):
        raise ValueError("A signed build requires the official target and all four existing signing settings")
    if options.aab and not options.android_signed:
        raise ValueError("Only a signed Android App Bundle is a release candidate")
    env["DAYMARK_ANDROID_DEMO"] = "true" if options.distribution == "demo" else "false"
    # Regenerate the registrant for release, then keep the package URI mapping
    # used by the AOT compiler when compiling that generated Dart code.
    setup = [flag for flag in flags if flag != "--no-pub"]
    run([flutter, "build", "apk", *setup, "--config-only", "--target-platform=android-arm64"], env)
    prepare_native_release(flutter)
    # The Flutter Android plugin writes its APK under the project build directory.
    command = [flutter, "build", "apk", *flags, "--target-platform=android-arm64",
               "--split-per-abi", f"--split-debug-info={scratch / 'symbols'}"]
    apk = ROOT / "build/app/outputs/flutter-apk/app-arm64-v8a-release.apk"
    unsigned = ROOT / "build/app/outputs/apk/release/app-arm64-v8a-release-unsigned.apk"
    for path in (apk, unsigned):
        path.unlink(missing_ok=True)
    run(command, env)
    source = apk if apk.exists() else unsigned
    with ZipFile(source) as archive:
        names = set(archive.namelist())
        if archive.testzip() is not None or not {
            "AndroidManifest.xml", "classes.dex", "lib/arm64-v8a/libapp.so", "lib/arm64-v8a/libflutter.so"
        }.issubset(names):
            raise ValueError("Invalid ARM64 release APK")
        if any(name.startswith("lib/") and not name.startswith("lib/arm64-v8a/") for name in names):
            raise ValueError("Unexpected APK architecture")
        for member in archive.infolist():
            if not member.is_dir():
                check_build_path(archive.read(member), member.filename)
    if options.apksigner is None:
        raise ValueError("Use --apksigner from Android build-tools to verify the APK")
    signature = subprocess.run([options.apksigner, "verify", str(source)], capture_output=True)
    if (signature.returncode == 0) != options.android_signed:
        raise ValueError("APK signing state does not match the requested candidate")
    suffix = "" if options.android_signed else "-unsigned"
    shutil.copyfile(source, output / f"{prefix}-Android-arm64{suffix}.apk")
    if options.aab:
        run([flutter, "build", "appbundle", *flags, "--target-platform=android-arm64", f"--split-debug-info={scratch / 'symbols'}"], env)
        bundle = ROOT / "build/app/outputs/bundle/release/app-release.aab"
        with ZipFile(bundle) as archive:
            for member in archive.infolist():
                if not member.is_dir():
                    check_build_path(archive.read(member), member.filename)
        shutil.copyfile(bundle, output / f"{prefix}-Android-arm64.aab")
    return "Signed with the configured Android release key." if options.android_signed else "Unsigned ARM64 APK for engineering review. Android cannot install it."


def package_web(flutter, flags, scratch, output, prefix, version, distribution):
    payload = scratch / "web-build"
    run([flutter, "build", "web", *flags, "--no-web-resources-cdn", "--pwa-strategy=none", f"--output={payload}"])
    if json.loads((payload / "version.json").read_text(encoding="utf-8"))["version"] != version:
        raise ValueError("Unexpected Web version")
    for path in ("index.html", "main.dart.js", "canvaskit/canvaskit.wasm"):
        if not (payload / path).is_file():
            raise ValueError(f"Missing Web asset: {path}")
    configure_pwa(payload, demo=distribution == "demo")
    copy_notice(payload, version, distribution, "Static Web package. Verify the archive checksum before deploying.")
    zip_tree(payload, output / f"{prefix}-Web.zip")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("platform", choices=("windows", "android", "web"))
    parser.add_argument("distribution", choices=("official", "demo"))
    parser.add_argument("output", type=Path)
    parser.add_argument("--flutter", default=os.getenv("DAYMARK_FLUTTER", "flutter"))
    parser.add_argument("--wix", default="wix")
    parser.add_argument("--vc-redist", type=Path)
    parser.add_argument("--apksigner")
    parser.add_argument("--android-signed", action="store_true")
    parser.add_argument("--aab", action="store_true")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--privacy-url", default=os.getenv("DAYMARK_PRIVACY_URL"))
    parser.add_argument("--terms-url", default=os.getenv("DAYMARK_TERMS_URL"))
    options = parser.parse_args()
    version, build = re.search(r"^version: ([a-zA-Z0-9.-]+)\+(\d+)$",
        (ROOT / "pubspec.yaml").read_text(encoding="utf-8"), re.M).groups()
    output = options.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    if any(output.iterdir()):
        raise ValueError("Choose an empty output directory")
    prefix = f"Daymark-{version}-{options.distribution}"
    flutter = options.flutter
    run([flutter, "pub", "get", "--enforce-lockfile"] + (["--offline"] if options.offline else []))
    target = "lib/main.dart" if options.distribution == "official" else "lib/main_demo.dart"
    flags = ["--release", "--no-pub", "--target", target]
    if options.distribution == "demo":
        flags += ["--dart-define=DAYMARK_NAME=Daymark Demo"]
    with TemporaryDirectory(prefix="daymark-candidate-") as temporary:
        scratch = Path(temporary)
        if options.distribution == "official":
            flags += [official_defines(scratch / "official.json", options)]
        if options.platform == "windows":
            prepare_native_release(flutter)
            package_windows(options, flutter, flags, scratch, output, version, build, prefix)
            signing = "The Daymark executable and MSI are unsigned."
        elif options.platform == "android":
            signing = package_android(options, flutter, flags, output, scratch, prefix)
        else:
            package_web(flutter, flags, scratch, output, prefix, version, options.distribution)
            signing = "Static Web package."
    copy_notice(output, version, options.distribution, signing)
    (output / "RELEASE-NOTES.md").write_text(
        (ROOT / "docs/public-alpha-notes.md").read_text(encoding="utf-8"), encoding="utf-8"
    )
    with (output / "SHA256SUMS.txt").open("w", encoding="ascii", newline="\n") as manifest:
        for file in sorted(output.iterdir()):
            if file.name != "SHA256SUMS.txt":
                with file.open("rb") as stream:
                    digest = sha256()
                    for block in iter(lambda: stream.read(1024 * 1024), b""):
                        digest.update(block)
                    manifest.write(f"{digest.hexdigest()}  {file.name}\n")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Candidate build stopped: {error}")
