# Airflow

This profile runs a small Airflow 3 deployment for batch orchestration.

Compose runs the upstream `AIRFLOW_IMAGE` for migration, API/UI, scheduler and DAG
processing. The separate `airflow-db` service uses `postgres:${POSTGRES_VERSION}`
and its own data volume. Neither image requires a local Dockerfile.

- PostgreSQL metadata database;
- API server and Web UI;
- scheduler with `LocalExecutor`;
- standalone DAG processor.

It intentionally has no Celery broker or permanent worker pool. Add version-controlled DAG files to
`dags/`; the directory is mounted read-only into every Airflow component. A composing project can
set `AIRFLOW_DAGS_PATH` to an absolute host path before `platform.sh up` to supply its own DAGs
without making this generic platform depend on that project.

A Compose override can provide application settings to `airflow-scheduler`, which
runs the LocalExecutor tasks. Supply any shared DAG configuration mounts to both
`airflow-dag-processor` and `airflow-scheduler`.

```shell
./platform.sh pull airflow
./platform.sh up airflow
./platform.sh smoke airflow
./platform.sh shell airflow
```

The UI is at `http://localhost:8091` by default. Airflow's Simple Auth Manager generates the
password for the configured `admin` user on first start. Read it without printing unrelated logs:

```shell
docker compose --profile airflow exec airflow-api-server \
  python -c 'import json; print(json.load(open("/opt/airflow/logs/simple_auth_manager_passwords.json.generated"))["admin"])'
```

Change `AIRFLOW_ADMIN_USERS`, `AIRFLOW_JWT_SECRET`, database credentials, image version, and host
port in `.env`. The JWT secret must be identical in the scheduler and API server; the shared Compose
environment handles that for this deployment. Simple Auth Manager is appropriate for this local
cluster example; use an external auth manager and proper secrets before exposing Airflow beyond a
trusted network.
