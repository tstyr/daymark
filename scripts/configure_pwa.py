"""Add a manifest and a revision-pinned service worker to a Daymark Web build."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
from urllib.parse import quote


FILES = {
    "index.html", "main.dart.js", "main.dart.wasm", "main.dart.mjs",
    "flutter.js", "flutter_bootstrap.js", "oauth-return.js", "pwa.js",
    "version.json", "favicon.png", "manifest.webmanifest",
}
ASSET_DIRS = {"assets", "canvaskit", "fonts", "icons"}


def configure_pwa(build: Path, *, demo: bool) -> None:
    required = ["index.html", "flutter_bootstrap.js", "pwa.js", "pwa-worker.js"]
    if not all((build / path).is_file() for path in required):
        raise ValueError("Use the output directory of a complete Daymark Web build.")
    name = "Daymark Demo" if demo else "Daymark"
    manifest = {
        "id": "./", "name": name, "short_name": name, "start_url": "./",
        "scope": "./", "display": "standalone", "background_color": "#f2f3f5",
        "theme_color": "#24252b",
        "icons": [
            {"src": f"icons/daymark-{size}.png", "sizes": f"{size}x{size}",
             "type": "image/png", "purpose": "any maskable"}
            for size in (192, 512)
        ],
        "shortcuts": [
            {"name": label, "url": f"./?view={view}"}
            for label, view in (("Tasks", "tasks"), ("Study", "study"), ("Focus", "focus"))
        ],
    }
    (build / "manifest.webmanifest").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    body = (build / "pwa-worker.js").read_text(encoding="utf-8")
    assets = []
    for path in sorted(build.rglob("*")):
        if not path.is_file() or path.is_symlink():
            continue
        relative = path.relative_to(build)
        if relative.as_posix() in FILES or relative.parts[0] in ASSET_DIRS:
            assets.append((quote(relative.as_posix()), sha256(path.read_bytes()).hexdigest()))
    raw = json.dumps(assets, separators=(",", ":"))
    revision = sha256((raw + body).encode()).hexdigest()
    config = json.dumps({"revision": revision, "assets": assets}, separators=(",", ":"))
    (build / "service-worker.js").write_text(f"const DAYMARK_PWA = {config};\n{body}", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("build", type=Path)
    parser.add_argument("--demo", action="store_true")
    arguments = parser.parse_args()
    configure_pwa(arguments.build, demo=arguments.demo)
