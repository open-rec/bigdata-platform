# OpenRec Big Data Platform v0.2.7

- Start individual services or groups such as monitoring with their required dependencies. Select only local Dockerfiles for image builds.
- Default the independent Elasticsearch cluster to `elasticsearch`. Check the configured identity in the smoke test. OpenRec supplies `openrec-es` in both modes.
- Use the same configurable PostgreSQL image tag for the separate application, Airflow and Hive databases.
- Select the Spark build mirror with `SPARK_PIP_INDEX_URL`. The default is PyPI.

## Upgrade and rollback

Choose the component you need, for example `./platform.sh up elasticsearch`
or `./platform.sh up monitoring`. Use the matching `smoke` command. Airflow,
PostgreSQL and monitoring use upstream images directly.

When upgrading an independent deployment, set `ES_CLUSTER_NAME` to its previous
name before restarting nodes that must keep that identity. OpenRec's launchers
set this value for you. Preserve database and index volumes. For rollback, use
the previous Compose files with the same cluster name and compatible volumes.
