#!/usr/bin/env bash
# Delete Airflow task/scheduler log files older than RETENTION_DAYS under AIRFLOW_PROJ_DIR/logs.
set -euo pipefail

AIRFLOW_PROJ_DIR="${AIRFLOW_PROJ_DIR:-${HOME}/airflow}"
LOG_DIR="${AIRFLOW_PROJ_DIR}/logs"
RETENTION_DAYS="${RETENTION_DAYS:-10}"
LOG_FILE="${LOG_FILE:-${HOME}/.local/log/airflow-log-prune.log}"

if [[ ! -d "${LOG_DIR}" ]]; then
  echo "$(date -Is) LOG_DIR missing: ${LOG_DIR}" >>"${LOG_FILE}" 2>&1 || true
  exit 0
fi

mkdir -p "$(dirname "${LOG_FILE}")"

{
  echo "$(date -Is) Pruning files in ${LOG_DIR} older than ${RETENTION_DAYS} days"
  # -mtime +N: last modified more than N*24h ago
  DELETED="$(find "${LOG_DIR}" -type f -mtime +"${RETENTION_DAYS}" -print -delete | wc -l)"
  echo "$(date -Is) Deleted ${DELETED} file(s)"
  # Remove empty directories left behind
  find "${LOG_DIR}" -type d -empty -delete 2>/dev/null || true
} >>"${LOG_FILE}" 2>&1