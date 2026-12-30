# OpenRec Big Data Platform v0.2.8

- Use a shared image tag for prebuilt deployments while keeping service-specific versions for source builds.
- Start a prepared set of local images without pulling or rebuilding them. Use upstream registry defaults for Airflow and monitoring.
- Cache Spark and Flink image layers separately in CI and keep the engine launch checks.
- Use the Apache archive by default and verify Kafka, HBase and ZooKeeper downloads. Set `APACHE_DIST_URL` for a local mirror.

## Upgrade and rollback

For an independent deployment, leave `PLATFORM_IMAGE_TAG` unset. If you use a mirror, set the upstream image variables explicitly. With `OPENREC_REUSE_IMAGES=true`, load every required image before startup. To roll back, restore the previous Compose files and image settings while retaining your data volumes.
