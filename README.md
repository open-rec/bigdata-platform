# OpenRec Data Platform

[![CI](https://github.com/open-rec/bigdata-platform/actions/workflows/ci.yml/badge.svg)](https://github.com/open-rec/bigdata-platform/actions/workflows/ci.yml)
![Docker Compose](https://img.shields.io/badge/runtime-Docker_Compose-2496ED?logo=docker&logoColor=white)
![Spark and Flink Java](https://img.shields.io/badge/Spark%20%2F%20Flink_Java-21-ED8B00?logo=openjdk&logoColor=white)
![ZooKeeper, Kafka and HBase JRE](https://img.shields.io/badge/ZooKeeper%20%2F%20Kafka%20%2F%20HBase_JRE-11-ED8B00?logo=openjdk&logoColor=white)
![Spark](https://img.shields.io/badge/Spark-4.0.4-E25A1C?logo=apachespark&logoColor=white)
![Flink](https://img.shields.io/badge/Flink-2.2.1-E6526F?logo=apacheflink&logoColor=white)

Start and monitor the storage, processing and scheduling services that support OpenRec.
Use `platform.sh` to bring up infrastructure and its dependencies with Docker Compose.
To run the full application with sample data, follow the distribution's
[standalone](https://github.com/open-rec/openrec/tree/master/standalone) or
[cluster](https://github.com/open-rec/openrec/tree/master/cluster) guide.

[OpenRec quick start](https://github.com/open-rec/openrec#quick-start) · [Infrastructure quick start](#quick-start) · [Ports](#ports) · [Observability](#observability) · [v0.2.1 release notes](RELEASE_NOTES.md) · [Changelog](CHANGELOG.md) · [Ask a question](https://github.com/open-rec/openrec/discussions/categories/q-a)

| Mode | Components | Intended use |
|---|---|---|
| `standalone` | Redis + Elasticsearch + Prometheus + Grafana | small data, one machine, direct ingestion from `rec-server` |
| `cluster` | ZooKeeper, Kafka, HDFS, YARN, Hive, HBase, Spark, Flink, Airflow, Redis, Elasticsearch, Prometheus, Grafana | distributed ingestion, storage, scheduling, online/offline processing, and observability |

Standalone is the complete small-data mode described by
[standalone](https://github.com/open-rec/openrec/tree/master/standalone), not a
partially started Cluster. Both modes share the serving-store contracts, images, and tooling.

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
| Redis | serving-layer KV store: recall tables, user/item rows, events | `openrec/redis` (`redis`) | — |
| Elasticsearch | serving-layer vector index for embedding recall | `openrec/elasticsearch` (`docker.elastic.co`) | `server`, `certs` |
| Prometheus + Grafana | metrics storage, queries, dashboards, and alerting foundation | upstream images via DaoCloud's Docker Hub mirror | — |

Postgres, the Hive metastore database, is the one component used as a stock upstream image.

## requirements

> This repository provides development and integration infrastructure. Its default Compose
> topology is not an authenticated, highly available production deployment; see [caveats](#caveats)
> before exposing any service outside an isolated environment.

- Docker with the Compose plugin (`docker compose`). The v1 `docker-compose` binary also works —
  `platform.sh` detects whichever is present.
- Roughly 22 GB of RAM and 8 cores for the full stack; a single profile needs far less. Sizing knobs
  are at the bottom of `.env`.
- `vm.max_map_count >= 262144` on the docker host, or Elasticsearch will refuse to start:
  `sudo sysctl -w vm.max_map_count=262144`.
- Outbound network on first run: every image is built locally, pulling the upstream bases plus the
  ZooKeeper, Kafka and HBase release tarballs from the configured mainland mirror, Hive's Postgres JDBC driver
  Spark's Kafka connector jars, and Flink's shaded Hadoop client jars from Maven Central.

## quick start

Choose one mode explicitly. Without an argument, `up`, `build`, and `smoke` default to Standalone.

```shell
./platform.sh build standalone
./platform.sh up standalone
./platform.sh smoke standalone

./platform.sh build cluster
./platform.sh up cluster
./platform.sh smoke cluster
```

Bring-up is asynchronous. On a cold start the namenode formats itself, Hive creates its metastore
schema and Kafka creates its topics; two or three minutes is normal. `smoke` is how you find out
whether it worked — `up` returning does not mean the platform is ready.

Stop only the selected mode with `./platform.sh down standalone` or `./platform.sh down cluster`.
`./platform.sh down -v` is deliberately global: it destroys both modes and all persisted data.

## platform.sh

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
./platform.sh shell <target>        zk | kafka | hdfs | hive | hbase | spark | airflow | redis | es | prometheus | grafana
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
| `airflow` | airflow |
| `redis` | redis |
| `elasticsearch` | elasticsearch |
| `monitoring` | monitoring |
| `standalone` | redis, elasticsearch, monitoring |
| `cluster` | all components |
| `storage` | compatibility alias for `standalone` |
| `all` | compatibility alias for `cluster` |

Raw Compose works too, but you must name every profile yourself:

```shell
docker compose --profile zookeeper --profile hdfs --profile hbase up -d
```

`./platform.sh shell hive` drops into beeline, `shell hbase` into the HBase shell, `shell spark` into
`spark-sql`, `shell flink` into the JobManager, `shell redis` into `redis-cli`, and `shell zk` into
`zookeeper-shell`.

## observability

Prometheus and Grafana are grouped under the `monitoring` component and start with both deployment
modes. They can also be managed independently:

```shell
./platform.sh up monitoring
./platform.sh smoke monitoring
./platform.sh down monitoring
```

Prometheus is available at <http://localhost:9091>. Grafana is available at
<http://localhost:3000>; the default credentials come from `GRAFANA_ADMIN_USER` and
`GRAFANA_ADMIN_PASSWORD` in `.env`. Grafana's default Prometheus data source is provisioned
automatically, so dashboards and exporters can be added without manual data-source setup.
The provisioned `OpenRec rec-server API` dashboard is also embedded by rec-console. Anonymous
Grafana access is limited to the Viewer role so the console can render it; administrative changes
still require the configured Grafana credentials.

This initial observability layer scrapes Prometheus itself. Platform components should be added to
`monitoring/prometheus/prometheus.yml` as their native Prometheus endpoints or exporters are enabled.
Prometheus retains metrics for 15 days by default; change `PROMETHEUS_RETENTION` in `.env` when a
different local retention window is required.

### lifecycle examples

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

## deploying a component on its own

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

## ports

Several host ports are shifted to avoid common local conflicts. Container-network ports remain the
upstream defaults. Configure host-side clients with the host ports below; nothing here collides with
the two open-rec services themselves: 13579 (`rec-server`) and 8123 (`rank-engine`).

| Service | Host port | Web UI |
|---|---|---|
| zookeeper-1 / -2 / -3 | 22181 / 32181 / 42181 | — |
| kafka-1 / -2 / -3 | 19092 / 29092 / 39092 | — |
| namenode | 8020 (RPC) | http://localhost:9870 |
| datanode-1 / -2 | — | http://localhost:9864 , :9865 |
| resourcemanager | — | http://localhost:8088 |
| nodemanager-1 / -2 | — | http://localhost:8042 , :8043 |
| hive-metastore-db (postgres) | 15432 | — |
| hive-metastore | 9083 | — |
| hiveserver2 | 10000 (JDBC) | http://localhost:10002 |
| hbase-master | 16001 | http://localhost:16010 |
| hbase-regionserver-1 / -2 | 16020 / 16021 | http://localhost:16030 , :16031 |
| hbase-thrift | 9090 | http://localhost:9095 |
| spark-master | 7077 | http://localhost:8083 |
| spark-worker-1 / -2 | — | http://localhost:8084 , :8086 |
| spark-history | — | http://localhost:18080 |
| jupyterlab | — | http://localhost:8889 (no token), driver UI :4040 |
| airflow-api-server | — | http://localhost:8091 |
| redis | 6380 | — |
| elasticsearch | 9200 (https) | https://localhost:9200 (basic auth) |

All of these are set in `.env`; change them there, not in `docker-compose.yml`.

## endpoints

Addresses differ depending on which side of the Compose network you are on. This trips people up
constantly, so both are spelled out:

| | from inside the network | from the docker host |
|---|---|---|
| Kafka | `kafka-1:9092,kafka-2:9092,kafka-3:9092` | `localhost:19092,localhost:29092,localhost:39092` |
| ZooKeeper | `zookeeper-1:2181,zookeeper-2:2181,zookeeper-3:2181` | `localhost:22181,localhost:32181,localhost:42181` |
| HDFS | `hdfs://namenode:8020` | `hdfs://localhost:8020` |
| Hive metastore | `thrift://hive-metastore:9083` | `thrift://localhost:9083` |
| HiveServer2 | `jdbc:hive2://hiveserver2:10000` | `jdbc:hive2://localhost:10000` |
| HBase | ZK quorum above, znode `/hbase` | Thrift on `localhost:9090` |
| Spark master | `spark://spark-master:7077` | `spark://localhost:7077` |
| Flink REST/UI | `http://flink-jobmanager:8081` | `http://localhost:8087` |
| Airflow API/UI | `http://airflow-api-server:8080` | `http://localhost:8091` |
| Redis | `redis:6379` | `localhost:6380` |
| Elasticsearch | `https://elasticsearch:9200` | `https://localhost:9200` |

**Kafka no longer needs an `/etc/hosts` workaround.** Each broker advertises two listeners — the
container name on the internal one and `localhost:<host port>` on the external one — so a producer on
the host connects, gets handed `localhost:19092` in the cluster metadata, and resolves it correctly.
Earlier versions of this repo advertised only container hostnames, which is why the old README told
you to map `kafka-1`, `kafka-2` and `kafka-3` in `/etc/hosts`. That step is obsolete.

Note that the three ZooKeeper nodes now all listen on **2181** inside the network (only the published
host ports differ). HBase composes its connect string from `hbase.zookeeper.quorum` plus a single
`clientPort`, so per-node client ports could not be expressed there.

## connecting the open-rec services

`rec-server` in `cluster` mode publishes pushed items, users and events to Kafka
(`server.pushService=pushKafkaService`). Point it at the brokers in
`rec-server/server/src/main/resources/application-cluster.properties`:

```properties
spring.kafka.bootstrap-servers=localhost:19092,localhost:29092,localhost:39092
```

The topics it writes — `item`, `user`, `event` — are created by the `kafka-init` one-shot with 12
partitions and replication factor 3 (`KAFKA_TOPICS` in `.env`). Auto-creation is deliberately off, so
a typo in a topic name fails loudly instead of silently creating a single-replica topic.

Watch the ingest path:

```shell
docker exec -it kafka-1 kafka-console-consumer \
  --bootstrap-server kafka-1:9092 --topic event --from-beginning
```

Current producers send a version 1 mutation envelope, serialized through rec-server's Jackson 3
JSON utility. Entity fields are nested under `data` and retain camelCase names
(`userId`, `itemId`, `pubTime`, `isLogin`, `extFields`), for example:

```json
{"schemaVersion":1,"entityType":"item","operation":"UPDATE","occurredAt":1792022400000,"data":{"id":"item_1","scene":"scene_0","status":1}}
```

`occurredAt` is the mutation timestamp in milliseconds; entity business-time fields retain their
own contract. Kafka ordering keys are item ID for items, user ID for users, and source user ID
for events. Consumers must process `operation`, including user/item tombstones, rather than
interpreting the envelope as a bare entity. data-processor also accepts legacy bare-entity JSON
as INSERT for compatibility. Public event DELETE is rejected in cluster mode; downstream event
tombstone handling is a separate consumer capability.

If you run a consumer or a Spark job **inside** this network, use the internal broker addresses; join
the network with `--network openrec-bigdata`.

For the serving layer, point host-side clients at Redis's shifted host port and make the
Elasticsearch password agree:

```properties
redis.hostName=127.0.0.1
redis.port=6380
es.host=127.0.0.1
es.port=9200
es.user=elastic
es.password=openrec-es-password   # must equal ELASTIC_PASSWORD in .env
```

The Standalone order is `up standalone` -> run `openrec/init` -> start `rec-server`. Configure and
start `rank-engine` only when the graph's rank node is enabled; its Redis endpoint is
`localhost:6380`.

Seed the serving layer with the standalone loader:

```shell
cd ../openrec
java -cp init/target/rec-example-init-0.2.1-jar-with-dependencies.jar \
  com.openrec.example.InitServingData standalone 127.0.0.1 6380 127.0.0.1 9200 elastic 'openrec-es-password'
```

## component notes

### HDFS

Two datanodes, replication 2. Configuration is four ordinary Hadoop XML files under `hadoop/conf/`,
baked into `openrec/hadoop` — the upstream image's `CORE-SITE.XML_<property>` environment-variable
translation is not used, so what you read in those files is exactly what the daemons load.

Two things worth knowing:

- **`dfs.replication` lives in `hadoop/conf/hdfs-site.xml`, not `.env`.** It has to agree with the
  number of datanode containers, which is a compose-level decision — the two are edited together, so
  keeping the value next to the other HDFS settings beats a knob that can silently disagree.
- **`dfs.permissions.enabled=false`.** File ownership across the Hive, HBase and Spark containers is
  more trouble than it is worth for a lab. Turn it back on in `hadoop/conf/hdfs-site.xml` before
  pointing real users at this.

The namenode formats itself on first start by checking for `current/VERSION` in its name dir, so the
volume mounts straight onto that directory and a re-created container never reformats live data.

The `hdfs-init` one-shot waits until HDFS actually accepts writes and then creates
`/user/hive/warehouse`, `/spark-logs`, `/hbase`, `/tmp` and `/user/spark`. Everything downstream
depends on *that* completing rather than on the namenode being up, because "namenode listening" and
"HDFS usable" are not the same thing.

### Hive

HiveServer2 keeps its PID marker in `/tmp/openrec-hiveserver2` by default,
not in the mounted configuration directory. The entrypoint clears a marker
that points to the launcher itself (typically PID 1 after a container restart),
preventing a stale marker from causing a restart loop. `HIVESERVER2_PID_DIR`
can override this location.

Metadata in Postgres, warehouse on HDFS at `/user/hive/warehouse`. `hive/conf/hive-site.xml` is baked
into `openrec/hive` (and bind-mounted over in compose, so edits need only a restart). The roles are
plain Hive commands — `hive --service metastore`, `hive --service hiveserver2`, `schematool` — rather
than the upstream image's `SERVICE_NAME` / `IS_RESUME` / `HIVE_CUSTOM_CONF_DIR` indirection, so the
container behaves the same however it is launched. `hive-schema-init` runs
`schematool -initOrUpgradeSchema`, which is idempotent and therefore safe on every boot.

The JDBC credentials appear in two places — `HIVE_DB_*` in `.env`, which creates the Postgres user,
and `hive/conf/hive-site.xml`, which connects with it. XML cannot read `.env`; if you change one,
change the other.

**Hive 4 removed the MapReduce engine**, so anything that needs a real job runs on Tez over YARN —
which is why `up hive` starts the `yarn` profile too. DDL, metadata operations and simple fetches do
not need it. For heavy SQL over the warehouse, Spark SQL is the better tool here.

### HBase

Fully distributed: regions on HDFS under `/hbase`, coordination on the ZooKeeper ensemble, master plus
two regionservers plus a Thrift gateway. Apache publishes no official HBase image, so
`hbase/Dockerfile` unpacks the release tarball onto a JRE base; the role (`master`, `regionserver`,
`thrift`, `rest`) is the container's argument, handled by `hbase/entrypoint.sh`.

The Thrift gateway on 9090 is the practical entry point for Python — `happybase` is installed in the
Spark image for exactly this.

```shell
./platform.sh shell hbase
hbase> create 'demo', 'cf'
hbase> put 'demo', 'row1', 'cf:a', 'v1'
hbase> scan 'demo'
```

### Spark

A standalone master with two workers, a history server reading `/spark-logs` on HDFS, and JupyterLab.
The image bakes in `spark-sql-kafka-0-10` and its transitive jars, so structured streaming against the
platform's brokers needs no `--packages` at submit time.

`spark/conf/spark-defaults.conf` is bind-mounted, not baked in — edit it and restart the Spark
services, no rebuild:

```shell
./platform.sh restart spark-master spark-worker-1 spark-worker-2 spark-history jupyterlab
```

**Hive integration is enabled by default.** Spark 4.0.4 uses its bundled Thrift client with
`hive.metastore.uris` pointing at the Hive 4 service. This configuration supports the metadata
operations used by OpenRec without falling back to a local Derby
metastore. Start the Hive profile before submitting warehouse jobs; the example cluster does this
automatically.

Submit a job:

```shell
docker exec -it spark-master /opt/spark/bin/spark-submit \
  --master spark://spark-master:7077 /opt/workspace/your_job.py
```

`/opt/workspace` is a shared volume visible to both workers and JupyterLab.

### Flink

Flink 2.2.1 runs one JobManager and two TaskManagers with two slots each. It is parallel to Spark:
both are part of Cluster mode, but deploy a given streaming job to only one engine. Checkpoints and
savepoints use HDFS paths under `/openrec/checkpoints/flink` and `/openrec/savepoints/flink`.

```shell
./platform.sh up flink
docker cp ../data-processor/flink/target/rec-flink-0.2.1.jar \
  flink-jobmanager:/opt/flink/jobs/openrec-features.jar
docker exec flink-jobmanager flink run -d \
  -c com.openrec.dp.flink.DpJob /opt/flink/jobs/openrec-features.jar
```

Open `http://localhost:8087` to inspect jobs, checkpoints and TaskManagers. The image includes the
shaded Hadoop 3.4.1 client jars required by the HDFS sinks. Image construction merges
`flink/conf/flink-conf.yaml` into the upstream `config.yaml`, preserving its JVM module arguments;
rebuild with `./platform.sh build flink` after changing it.

### Redis

Single node on 6379, **no password**, AOF plus RDB persistence, config in `redis/redis.conf`
(bind-mounted, so edits need only `./platform.sh restart redis`). `maxmemory` and
`maxmemory-policy` come from `.env` as command-line overrides.

No password is a compatibility requirement, not laziness: `rec-server`'s `RedisConfig`,
`openrec/init`'s `RedisUtil` and `rank-engine`'s client all connect without credentials, so a
`requirepass` here would break all three. Same story for clustering — see the caveats.

This is the store `openrec/init` seeds and every recommendation request reads. Online entities use
`item:{itemId}` and `user:{userId}` strings; behavior uses
`event:{userId}:{scene}:{type}` sorted sets; development recall tables use
`i2i:{itemId}:{scene}`, `hot:{scene}`, and `new:{scene}` sorted sets:

```shell
./platform.sh shell redis
redis> keys item:*
redis> zrange i2i:{item_1}:scene_0 0 -1 withscores
```

### Elasticsearch

Single node on 9200 holding the per-scene vector index `EmbeddingNode` kNN-searches
(`{scene}-item-vector-index`). The online recall aliases and storage contract are documented by
`rec-server`'s `RecallStore` section.

**TLS and auth are on**, because the clients demand it: `EsConfig` (rec-server) and `EsUtil`
(openrec/init) both hardcode the `https` scheme and always send basic auth. They also call
`withUnsafeTrustMaterial()`, so a self-signed certificate is fine and the CA never has to leave the
container.

The image generates that CA and node certificate itself, in its entrypoint, on first start — no
separate init container, which is what keeps a bare `docker run openrec/elasticsearch server`
self-sufficient. It skips generation when the certs are already in the `elastic-certs` volume. All
the settings are in `elasticsearch/conf/elasticsearch.yml`; do not also pass them as environment
variables, because the image turns env vars into `-E` overrides and a setting given twice stops the
node from starting.

The password is `ELASTIC_PASSWORD` in `.env` (default `openrec-es-password`). Unlike a host install
of Elasticsearch 8, nothing is auto-generated and printed once — you set it, so there is nothing to
recover.

```shell
curl -k -u elastic:openrec-es-password https://localhost:9200/_cluster/health?pretty
curl -k -u elastic:openrec-es-password https://localhost:9200/_cat/indices?v
```

## data and volumes

Everything stateful is in named volumes: `namenode-data`, `datanode-data-{1,2}`,
`kafka-data-{1,2,3}`, `zk-data*`, `hive-pgdata`, `hive-libs`, `spark-workspace`, `redis-data`,
`elastic-data`, `elastic-certs`, `prometheus-data` and `grafana-data`. `down` keeps them; `down -v`
destroys them.

Deleting `elastic-certs` is safe — the elasticsearch image regenerates the CA and node certificate on
the next start. Deleting `redis-data` means re-running `openrec/init` to reseed the serving layer.

To reset a single component, remove its volumes explicitly, e.g. for HDFS:

```shell
./platform.sh down
docker volume rm openrec-bigdata_namenode-data \
  openrec-bigdata_datanode-data-1 openrec-bigdata_datanode-data-2
```

## caveats

- **Validation is split between this repository and the OpenRec distribution.** Component CI checks
  Compose definitions, configuration, image builds, and `platform.sh` smoke tests. The
  [`example`](https://github.com/open-rec/openrec) repository owns complete standalone and scheduled
  cluster E2E coverage across the application and data planes. A successful static check does not
  guarantee that an upstream image tag or download mirror is still reachable, so run
  `./platform.sh pull`, `./platform.sh build <mode>`, and `./platform.sh smoke <mode>` for the exact
  release manifest being deployed.
- **Not a production topology.** Single namenode, single HBase master, single resourcemanager, no HA.
  Elasticsearch is the only component with TLS and authentication (because its clients insist);
  Kafka, HDFS, Hive, HBase and Redis all speak plaintext with no auth, HDFS permission checks are off
  and JupyterLab has an empty token. It is a development and simulation platform.
- **First build is slow.** Nine images, three of them unpacking Apache release tarballs and three
  downloading jars — expect a few GB of downloads and several minutes. `./platform.sh build <component>`
  builds just the one you need.
- **`hive.execution.engine=tez` depends on the Tez setup inside the Hive image.** If Tez jobs fail to
  launch, metadata and DDL still work; use Spark SQL for compute, or check
  `./platform.sh logs hiveserver2` for the `tez.lib.uris` it resolved.
- **Redis is a single node, and cannot simply be made a cluster.** The key layout wraps ids in `{}`
  hash tags so related records can share a Redis Cluster slot, but `rec-server`'s
  `RedisConfig` builds a plain `JedisConnectionFactory` and `rank-engine` uses `redis.Redis` —
  neither follows `MOVED` redirects. Redis Cluster needs a client change in those two repos first.
- **Elasticsearch is a single node** (`discovery.type=single-node`) with a self-signed certificate.
  Scaling to a real cluster means issuing certs for each node from the same CA and dropping the
  single-node discovery setting; `elasticsearch/entrypoint.sh` and `elasticsearch/conf/elasticsearch.yml`
  are the places to extend.
- **No Kibana.** Query Elasticsearch with `curl -k -u elastic:<password>` or from the client code.
- **Feature processing lives in `data-processor`.** Its Spark 4.0.4 and Flink 2.2.1 jobs consume Kafka,
  update Redis, and persist raw data plus feature snapshots to HDFS for offline training.

### YARN scratch disk thresholds

NodeManagers retain disk health checks. The default utilization limit is 99%,
with at least 10240 MB free per local/log disk. On large shared Docker storage,
configure `YARN_DISK_MAX_UTILIZATION_PERCENTAGE` and `YARN_DISK_MIN_FREE_MB` when
starting the platform. For example, a local validation host can use 99.99% with
10240 MB free. Inspect the NodeManager health report before changing these values;
this does not make a full disk usable or disable the free-space guard.

Elasticsearch can likewise use explicit free-space watermarks by setting all of
`OPENREC_ES_DISK_LOW`, `OPENREC_ES_DISK_HIGH`, and `OPENREC_ES_DISK_FLOOD`
(e.g. `20gb`, `15gb`, `10gb`). Unset values preserve Elasticsearch defaults.
These settings retain allocation and flood-stage protection; they do not disable
it. Existing flood-stage blocks clear after the disk monitor observes recovery.

## Java 21 engine compatibility

Spark 4.0.4 (Scala 2.13) and Flink 2.2.1 images run on Java 21. Upgrade the matching
data-processor jars and rec-algorithm runner together. All OpenRec Java application/library
artifacts also require Java 21; this does not imply a platform-wide daemon JVM replacement.
ZooKeeper 3.9.2 and Kafka 3.7.1 use `JRE_BASE_IMAGE=eclipse-temurin:11-jre-jammy`, while
Compose passes that same image to HBase 2.5.10 through the `HBASE_JDK_IMAGE` build argument. The JRE 11 badge describes
these services. HDFS 3.3.6 and Hive 4.0.1 retain the JVMs in their upstream base images;
real Kafka, HDFS, Hive metastore and HBase integration checks passed from the new engines.
Flink Java 21 support remains experimental upstream.

The Flink image supplies shaded Hadoop 3.4.1 clients and preserves upstream JVM module
arguments when merging `flink/conf/flink-conf.yaml` into Flink 2's `config.yaml`.
Do not inject the old Hadoop 2 uber jar or Flink 1.14 RocksDB/JNI jars.

Building new images does not migrate running streaming state. Before recreating an existing
engine cluster, stop submissions, drain jobs, preserve old images and back up checkpoints.
Do not let two engines write the same checkpoint.

## License

OpenRec infrastructure source is licensed under [Apache-2.0](LICENSE). Upstream images and bundled third-party software retain their own licenses.

## Optional embedding inference

The `vllm` component has its own [Dockerfile and configuration](vllm/README.md).
Use `platform.sh build/up/smoke vllm` with a configured local model mount and GPU.
It is not part of the default standalone/cluster dependency closure.

For local source regression, `OPENREC_REUSE_IMAGES=true ./platform.sh up cluster`
(or `standalone`) uses `--no-build --pull never`. All required images must already exist.
The OpenRec distribution's `--reuse-images` launcher sets this automatically.
