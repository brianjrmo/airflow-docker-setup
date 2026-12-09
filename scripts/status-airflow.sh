#!/usr/bin/env bash
set -euo pipefail

AIRFLOW_PROJ_DIR="${AIRFLOW_PROJ_DIR:-${HOME}/airflow}"

if [[ ! -d "${AIRFLOW_PROJ_DIR}" ]]; then
  echo "No project at ${AIRFLOW_PROJ_DIR}"
  exit 1
fi

cd "${AIRFLOW_PROJ_DIR}"

echo "=== docker compose ps ==="
docker compose ps

echo ""
echo "=== UI probe (apiserver on 8080) ==="
if command -v curl >/dev/null 2>&1; then
  curl -s -o /dev/null -w "HTTP %{http_code}\n" --connect-timeout 3 http://127.0.0.1:8080/ || echo "No response on :8080"
else
  echo "Install curl for HTTP check"
fi