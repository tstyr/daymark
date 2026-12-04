# Hosted release and recovery

The hosted workspace uses Nginx, Supabase Auth, PostgREST, a Deno Google service and a private PostgreSQL 17 cluster. The current hosted client polls and uses a manual refresh. Self-hosts may enable Realtime and should verify authenticated subscriptions with two accounts.

## Before a deployment

1. Check service health, current client version, available space and the applied migration list. Record the current static release pointer and backend revisions.
2. Create a protected PostgreSQL custom-format backup using the same major version of pg_dump as the server. Preserve service configuration and versioned artifacts. Keep the token encryption key and authentication signing material in separate restricted storage with an encrypted recovery copy.
3. Verify the backup checksum and table-of-contents listing. Restore it with the same major version of pg_restore into a disposable database that application roles cannot connect to. Use the same database owner and roles as the target. Use synthetic test accounts and keep the restored data private.
4. Apply pending SQL in a single transaction with ON_ERROR_STOP. Check old and new clients, account isolation and deletion, pending sync, task data, Google mappings, and quota reconciliation. Migrations 008 and 009 preserve imported Classroom assignments as regular tasks. Migration 010 backfills storage counters without changing workspace rows.
5. For hosted Google feature pauses, set DAYMARK_GOOGLE_CALENDAR_ENABLED and DAYMARK_GOOGLE_TASKS_ENABLED to false in the Google service environment. Keep the separate sign-in provider enabled if authorized. Run nginx -t with the new HTTP-context rate-limit zones and route includes together.
6. Validate archive checksums, keep the prior release, then switch the static release link atomically after the database and backend checks. The client can fall back when the old server lacks the sync clock RPC. Keep the current tested production version until the public deployment is approved.

## Limits and monitoring

The candidate Nginx limits provide separate IP budgets for Auth, REST and Google. Tune them against observed traffic before inviting users. Keep callback query strings out of access and error logs. Preserve the private loopback route from the Google service to its database API. Create limits on trusted proxy addresses only after configuring real client IP handling appropriately.

The default storage budget is 20,000 workspace rows and 32 MiB of workspace payload per user. The private workspace_limits table allows the owner to adjust both. Tombstones are included because they still consume storage and keep offline clients consistent. The quota accounts for workspace payload and does not include notes' revision history, operation replay records, sessions or index overhead. Monitor those separately before broader onboarding. Study batches are capped server-side and review reads are indexed, paginated and incremental.

Run `bash packaging/linux/daymark-status.sh` from the existing server operator account. It prints service health, load averages, memory, disk, storage and index sizes, active DB connections, aggregate registrations and the most recent verified restore. Keep the results in operator storage.

Before opening registration, choose alert recipients and enable a reduced API metrics log after reviewing retention. Define `log_format daymark_api '$msec $daymark_api_group $status $request_time';` in the Nginx HTTP context. In each protected location, set `$daymark_api_group` to `auth`, `rest` or `google` and replace that location's `access_log off` with `access_log /var/log/nginx/daymark-api-metrics.log daymark_api;`. Exclude query strings, source addresses, cookies, OAuth tokens, record IDs and request bodies. Rotate the log and restrict access. The status script reads only that four-field format and prints aggregate counts of requests, 5xx, 429, and auth 401/403 for the previous hour.

Review a restore regularly and log each backup job's exit status to the operator. Alert on stale restore checks, repeated backup failure and worsening DB space, request errors, or account creation. Confirm thresholds against measured activity during the limited launch.

To pause new registrations while keeping existing sessions available, use the Auth before-user-created hook with the closed test-account policy. Reapply the hook configuration, restart only Auth, and use an existing tester plus a fresh tester to check sign-in and account-creation denial. Keep that path ready while allowing new accounts, and keep Calendar and Tasks on separate server switches.

## Recovery

Revert the static release pointer and restore the matching service files if a client or backend regression appears. Verify the old client against the current schema first. Never run a down migration or restore an old snapshot over production by default. If data recovery is required, restore privately, determine the required recovery point and reconcile writes made afterward before a controlled cutover. Keep the failed release and audit versions accessible to operators. Recheck login, app sync, Calendar and Tasks grant state, and a sample read and edit as separate test users before reopening hosted sign-up.
