# Security

Send vulnerability reports through GitHub's [private reporting form](https://github.com/tstyr/daymark/security/advisories/new). For a self-hosted installation, contact its operator privately as well. Include the version, impact and a reproduction using synthetic data. Keep credentials, real records and personal information out of public issues.

Public client builds may include their HTTPS API URL and a publishable or anon key. Access depends on authenticated RPCs, database ownership policies and server validation. OAuth secrets, database credentials, JWT signing material, Google token encryption keys and signing keys belong outside the source tree and client archives.

Before releasing, scan the current source, reachable Git history, CI logs and unpacked artifacts with redaction enabled. Rotate any credential that may have been exposed before proceeding. Coordinate destructive history changes with the owner. Follow the [release and recovery procedures](docs/operations.md) for changes to hosted deployments.
