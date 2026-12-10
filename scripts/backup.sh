#!/usr/bin/env bash
# FinPulze Postgres backup.
#
# Dumps the Compose database with pg_dump, uploads the file to the private
# S3 bucket, and deletes the local copy. Credentials come from the EC2
# instance role. This script unsets static AWS keys so a copied laptop
# profile cannot override that role.
#
# Required in /opt/finpulze/.env (or the environment):
#   S3_BUCKET, POSTGRES_USER, POSTGRES_DB
# Optional:
#   POSTGRES_CONTAINER (default: finpulze-postgres)
#   AWS_DEFAULT_REGION (default: us-east-1)
#   ENV_FILE           (default: /opt/finpulze/.env)
#
# Cron, every 12 hours. Install for the ubuntu user with `crontab -e`
# after creating a log file that user can write:
#   sudo touch /var/log/finpulze-backup.log
#   sudo chown ubuntu:ubuntu /var/log/finpulze-backup.log
#   0 */12 * * * /opt/finpulze/scripts/backup.sh >> /var/log/finpulze-backup.log 2>&1
#
# Restore test (run by hand after at least one object is in S3).
# Replace STAMP with the timestamp in the object key, for example
# 2026-12-10_1200. Expect the seeded row seed@finpulze.local.
#
#   set -a; source /opt/finpulze/.env; set +a
#   aws s3 cp "s3://${S3_BUCKET}/postgres/backup_STAMP.sql" /tmp/finpulze-restore.sql
#   docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d postgres -c "DROP DATABASE IF EXISTS finpulze_restore_test;"
#   docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d postgres -c "CREATE DATABASE finpulze_restore_test;"
#   docker exec -i finpulze-postgres psql -U "$POSTGRES_USER" -d finpulze_restore_test < /tmp/finpulze-restore.sql
#   docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d finpulze_restore_test -c "SELECT email, balance, currency FROM users;"
#   docker exec finpulze-postgres psql -U "$POSTGRES_USER" -d postgres -c "DROP DATABASE finpulze_restore_test;"
#   rm -f /tmp/finpulze-restore.sql

set -euo pipefail

ENV_FILE="${ENV_FILE:-/opt/finpulze/.env}"
if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
fi

# Instance role only. Ignore any static keys that leaked into the env file.
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE

: "${S3_BUCKET:?S3_BUCKET is required}"
: "${POSTGRES_USER:?POSTGRES_USER is required}"
: "${POSTGRES_DB:?POSTGRES_DB is required}"

POSTGRES_CONTAINER="${POSTGRES_CONTAINER:-finpulze-postgres}"
AWS_DEFAULT_REGION="${AWS_DEFAULT_REGION:-us-east-1}"
export AWS_DEFAULT_REGION

STAMP="$(date -u +%Y-%m-%d_%H%M)"
umask 077
WORKDIR="$(mktemp -d)"
DUMP="${WORKDIR}/backup_${STAMP}.sql"
trap 'rm -rf "$WORKDIR"' EXIT

docker exec "$POSTGRES_CONTAINER" \
  pg_dump -U "$POSTGRES_USER" --dbname "$POSTGRES_DB" --no-owner --no-acl \
  > "$DUMP"

aws s3 cp "$DUMP" "s3://${S3_BUCKET}/postgres/backup_${STAMP}.sql" --only-show-errors

# The EXIT trap deletes the local dump. It runs only after a successful
# upload because set -e stops the script when aws s3 cp fails, and the
# trap still removes the file on that failure so a dump is not left behind.
