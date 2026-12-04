#!/usr/bin/env bash
set -euo pipefail

port=${DAYMARK_POSTGRES_PORT:-5544}
log=${DAYMARK_API_METRICS_LOG:-/var/log/nginx/daymark-api-metrics.log}
backups=${DAYMARK_BACKUP_DIR:-/var/backups/daymark}
[[ "$port" =~ ^[0-9]{1,5}$ ]]

systemctl is-active nginx daymark-auth daymark-rest daymark-google
uptime
free -m
df -h /var/www/daymark /var/lib/postgresql
sudo -n -u postgres psql -X -At -v ON_ERROR_STOP=1 -p "$port" -d daymark <<'SQL'
select 'database_bytes=' || pg_database_size(current_database());
select 'active_connections=' || count(*) from pg_stat_activity
  where datname = current_database() and state = 'active';
select 'new_accounts_last_24h=' || count(*) from auth.users
  where created_at >= now() - interval '24 hours';
select relname || '_total_bytes=' || pg_total_relation_size(relid)
  from pg_stat_user_tables
  where (schemaname = 'public' and relname in ('workspace_records','focus_sessions','note_revisions'))
     or (schemaname = 'daymark_private' and relname in ('mutations','workspace_usage'))
  order by schemaname, relname;
SQL
if [[ -r "$log" ]]; then
  # The log contains an epoch timestamp, route group, status and duration only.
  awk -v since="$(date -d '1 hour ago' +%s)" '
    NF == 4 && $1 >= since && $2 ~ /^(auth|rest|google)$/ && $3 ~ /^[1-5][0-9][0-9]$/ {
      requests++; if ($3 >= 500) errors++; if ($3 == 429) limited++;
      if ($2 == "auth" && ($3 == 401 || $3 == 403)) auth_failed++;
    }
    END {
      printf "api_requests_last_hour=%d\napi_5xx_last_hour=%d\napi_429_last_hour=%d\nauth_401_403_last_hour=%d\n",
        requests, errors, limited, auth_failed
    }' "$log"
else
  printf 'api_metrics_log=unavailable\n'
fi
latest=$(sudo -n find "$backups" -maxdepth 2 -type f -name rehearsed -printf '%T@\n' |
  sort -nr | awk 'NR == 1 {printf "%.0f", $1}')
if [[ -n "$latest" ]]; then
  printf 'last_restore_test_utc=%s\n' "$(date -u -d "@$latest" +%FT%TZ)"
else
  printf 'last_restore_test_utc=unavailable\n'
fi
