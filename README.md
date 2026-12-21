# Airflow on Ubuntu (Docker Compose)

Reproduces a local **Apache Airflow 3.x** stack (CeleryExecutor) used with the **OANDA → Postgres** pipeline in [`~/workspace/workflow/oanda`](../workflow/oanda/README.md).

| Piece | Default |
|-------|---------|
| **Executor** | CeleryExecutor |
| **Metadata DB** | PostgreSQL 16 (in Compose) |
| **Broker** | Redis |
| **UI** | http://&lt;host&gt;:8080 |
| **Login** | `airflow` / `airflow` |
| **Restart** | `restart: always` (survives reboot if you use `compose up -d`, not `compose down`) |
| **Live project dir** | `~/airflow` (created by `setup-airflow.sh`) |
| **Example DAGs** | Off (`AIRFLOW__CORE__LOAD_EXAMPLES: 'false'`) |

## Prerequisites

- Ubuntu (tested on 26.04 LTS)
- User in group `docker` — log out and back in (or `newgrp docker`) before `docker compose`
- ~4 GB RAM for the full Celery stack
- Git clone of **`workflow`** (OANDA package) on the host, e.g. `~/workspace/workflow`

## Quick start (new machine)

```bash
cd airflow-docker-setup
chmod +x scripts/*.sh

# Optional: install Docker if missing
./scripts/install-docker.sh

# Log out and back in (or: newgrp docker), then:
./scripts/setup-airflow.sh

# Merge this repo's customized docker-compose.yaml into ~/airflow if setup downloaded the stock Apache file (see below).

# Check
./scripts/status-airflow.sh
```

`setup-airflow.sh` defaults to **`~/airflow`**. Override:

```bash
AIRFLOW_PROJ_DIR=/opt/airflow ./scripts/setup-airflow.sh
```

## What the setup script does

| Step | Action |
|------|--------|
| 1 | Create project dir (`dags`, `logs`, `plugins`, `config`) |
| 2 | Download official `docker-compose.yaml` from Apache (pin via `AIRFLOW_VERSION`) |
| 3 | Create `~/airflow/.env` with `AIRFLOW_UID`, `FERNET_KEY`, `AIRFLOW__API_AUTH__JWT_SECRET` |
| 4 | `docker compose up airflow-init` (migrations + admin user) |
| 5 | `docker compose up -d` |

After first install, copy **customizations** from this repo into the live tree:

- `docker-compose.yaml` — workflow volume, custom image build (`oanda/Dockerfile`), `PYTHONPATH`, optional SMTP / email templates (see below)
- `config/templates/email_*.jinja2` — alert subject/body (if using failure email)
- DAGs — e.g. `oanda_ohlcv_daily.py` → `~/airflow/dags/`
- `.env.example` entries → `~/airflow/.env`

Then:

```bash
cd ~/airflow && docker compose up -d --force-recreate
```

## OANDA workflow integration

Compose mounts the workflow repo into every Airflow container:

| Variable | Purpose |
|----------|---------|
| **`WORKFLOW_DIR`** (host path in `.env`) | Source tree containing `oanda/` (default in compose: `/home/bmo/workspace/workflow`) |
| **`PYTHONPATH`** / **`WORKFLOW_ROOT`** | `/opt/airflow/workflow` — imports like `from oanda import Pricing, OandaDatabase` (`oanda.lib.data`) |

**Secrets for tasks** live in **`workflow/oanda/.env`** on the host (`OANDA_API_TOKEN`, `DATABASE_URL`, etc.). That file is loaded by the OANDA package; it is **not** committed to git.

**Trade-bot models** (`.h5` / `.pkl`) live on the NAS tree; mount the host path into containers as **`/opt/airflow/oanda-data`** (`OANDA_ARTIFACTS_DIR` in `.env`, default `~/NAS/Private/Brian/oanda`). Compose sets **`OANDA_DATA_ROOT`** so `get_data_dir()` works inside Docker. Ensure **`/home/bmo/NAS` is mounted on the host** before starting workers.

