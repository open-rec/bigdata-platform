# Storage

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## PostgreSQL

The `postgresql` profile runs an application database with its own `app-pgdata` volume.
It joins the Compose network at `postgresql:5432` and publishes no host port. The Hive
metastore and Airflow databases retain separate credentials, volumes and lifecycles.
Cluster includes this profile. Standalone omits it.

The application, Hive metastore and Airflow metadata services all use the
upstream `postgres:${POSTGRES_VERSION}` image. Changing the tag in `.env`
affects all three. Plan upgrades for each data volume before changing major
versions. Only the application database mounts [10-app.sh](../postgresql/10-app.sh)
in `/docker-entrypoint-initdb.d/`.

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

Redis runs on port 6379 in the Compose network with AOF and RDB persistence.
The development setup has **no password**. Configure clients together with the
server if enabling authentication. The image includes [redis.conf](../redis/redis.conf).
After editing it, run `./platform.sh build redis` and `./platform.sh up redis`.
Compose reads `REDIS_MAXMEMORY` and `REDIS_MAXMEMORY_POLICY` from `.env`.

```shell
./platform.sh shell redis
redis> ping
redis> info persistence
```

## Elasticsearch

The platform starts one HTTPS node with basic authentication and its exporter.
The cluster name defaults to `elasticsearch`. Set `ES_CLUSTER_NAME` in `.env` or
in the launching shell to override it. The node name, certificate and internal
address `https://elasticsearch:9200` stay the same. The OpenRec launcher supplies
its own default, `openrec-es`.

The image includes [elasticsearch.yml](../elasticsearch/conf/elasticsearch.yml).
Compose also mounts it read-only so cached images use the current settings.
After changing the name, run `up es` to recreate the container with the new
environment. A plain restart reuses the previous environment. The data and
certificate volumes persist. For direct `docker run`, rebuild the image once
when upgrading from a version that baked in a fixed name.

```shell
ES_CLUSTER_NAME=lab-search ./platform.sh up es
./platform.sh smoke es
```

To inspect a running node, including one started without its exporter, query it
inside the container. The entrypoint generates the CA and node certificate on
first start. The password comes from `ELASTIC_PASSWORD`.

```shell
docker compose --profile elasticsearch exec -T elasticsearch \
  sh -c 'curl -fsS --cacert config/certs/ca/ca.crt -u "elastic:$ELASTIC_PASSWORD" "https://localhost:9200/_cluster/health?pretty"'
```
