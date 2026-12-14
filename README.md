# Airflow on Ubuntu (Docker Compose)

Reproduces a local **Apache Airflow 3.x** stack matching a fresh laptop install:

- **Executor:** CeleryExecutor  
- **Database:** PostgreSQL 16  
- **Broker:** Redis  
- **UI:** http://&lt;host&gt;:8080  
- **Default login:** `airflow` / `airflow`  
- **Restart policy:** `restart: always` (containers return after reboot if you use `docker compose up -d`, not `compose down`)

## Prerequisites

- Ubuntu (tested on 26.04 LTS)  
- User in group `docker` (installer script can add you; **log out and SSH in again** before running compose)  
- ~4 GB free RAM recommended for the full Celery stack  

## Quick start (new machine)

```bash
cd airflow-docker-setup
chmod +x scripts/*.sh

# Optional: install Docker if missing
./scripts/install-docker.sh

# Log out and back in (or run: newgrp docker), then:
./scripts/setup-airflow.sh

# Check
./scripts/status-airflow.sh
```

`setup-airflow.sh` defaults to `~/airflow`. Override:

```bash
AIRFLOW_PROJ_DIR=/opt/airflow ./scripts/setup-airflow.sh
```

## What the setup does (summary)

| Step | Action |
|------|--------|
| 1 | Create project dir (`dags`, `logs`, `plugins`, `config`) |
| 2 | Download official `docker-compose.yaml` from Apache Airflow docs (pin version via `AIRFLOW_VERSION`) |
| 3 | Create `.env` with `AIRFLOW_UID`, `FERNET_KEY`, `AIRFLOW__API_AUTH__JWT_SECRET` |
| 4 | `docker compose up airflow-init` (DB migrate + admin user) |
| 5 | `docker compose up -d` |

## Files in this repo

```
airflow-docker-setup/
├── README.md
├── .env.example          # Template (real .env is generated, never commit it)
├── docker-compose.yaml   # Optional copy; setup script downloads the same from Apache
└── scripts/
    ├── install-docker.sh
    ├── setup-airflow.sh
    ├── status-airflow.sh
    └── teardown-airflow.sh   # Stops and removes containers (keeps volumes unless -v)
```

## Secrets (`.env`)

Generated once by `setup-airflow.sh`:

- **AIRFLOW_UID** — your `id -u` (avoids root-owned `logs/` and `dags/`)  
- **FERNET_KEY** — encrypts Connections in the DB; **back this up**  
- **AIRFLOW__API_AUTH__JWT_SECRET** — Airflow 3 API auth  

Optional overrides in `.env` (see comments in `.env.example`):

- `_AIRFLOW_WWW_USER_USERNAME` / `_AIRFLOW_WWW_USER_PASSWORD`

## After reboot

Docker service is enabled; containers use `restart: always`. They should start automatically.

If you ran `docker compose down`, start again:

```bash
cd ~/airflow && docker compose up -d
```

## Example DAGs

Official Compose defaults load **100+ tutorial DAGs**. This bundle sets `AIRFLOW__CORE__LOAD_EXAMPLES: 'false'`. After changing it, restart workers/scheduler/dag-processor. Your own DAGs live only in `~/airflow/dags/`.

## Log retention (cron)

Daily prune at **02:00** — removes files under `~/airflow/logs` older than **10 days**:

```bash
# Script (adjust RETENTION_DAYS / AIRFLOW_PROJ_DIR in crontab if needed)
./scripts/prune-airflow-logs.sh
```

Cron log: `~/.local/log/airflow-log-prune.log`  
List cron: `crontab -l`

## Remote access

- LAN: open firewall only if needed: `sudo ufw allow 8080/tcp`  
- Safer: SSH tunnel from your PC: `ssh -L 8080:localhost:8080 user@laptop` → http://localhost:8080  

## Laptop server notes

For “SSH server + lid closed”, configure **systemd-logind** (`HandleLidSwitch=ignore`) separately; not part of this bundle.

## Upgrade Airflow image

Edit `AIRFLOW_VERSION` in `setup-airflow.sh` or set when re-downloading compose, then:

```bash
cd ~/airflow
docker compose pull
docker compose up airflow-init   # if migrations required for that release
docker compose up -d
```

Read the [Airflow release notes](https://airflow.apache.org/docs/apache-airflow/stable/release_notes.html) before jumping major versions.