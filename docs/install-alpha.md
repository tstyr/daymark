## Web

Extract the archive and serve its contents over HTTPS. Serve the demo archive on a separate static origin. An official archive requires the Daymark host's authentication callback and API routes. See [Web hosting](https://github.com/tstyr/daymark/blob/main/docs/web-hosting.md) for self-hosted builds.

## Windows

Use Windows 10 or 11 on an x64 PC. Extract the portable ZIP before running daymark.exe, or open the MSI to install. Keep the executable beside its DLLs and data directory. Windows may display a SmartScreen warning because the Daymark binaries and installer are unsigned.

## Android

The APK targets ARM64 devices running Android 8.0 or later. Verify the APK signature before installing. An unsigned release candidate is for inspection. An upgrade requires the same application ID and signing key as the installed copy.

## Alpha limitations

The demo resets when it closes or reloads. The official build's Calendar and Tasks sync is paused pending OAuth review. The JSON export covers current workspace records and study history. Full restore is unavailable. The CSV is a summary. Release candidates may be updated before public distribution.

Verify the package against the accompanying SHA256SUMS.txt file before installing or deploying.
