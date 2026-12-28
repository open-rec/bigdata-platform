# Operations

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## Data and volumes

Everything stateful is in named volumes: `namenode-data`, `datanode-data-{1,2}`,
`kafka-data-{1,2,3}`, `zk-data*`, `hive-pgdata`, `hive-libs`, `spark-workspace`, `redis-data`,
`elastic-data`, `elastic-certs`, `prometheus-data` and `grafana-data`. `down` keeps them; `down -v`
destroys them.

Deleting `elastic-certs` is safe — the elasticsearch image regenerates the CA and node certificate on
the next start. Deleting `redis-data` means re-running `openrec/init` to reseed the serving layer.

> **Data loss risk.** Removing HDFS volumes erases the filesystem and its metadata. Only use this example on a disposable cluster after stopping the services that use HDFS. For routine shutdown, [keep the volumes](lifecycle.md).

```shell
./platform.sh down cluster
docker volume rm openrec-bigdata_namenode-data \
  openrec-bigdata_datanode-data-1 openrec-bigdata_datanode-data-2
```

## Caveats

- **Validation is split between this repository and the OpenRec distribution.** Component CI checks
  Compose definitions, configuration, image builds, and `platform.sh` smoke tests. The
  [the distribution](https://github.com/open-rec/openrec) repository owns complete standalone and scheduled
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
