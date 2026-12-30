# Images and roles

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

Each [component](lifecycle.md) selects a group of Compose services. Several services
can run different roles of the same image. A component can also mix locally built
images with upstream ones, as Elasticsearch does with its exporter.

- `./platform.sh build <component>` builds local Dockerfiles for the component and
  its dependencies. A selection with only upstream images has nothing to build.
- `./platform.sh pull <component>` fetches upstream images. Airflow, PostgreSQL,
  Prometheus, Grafana and exporters use these directly. Compose supplies their
  commands, environment and mounts.

| Component | Role in the platform | Image (built from) | Roles |
|---|---|---|---|
| ZooKeeper | coordination for Kafka and HBase | `openrec/zookeeper` (Apache tarball) | `server`, `cli` |
| Kafka | event streaming | `openrec/kafka` (Apache tarball) | `broker`, `init` |
| HDFS + YARN | storage and compute layer under Hive, HBase and Spark | `openrec/hadoop` (`apache/hadoop`) | `namenode`, `datanode`, `resourcemanager`, `nodemanager`, `historyserver`, `init` |
| Hive | the warehouse: SQL and a metastore over HDFS, the data source for offline training | `openrec/hive` (`apache/hive`) | `metastore`, `hiveserver2`, `schematool`, `publish-libs`, `beeline` |
| HBase | random-access KV store for large-scale point lookups | `openrec/hbase` (Apache tarball) | `master`, `regionserver`, `thrift`, `rest` |
| Spark | batch and structured-streaming compute, Kafka connector included | `openrec/spark` (`spark:4.0.4-scala2.13-java21-python3-ubuntu`) | `master`, `worker`, `history`, `jupyter`, `submit`, `sql` |
| Flink | stateful streaming compute with HDFS checkpoints | `openrec/flink` (`flink`) | `jobmanager`, `taskmanager` |
| Airflow | lightweight daily Hive/Spark workflow orchestration | `apache/airflow` | `api-server`, `scheduler`, `dag-processor`, `init` |
| PostgreSQL | three independent stores for applications, Hive and Airflow | `postgres:${POSTGRES_VERSION}` | one database service per store |
| Redis | online entity, event and filter state | `openrec/redis` (`redis`) | — |
| Elasticsearch | versioned retrieval tables, text and vector indexes | `openrec/elasticsearch` (`docker.elastic.co`) | `server`, `certs` |
| Prometheus + Grafana | metrics storage, queries, dashboards, and alerting foundation | upstream images | — |
| Exporters | metrics for Redis, Elasticsearch, Kafka and HBase | upstream images configured by `*_EXPORTER_IMAGE` | one per monitored component |

## Deploying a component on its own

For a complete component including its dependencies, use [the launcher](lifecycle.md).
For custom deployments you can also build and run individual images directly.
For example, these Hadoop roles use the configuration shipped in the image.

```shell
docker build -t openrec/hadoop:3.3.6 ./hadoop
docker network create bigdata

docker run -d --network bigdata --name namenode   -p 9870:9870 -p 8020:8020 openrec/hadoop:3.3.6 namenode
docker run -d --network bigdata --name datanode-1                          openrec/hadoop:3.3.6 datanode
docker run --rm --network bigdata                                          openrec/hadoop:3.3.6 init
```

Other role-based images also accept a role as the container argument.

```shell
docker run -d --name zookeeper-1 -p 2181:2181 \
  -e ZOO_MY_ID=1 -e ZOO_SERVERS="server.1=zookeeper-1:2888:3888;2181" \
  openrec/zookeeper:3.9.2 server

docker run -d --name kafka-1 -p 9092:9092 \
  -e KAFKA_BROKER_ID=1 -e KAFKA_ZOOKEEPER_CONNECT=zookeeper-1:2181 \
  -e KAFKA_LISTENERS=PLAINTEXT://0.0.0.0:9092 \
  -e KAFKA_ADVERTISED_LISTENERS=PLAINTEXT://localhost:9092 \
  openrec/kafka:3.7.1 broker

docker run -d --name elasticsearch -p 9200:9200 \
  -e ELASTIC_PASSWORD=openrec-es-password openrec/elasticsearch:8.5.0 server
```

Where the configuration for each image lives:

| Image | Config it bakes in | Runtime knobs |
|---|---|---|
| `openrec/zookeeper` | `zoo.cfg`, rendered by `entrypoint.sh` | `ZOO_MY_ID`, `ZOO_SERVERS`, `ZOO_*` |
| `openrec/kafka` | `server.properties`, rendered by `entrypoint.sh` | every `KAFKA_*` becomes a property |
| `openrec/hadoop` | `hadoop/conf/{core,hdfs,yarn,mapred}-site.xml` | role argument |
| `openrec/hive` | `hive/conf/hive-site.xml` | role argument, `HIVE_DB_*` |
| `openrec/hbase` | `hbase/conf/hbase-site.xml`, `hbase-env.sh` | `HBASE_ROLE` or role argument, `HBASE_HEAPSIZE` |
| `openrec/spark` | `spark/conf/spark-defaults.conf` | role argument, `SPARK_*` |
| `openrec/redis` | `redis/redis.conf` | extra `redis-server` flags |
| `openrec/elasticsearch` | `elasticsearch/conf/elasticsearch.yml` | `ES_CLUSTER_NAME`, `ELASTIC_PASSWORD`, `ES_JAVA_OPTS` |

Compose mounts `spark-defaults.conf`, `hive-site.xml`, the Hadoop XML files needed
by Hive's HDFS/Tez clients and [Elasticsearch settings](storage.md#elasticsearch).
See [Airflow](../airflow), [monitoring](monitoring.md) and [PostgreSQL](storage.md#postgresql)
for the files mounted into upstream images.

## Optional embedding inference

The `vllm` component has its own [Dockerfile and configuration](../vllm/README.md).
Use `platform.sh build/up/smoke vllm` with a configured local model mount and GPU.
It is not part of the default standalone/cluster dependency closure.

## Spark package index

Airflow and monitoring images use upstream names by default. Override individual entries such as `GRAFANA_IMAGE` to use a mirror. Set `IMAGE_PREFIX` and `PLATFORM_IMAGE_TAG` to use a coordinated set of prebuilt platform images. An empty tag keeps the per-component versions. Inspect the resolved set with `./platform.sh config standalone --images` or `./platform.sh config cluster --images`.

The Spark image uses PyPI by default, including direct Docker builds in CI.
To use a domestic mirror for a local build, run the command below. The same
build argument works with `docker build --build-arg SPARK_PIP_INDEX_URL=...`.

```bash
SPARK_PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple ./platform.sh build spark
```

Kafka, HBase and ZooKeeper use the Apache archive by default. Set
`APACHE_DIST_URL` to a mirror root with the same directory layout for local
builds. Interrupted transfers are retried. The Dockerfiles verify SHA-512 for
the bundled versions. When updating those versions, update their pinned
checksums as well.
