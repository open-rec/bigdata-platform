# Images and roles

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

**Each component is its own image, built from its own Dockerfile with its configuration baked in.**
`docker-compose.yml` only orchestrates them, so any component can equally be deployed on its own —
`docker run openrec/hadoop:3.3.6 namenode` — or dropped into another compose file or a k8s manifest.
Each image takes a **role** as its argument (`namenode`, `datanode`, `broker`, `master`, `worker`,
`metastore`, ...); the header of every Dockerfile shows standalone usage.

| Component | Role in the platform | Image (built from) | Roles |
|---|---|---|---|
| ZooKeeper | coordination for Kafka and HBase | `openrec/zookeeper` (Apache tarball) | `server`, `cli` |
| Kafka | the ingest queue `rec-server` publishes to | `openrec/kafka` (Apache tarball) | `broker`, `init` |
| HDFS + YARN | storage and compute layer under Hive, HBase and Spark | `openrec/hadoop` (`apache/hadoop`) | `namenode`, `datanode`, `resourcemanager`, `nodemanager`, `historyserver`, `init` |
| Hive | the warehouse: SQL and a metastore over HDFS, the data source for offline training | `openrec/hive` (`apache/hive`) | `metastore`, `hiveserver2`, `schematool`, `publish-libs`, `beeline` |
| HBase | random-access KV store for large-scale point lookups | `openrec/hbase` (Apache tarball) | `master`, `regionserver`, `thrift`, `rest` |
| Spark | batch and structured-streaming compute, Kafka connector included | `openrec/spark` (`spark:4.0.4-scala2.13-java21-python3-ubuntu`) | `master`, `worker`, `history`, `jupyter`, `submit`, `sql` |
| Flink | stateful streaming compute with HDFS checkpoints | `openrec/flink` (`flink`) | `jobmanager`, `taskmanager` |
| Airflow | lightweight daily Hive/Spark workflow orchestration | `apache/airflow` via DaoCloud's Docker Hub mirror | `api-server`, `scheduler`, `dag-processor`, `init` |
| Redis | online entity, event and filter state | `openrec/redis` (`redis`) | — |
| Elasticsearch | versioned retrieval tables, text and vector indexes | `openrec/elasticsearch` (`docker.elastic.co`) | `server`, `certs` |
| Prometheus + Grafana | metrics storage, queries, dashboards, and alerting foundation | upstream images via DaoCloud's Docker Hub mirror | — |

Postgres, the Hive metastore database, is also deployed from an upstream image.

## Deploying a component on its own

Because the configuration is inside the images rather than in this compose file, a component runs
standalone with nothing from this repo but its own directory:

```shell
docker build -t openrec/hadoop:3.3.6 ./hadoop
docker network create bigdata

docker run -d --network bigdata --name namenode   -p 9870:9870 -p 8020:8020 openrec/hadoop:3.3.6 namenode
docker run -d --network bigdata --name datanode-1                          openrec/hadoop:3.3.6 datanode
docker run --rm --network bigdata                                          openrec/hadoop:3.3.6 init
```

The same pattern applies to the rest — the role is the container's argument:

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
| `openrec/elasticsearch` | `elasticsearch/conf/elasticsearch.yml` | `ELASTIC_PASSWORD`, `ES_JAVA_OPTS` |

The compose file bind-mounts `spark-defaults.conf`, `hive-site.xml`, and the Hadoop XML files needed
by Hive's HDFS/Tez clients. Those can be edited and picked up with a restart instead of a rebuild.

## Optional embedding inference

The `vllm` component has its own [Dockerfile and configuration](../vllm/README.md).
Use `platform.sh build/up/smoke vllm` with a configured local model mount and GPU.
It is not part of the default standalone/cluster dependency closure.
