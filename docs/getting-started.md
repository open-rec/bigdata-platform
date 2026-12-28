# Choose a deployment

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## Requirements

> This repository provides development and integration infrastructure. Its default Compose
> topology is not an authenticated, highly available production deployment; see [caveats](operations.md#caveats)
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

## Quick start

Choose one mode explicitly. Without an argument, `up`, `build`, and `smoke` default to Standalone.

```shell
./platform.sh build standalone
./platform.sh up standalone
./platform.sh smoke standalone
```

For a separate Cluster deployment, run the following on a suitable host.

```shell
./platform.sh build cluster
./platform.sh up cluster
./platform.sh smoke cluster
```

Bring-up is asynchronous. On a cold start the namenode formats itself, Hive creates its metastore
schema and Kafka creates its topics; two or three minutes is normal. `smoke` is how you find out
whether it worked — `up` returning does not mean the platform is ready.

Stop only the selected mode with `./platform.sh down standalone` or `./platform.sh down cluster`.
`./platform.sh down -v` is deliberately global: it destroys both modes and all persisted data.

## Reuse local images

For local source regression, `OPENREC_REUSE_IMAGES=true ./platform.sh up cluster`
(or `standalone`) uses `--no-build --pull never`. All required images must already exist.
The OpenRec distribution's `--reuse-images` launcher sets this automatically.
