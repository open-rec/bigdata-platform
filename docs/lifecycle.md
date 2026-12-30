# Manage services

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## `platform.sh`

```
./platform.sh up [mode|component...] start a mode or component closure (default: standalone)
./platform.sh down [mode|component...] stop a mode (default: standalone)
./platform.sh down -v              destroy both modes and delete all volumes
./platform.sh ps                    container state
./platform.sh logs [service...]     follow logs
./platform.sh restart <service...>  restart named services
./platform.sh build [mode|component...] build images (default: standalone)
./platform.sh pull [mode|component...] pre-pull third-party images (default: all)
./platform.sh init [mode|component...] re-run bootstrap one-shots (default: standalone)
./platform.sh smoke [mode|component...] verify a mode (default: standalone)
./platform.sh shell <target>        zk | kafka | hdfs | hive | hbase | spark | flink | airflow | postgresql | redis | es | prometheus | grafana
./platform.sh config                dump the resolved compose config
```

The point of the wrapper is the dependency closure — Compose will not work out that a Hive warehouse
needs HDFS. `up`, `build`, `pull`, `init`, and `smoke` use the same closure:

| `up <component>` | actually starts |
|---|---|
| `zookeeper` | zookeeper |
| `kafka` | zookeeper, kafka |
| `hdfs` | hdfs |
| `yarn` | hdfs, yarn |
| `hive` | hdfs, yarn, hive |
| `hbase` | zookeeper, hdfs, hbase |
| `spark` | hdfs, spark |
| `flink` | hdfs, flink |
| `airflow` | metadata PostgreSQL, migration, API/UI, scheduler and DAG processor |
| `postgresql` | application database (aliases `postgres` and `pg`) |
| `redis` | Redis and its exporter |
| `elasticsearch` or `es` | Elasticsearch and its exporter |
| `monitoring` | Prometheus and Grafana |
| `vllm` | [optional embedding service](../vllm), requires a model and GPU |
| `standalone` | redis, elasticsearch, monitoring |
| `cluster` | all components except `vllm` |
| `storage` | compatibility alias for `standalone` |
| `all` | compatibility alias for `cluster` |

## Select a single service

`platform.sh up` takes component names. To start a single Compose service and
its declared dependencies, select the service explicitly. For example, the first
command starts only Elasticsearch, and the second starts only Prometheus.

```shell
docker compose --profile elasticsearch up -d elasticsearch
docker compose --profile monitoring up -d prometheus
docker compose --profile elasticsearch stop elasticsearch
docker compose --profile monitoring stop prometheus
```

Grafana depends on Prometheus, so selecting Grafana also starts Prometheus.
The wrapper's `smoke` command checks a whole component, including its exporter
where applicable. Use [the node health endpoint](storage.md#elasticsearch) for
a lone ES service. For distributed components such as Hive, use `platform.sh`
to include the required profiles.

`./platform.sh shell hive` drops into beeline, `shell hbase` into the HBase shell, `shell spark` into
`spark-sql`, `shell flink` into the JobManager, `shell redis` into `redis-cli`, and `shell zk` into
`zookeeper-shell`.

## Lifecycle examples

`platform.sh` is the single lifecycle entry point for modes and individual components. The same
target is accepted by `up`, `down`, `build`, `pull`, `init`, and `smoke` where applicable. Startup,
build, initialization, and verification include dependencies; component-level `down` stops only the
named component so shared HDFS or ZooKeeper services are not disrupted:

```shell
# Complete recommendation infrastructure modes.
./platform.sh up standalone
./platform.sh down standalone
./platform.sh up cluster
./platform.sh down cluster

# One component plus its dependency closure.
./platform.sh up kafka
./platform.sh smoke kafka
./platform.sh down kafka

# Several selected components in one operation.
./platform.sh up kafka airflow redis
./platform.sh down kafka airflow redis
```

Mode-level `down standalone` and `down cluster` stop every component in that mode. All `down`
commands preserve named volumes. Use the deliberately global `./platform.sh down -v` only when all
platform data should be deleted.