**DAG:** `oanda_ohlcv_daily` — schedule `0 0 * * 2-6` UTC (Tue–Sat midnight), tasks call `oanda.airflow_tasks.fetch_and_upsert_ohlcv`. See the [oanda README](../workflow/oanda/README.md) for API time ranges (`to` is exclusive on candle open; midnight runs use `data_interval_end` without pulling the in-progress 00:00 bar).

**Postgres** for OHLCV is often on another host on the LAN (e.g. `192.168.3.33`); only **`DATABASE_URL`** in `workflow/oanda/.env` needs to point there. Task code runs on **Celery workers** in this Compose stack unless you add workers elsewhere.

### Custom image (trade bot / TensorFlow)

The **`trade_bot_m30`** DAG runs `oanda.lib.airflow_tasks.trading_cycle` (TensorFlow, scikit-learn, joblib, …). Mounting `WORKFLOW_DIR` supplies **code only**; Python deps must be in the container image.

**`workflow/oanda/Dockerfile`** installs `requirements_ubuntu_nogpu.txt` on top of **`apache/airflow:3.4.0-python3.12`** (not the default `3.4.0` image, which ships Python 3.13 and cannot install pinned TensorFlow/NumPy). Compose **`build.context`** is **`${WORKFLOW_DIR}/oanda`**.

```bash
cd ~/airflow
docker compose build          # first build can take several minutes
docker compose up -d
docker compose exec airflow-worker python -c "import tensorflow; from oanda.lib.airflow_tasks import trading_cycle"
```

Rebuild after changing requirements. Default image tag: **`apache/airflow-oanda:3.4.0`** (`AIRFLOW_IMAGE_NAME` in `.env` to override).

**GPU machine (Ubuntu 26.04, Python 3.12 in image — same Airflow base):**

1. Host: install **NVIDIA driver** + **[NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/install-guide.html)**; verify with `nvidia-smi`.
2. In **`~/airflow/.env`**: `OANDA_REQUIREMENTS_FILE=requirements_ubuntu_gpu.txt`
3. Copy **`docker-compose.gpu.yaml`** from this repo next to `docker-compose.yaml` (adds `gpus: all` on **`airflow-worker`** only).
4. Build and run with both files:

```bash
cd ~/airflow
docker compose -f docker-compose.yaml -f docker-compose.gpu.yaml build --no-cache
docker compose -f docker-compose.yaml -f docker-compose.gpu.yaml up -d
```

5. Smoke test: `docker compose exec airflow-worker python -c "import tensorflow as tf; print(tf.config.list_physical_devices('GPU'))"`

Scheduler/apiserver/dag-processor stay CPU-only; only workers need the GPU override. Training (`train_batch.py`) on the host can still use the same venv + `requirements_ubuntu_gpu.txt` outside Docker.

## Secrets (`~/airflow/.env`)

Generated by `setup-airflow.sh`; extend using `.env.example`:

| Variable | Required | Notes |
|----------|----------|--------|
| **AIRFLOW_UID** | Yes | `id -u` — avoids root-owned `logs/` / `dags/` |
| **FERNET_KEY** | Yes | Back up; encrypts Connections in metadata DB |
| **AIRFLOW__API_AUTH__JWT_SECRET** | Yes | Airflow 3 API / JWT |
| **WORKFLOW_DIR** | Recommended | Host path to `workflow` root |
| **AIRFLOW_SMTP_PASSWORD** | For email | Gmail **app password** (see failure email) |
| **AIRFLOW__API__BASE_URL** | For email links | URL you open in the browser, e.g. `http://192.168.3.50:8080/` |

Never commit `~/airflow/.env`.

## Failure email (optional)

Airflow 3 task failure mail uses **`apache-airflow-providers-smtp`** and connection **`smtp_default`**.

In **`~/airflow/docker-compose.yaml`** `x-airflow-common.environment` (also in this repo’s copy when synced):

