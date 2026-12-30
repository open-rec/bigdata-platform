# Ports and clients

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## Ports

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
| postgresql (application database) | — | — |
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

## Endpoints

Addresses differ depending on which side of the Compose network you are on. This trips people up
constantly, so both are spelled out:

| | from inside the network | from the docker host |
|---|---|---|
| Kafka | `kafka-1:9092,kafka-2:9092,kafka-3:9092` | `localhost:19092,localhost:29092,localhost:39092` |
| ZooKeeper | `zookeeper-1:2181,zookeeper-2:2181,zookeeper-3:2181` | `localhost:22181,localhost:32181,localhost:42181` |
| HDFS | `hdfs://namenode:8020` | `hdfs://localhost:8020` |
| Application PostgreSQL | `postgresql:5432` | No published port |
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

## Application configuration

The platform starts without business topics. Set `KAFKA_TOPICS` to a comma-separated list
for the idempotent `kafka-init` job. Set `KAFKA_TOPIC_PARTITIONS` and
`KAFKA_TOPIC_REPLICATION` to choose defaults for new topics. Broker auto-creation stays off.

```bash
KAFKA_TOPICS=orders,shipments ./platform.sh up kafka
./platform.sh smoke kafka
```

Generic smoke checks broker access. Applications own checks for topic names and replication.
Use standard Compose overrides to supply extra mounts, Airflow task variables or monitoring
configuration. The base file must come first.

```bash
COMPOSE_FILE="$PWD/docker-compose.yml:/absolute/path/to/application.yml" ./platform.sh config --quiet
```

For OpenRec v0.2.2 and later, use the [distribution wrapper](https://github.com/open-rec/openrec/tree/master/deploy/platform)
or its normal standalone and cluster startup scripts. They supply the recommendation dashboard,
service scrape jobs, Kafka topics, Airflow DAGs and scheduler settings.
