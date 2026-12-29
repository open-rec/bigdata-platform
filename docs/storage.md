# Storage

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## PostgreSQL

The `postgresql` profile runs an application database with its own `app-pgdata` volume.
It joins the Compose network at `postgresql:5432` and publishes no host port. The Hive
metastore and Airflow databases retain separate credentials, volumes and lifecycles.
Cluster includes this profile. Standalone omits it.

Set `APP_DB_ADMIN_PASSWORD` and `APP_DB_PASSWORD` before creating the volume. The
development defaults are suitable only for an isolated example. Set `APP_DB_NAME` and
`APP_DB_USER` to override the default `application` database and login. The initialization
script grants the login permission to create and use tables in the public schema.
It has no superuser, database creation or role creation privileges.

```bash
./platform.sh up postgresql
./platform.sh smoke postgresql
./platform.sh shell postgresql
./platform.sh down postgresql
```

Initialization runs only on an empty volume. Change existing credentials in PostgreSQL
and update all clients together. Back up the database before an upgrade and test restores
on a separate volume. The bundled instance has no standby or automatic failover.

## HDFS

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

## Hive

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

## HBase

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

## Redis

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

## Elasticsearch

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