- **`AIRFLOW_CONN_SMTP_DEFAULT`** — built from Gmail host `smtp.gmail.com:587`, user, and **`AIRFLOW_SMTP_PASSWORD`** from `.env`
- **`AIRFLOW__SMTP__*`** — host, port 587, STARTTLS, `SMTP_MAIL_FROM`
- **`AIRFLOW__API__BASE_URL`** — fixes `localhost` links in emails
- **`AIRFLOW__EMAIL__SUBJECT_TEMPLATE`** / **`HTML_CONTENT_TEMPLATE`** — paths under `/opt/airflow/config/templates/`

Set **`email` / `email_on_failure`** on the DAG (see `oanda_ohlcv_daily`). Recreate containers after changing compose or `.env`:

```bash
cd ~/airflow && docker compose up -d --force-recreate
```

DAG code sets recipient via `oanda.lib.Helper.NOTIFICATION_EMAIL`.

## Git (`~/airflow` repo)

Track compose, dags, config templates, `.env.example`, **`.gitignore`**. Do **not** track:

- **`.env`** (secrets)
- **`logs/`** — add `logs/` to `.gitignore`; if logs were committed earlier: `git rm -r --cached logs/` then commit

OANDA Python code lives in a separate repo: **`~/workspace/workflow/oanda`**.

## Files in this bundle

```
airflow-docker-setup/
├── README.md
├── .env.example              # Extra vars to merge into ~/airflow/.env
├── docker-compose.yaml       # Customized stack (workflow mount, examples off, optional SMTP block)
└── scripts/
    ├── install-docker.sh
    ├── setup-airflow.sh
    ├── status-airflow.sh
    ├── prune-airflow-logs.sh
    └── teardown-airflow.sh   # Stops containers (volumes kept unless -v)
```

## After reboot

Containers use `restart: always` and should come back with Docker.

If you ran `docker compose down`:

```bash
cd ~/airflow && docker compose up -d
```

## Log retention (cron)

Daily prune at **02:00** — files under `~/airflow/logs` older than **10 days**:

```bash
./scripts/prune-airflow-logs.sh
```

Log: `~/.local/log/airflow-log-prune.log` · List: `crontab -l`

## Remote access

- **LAN:** `sudo ufw allow 8080/tcp` only if needed
- **Safer:** SSH tunnel: `ssh -L 8080:localhost:8080 user@host` → http://localhost:8080

Set **`AIRFLOW__API__BASE_URL`** to the same host/IP you use in the browser if you rely on email links.

## Laptop as server

For SSH with lid closed, configure **systemd-logind** (`HandleLidSwitch=ignore`) separately; not part of this bundle.

## Upgrade Airflow image

Bump `AIRFLOW_VERSION` in `setup-airflow.sh` or image tag in compose, then:

```bash
cd ~/airflow
docker compose pull
docker compose up airflow-init    # when release notes require migrations
docker compose up -d
```

Read [Airflow release notes](https://airflow.apache.org/docs/apache-airflow/stable/release_notes.html) before major upgrades.

## Troubleshooting

| Problem | What to check |
|---------|----------------|
| `ModuleNotFoundError: oanda` | `WORKFLOW_DIR` mount, `PYTHONPATH`, recreate workers |
| Task 401 / DB errors | `workflow/oanda/.env` on worker via mount; `DATABASE_URL` reachable from container |
| “Last candle not complete” at 00:00 UTC | OANDA M30 bar at 00:00 is not complete until 00:30; DAG `TO_TIME` must be **exclusive** interval end (see oanda README) |
| Email: `smtp_default` not defined | `AIRFLOW_CONN_SMTP_DEFAULT` in compose + `.env` password + recreate |
| Email links show `localhost` | `AIRFLOW__API__BASE_URL` in `.env` |
| Huge `git status` under `logs/` | `logs/` in `.gitignore`, `git rm -r --cached logs/` |