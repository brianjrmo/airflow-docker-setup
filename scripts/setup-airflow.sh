#!/usr/bin/env bash
# Bootstrap ~/airflow (or AIRFLOW_PROJ_DIR) with official Airflow Docker Compose.
set -euo pipefail

AIRFLOW_VERSION="${AIRFLOW_VERSION:-3.4.0}"
AIRFLOW_PROJ_DIR="${AIRFLOW_PROJ_DIR:-${HOME}/airflow}"
COMPOSE_URL="https://airflow.apache.org/docs/apache-airflow/${AIRFLOW_VERSION}/docker-compose.yaml"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUNDLE_COMPOSE="${SCRIPT_DIR}/../docker-compose.yaml"

if ! docker info >/dev/null 2>&1; then
  echo "Cannot talk to Docker (permission denied or daemon not running)."
  echo "  - Start: sudo systemctl start docker"
  echo "  - If you were just added to group docker: log out and SSH in again, or: newgrp docker"
  exit 1
fi

mkdir -p "${AIRFLOW_PROJ_DIR}"/{dags,logs,plugins,config}
cd "${AIRFLOW_PROJ_DIR}"

if [[ ! -f docker-compose.yaml ]]; then
  if [[ -f "${BUNDLE_COMPOSE}" ]]; then
    cp "${BUNDLE_COMPOSE}" docker-compose.yaml
    echo "Copied bundled docker-compose.yaml"
  elif command -v curl >/dev/null 2>&1; then
    curl -LfO "${COMPOSE_URL}"
    echo "Downloaded docker-compose.yaml for Airflow ${AIRFLOW_VERSION}"
  else
    echo "Install curl or place docker-compose.yaml in ${AIRFLOW_PROJ_DIR}"
    exit 1
  fi
fi

generate_fernet() {
  python3 -c "from cryptography.fernet import Fernet; print(Fernet.generate_key().decode())"
}

generate_jwt_secret() {
  python3 -c "import secrets; print(secrets.token_hex(32))"
}

if ! python3 -c "from cryptography.fernet import Fernet" 2>/dev/null; then
  echo "Installing python3-cryptography for FERNET_KEY generation..."
  sudo apt-get update -qq
  sudo apt-get install -y python3-cryptography
fi

if [[ ! -f .env ]]; then
  FERNET_KEY="$(generate_fernet)"
  JWT_SECRET="$(generate_jwt_secret)"
  cat > .env <<EOF
AIRFLOW_UID=$(id -u)
FERNET_KEY=${FERNET_KEY}
AIRFLOW__API_AUTH__JWT_SECRET=${JWT_SECRET}
EOF
  chmod 600 .env
  echo "Created ${AIRFLOW_PROJ_DIR}/.env (keep FERNET_KEY backed up)"
else
  echo "Using existing .env"
  grep -q '^AIRFLOW_UID=' .env || echo "AIRFLOW_UID=$(id -u)" >> .env
  grep -q '^FERNET_KEY=' .env && [[ -n "$(grep '^FERNET_KEY=' .env | cut -d= -f2-)" ]] || {
    echo "FERNET_KEY missing or empty in .env — fix before continuing."
    exit 1
  }
fi

export AIRFLOW_UID="${AIRFLOW_UID:-$(id -u)}"

echo "Running airflow-init (first time / migrations)..."
docker compose up airflow-init

echo "Starting Airflow stack..."
docker compose up -d

echo ""
echo "Project: ${AIRFLOW_PROJ_DIR}"
echo "UI:      http://$(hostname -I 2>/dev/null | awk '{print $1}'):8080  (or http://127.0.0.1:8080)"
echo "Login:   airflow / airflow  (unless overridden in .env)"
echo "Status:  ${SCRIPT_DIR}/status-airflow.sh"