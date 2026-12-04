## Web

Extract the archive and serve its contents over HTTPS. Serve the demo archive on a separate static origin. An official archive requires the Daymark host's authentication callback and API routes. See [Web hosting](https://github.com/tstyr/daymark/blob/main/docs/web-hosting.md) for self-hosted builds.

## Windows

Use Windows 10 or 11 on an x64 PC. Extract the portable ZIP before running `daymark.exe` and keep it beside its DLLs and data directory. The optional demo MSI was verified in Windows Sandbox by installing, launching and uninstalling it. Windows may display a SmartScreen warning because the Daymark executable and MSI are unsigned.

## Android

Download the signed APK and `SHA256SUMS-Android.txt` from [GitHub Releases](https://github.com/tstyr/daymark/releases/tag/v0.2.1-alpha.1). The APK supports Android 8.0 or later on ARM64. Check the download, then open it on your device. If Android asks, allow installation from the browser or file manager you opened it with. You can turn that permission off afterward.

Install later APKs over the existing Daymark app. The package ID is `dev.daymark.daymark`. Android requires the signing key to match the installed copy. If you have a development build signed with another key, export the data you need before removing it. The official workspace still requires an approved test account.

## Checksums

For Android, compare the result with `SHA256SUMS-Android.txt`. For the Web and Windows ZIPs, use `SHA256SUMS.txt`. For the Windows MSI, use `SHA256SUMS-Windows-MSI.txt`.

```powershell
Get-FileHash -Algorithm SHA256 .\Daymark-0.2.1-alpha.1-Android-arm64.apk
```

```sh
sha256sum Daymark-0.2.1-alpha.1-Android-arm64.apk
```

With Android SDK Build Tools, run `apksigner verify --print-certs Daymark-0.2.1-alpha.1-Android-arm64.apk`. Compare the signer's certificate SHA-256 with the fingerprint in the release notes.

## Alpha limitations

The demo resets when it closes or reloads. The official build's Calendar and Tasks sync is paused pending OAuth review. The JSON export covers current workspace records and study history. Full restore is unavailable. The CSV is a summary. Release candidates may be updated before public distribution.

Verify the package against the accompanying SHA256SUMS.txt file before installing or deploying.
