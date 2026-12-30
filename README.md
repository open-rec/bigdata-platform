# OpenRec Data Platform

[![CI](https://github.com/open-rec/bigdata-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/open-rec/bigdata-platform/actions/workflows/ci.yml)
![Docker Compose](https://img.shields.io/badge/runtime-Docker_Compose-2496ED?logo=docker&logoColor=white)
![Spark and Flink Java](https://img.shields.io/badge/Spark%20%2F%20Flink_Java-21-ED8B00?logo=openjdk&logoColor=white)

Run storage, compute and monitoring services with Docker Compose. Start a whole
environment or select a service and let `platform.sh` start its dependencies.
Use the [OpenRec distribution](https://github.com/open-rec/openrec#quick-start)
to add the recommendation services and sample data.

| Mode | Services |
|---|---|
| Standalone | Redis, Elasticsearch, Prometheus and Grafana |
| Cluster | Adds ZooKeeper, Kafka, HDFS, YARN, Hive, HBase, Spark, Flink, Airflow and [application PostgreSQL](docs/storage.md#postgresql) |

## Quick start

From this checkout with Docker Compose installed, run the [host checks](docs/getting-started.md#requirements) first.

```bash
./platform.sh up standalone
./platform.sh smoke standalone
./platform.sh down standalone
```

For a smaller deployment, `./platform.sh up monitoring` starts Prometheus and Grafana.
`./platform.sh up es` starts Elasticsearch with its exporter. See [individual
services](docs/lifecycle.md#select-a-single-service) to run only the search node.

The stop command keeps data. **`down -v` deletes volumes for both modes.**

| Guide | What you can do |
|---|---|
| [Choose a deployment](docs/getting-started.md) | Check host requirements, build images and verify readiness. |
| [Manage services](docs/lifecycle.md) | Start a mode, a single service or its dependencies. Inspect logs and stop safely. |
| [Images and roles](docs/images.md) | Choose service roles, deploy an image on its own or add vLLM. |
| [Ports and clients](docs/network.md) | Find host ports, container endpoints, Kafka listeners and application settings. |
| [Monitoring](docs/monitoring.md) | Configure Prometheus, Grafana, retention and application dashboards. |
| [Storage](docs/storage.md) | Configure HDFS, Hive, HBase, Redis and Elasticsearch. |
| [Spark and Flink](docs/compute.md) | Connect processing engines to Hive and check Java and checkpoint compatibility. |
| [Operations](docs/operations.md) | Find persistent volumes, diagnose startup failures and manage disk space. |

[Airflow](airflow) · [Optional embedding inference](vllm) · [Apache 2.0](LICENSE)

[OpenRec quick start](https://github.com/open-rec/openrec#quick-start) · [Release notes](RELEASE_NOTES.md) · [Changelog](CHANGELOG.md) · [Q&A](https://github.com/open-rec/openrec/discussions/categories/q-a)
