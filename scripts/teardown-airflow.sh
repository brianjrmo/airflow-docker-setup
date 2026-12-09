#!/usr/bin/env bash
# Stop Airflow stack. Pass -v to also remove postgres volume (wipes metadata DB).
set -euo pipefail

AIRFLOW_PROJ_DIR="${AIRFLOW_PROJ_DIR:-${HOME}/airflow}"
REMOVE_VOLUMES=false

while getopts "v" opt; do
  case "${opt}" in
    v) REMOVE_VOLUMES=true ;;
  esac
done

cd "${AIRFLOW_PROJ_DIR}"

if "${REMOVE_VOLUMES}"; then
  docker compose down -v
  echo "Containers and volumes removed."
else
  docker compose down
  echo "Containers removed; postgres volume kept. Re-up with: docker compose up -d"
fi