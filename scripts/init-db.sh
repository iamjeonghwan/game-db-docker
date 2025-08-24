#!/usr/bin/env bash
set -euo pipefail

DB_HOST="db"
DB_PORT="${DB_PORT:-1433}"
SA_PASSWORD="${SA_PASSWORD:?SA_PASSWORD is required}"
DB_NAME="${DB_NAME:-game_demo}"

echo "[init] Waiting for SQL Server to accept connections..."
for i in {1..60}; do
  /opt/mssql-tools/bin/sqlcmd -S ${DB_HOST},${DB_PORT} -U sa -P "${SA_PASSWORD}" -Q "SELECT 1" >/dev/null 2>&1 && break
  sleep 2
done

echo "[init] Creating database if not exists: ${DB_NAME}"
/opt/mssql-tools/bin/sqlcmd -S ${DB_HOST},${DB_PORT} -U sa -P "${SA_PASSWORD}" -Q "IF DB_ID(N'${DB_NAME}') IS NULL CREATE DATABASE [${DB_NAME}];"

echo "[init] Applying SQL scripts in /init (lexical order)"
shopt -s nullglob
for f in /init/*.sql; do
  echo "  - Running $(basename "$f")"
  /opt/mssql-tools/bin/sqlcmd -S ${DB_HOST},${DB_PORT} -U sa -P "${SA_PASSWORD}" -d "${DB_NAME}" -b -i "$f"
done

echo "[init] Done."
