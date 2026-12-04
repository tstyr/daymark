# Security

Use the repository’s private vulnerability reporting channel once a maintainer enables it. For a self-hosted environment, contact its operator privately. Include the affected version, impact and synthetic steps to observe the issue. Keep confidential data and live credentials out of reports and attachments.

Google OAuth Secrets, Supabase server keys, signing keys and token-encryption keys belong in the server’s secret manager or an explicitly configured local secret store. Deploy only after validating RLS, real OAuth callbacks, platform notifications and live Realtime ownership with test accounts. Before release, scan the project tree, full Git history and unpacked build artifacts with redaction enabled.

If a credential is exposed, invalidate it through the provider and update affected deployments. Coordinate any Git history change with the repository owner.
