# Changelog

## 0.2.8 — 2026-12-30

- Retry Apache downloads and verify bundled Kafka, HBase and ZooKeeper archives.
- Use a shared image tag for prebuilt deployments while keeping service-specific versions for source builds.
- Start a prepared set of local images without pulling or rebuilding them. Use upstream registry defaults for Airflow and monitoring.
- Cache Spark and Flink image layers separately in CI and keep the engine launch checks.

## 0.2.7 — 2026-12-30

- Build Spark with PyPI in CI and allow local mirrors through `SPARK_PIP_INDEX_URL`.
- Start individual services or groups such as monitoring with their required dependencies. Select only local Dockerfiles for image builds.
- Default the independent Elasticsearch cluster to `elasticsearch`. Check the configured identity in the smoke test. OpenRec supplies `openrec-es` in both modes.
- Use the same configurable PostgreSQL image tag for the separate application, Airflow and Hive databases.

## 0.2.6 — 2026-12-29

- Add PostgreSQL as an independently selectable platform service with persistent storage, an application role and a readiness check.
- Document database initialization and recovery. Keep application metadata separate from Airflow and Hive storage.

## 0.2.5 — 2026-12-29

- Skip Kafka and HBase scrapes in Standalone to avoid false alarms. Cluster keeps both exporters.
- Split the operations reference into focused deployment and service guides.
- Keep the existing storage images and topology. OpenRec supplies its experiment topic and dashboards through the distribution overrides.

## 0.2.2 — 2026-12-27

- Allow applications to supply monitoring, Kafka topics and Airflow configuration through Compose overlays.
- Use the OpenRec distribution's `platform/platform.sh` for OpenRec deployments. Direct platform startup uses generic defaults.
- Preserve existing named volumes when switching deployments. Review custom overrides before restarting services.

## 0.2.1 — 2026-12-26

- Update example Java artifact paths for OpenRec v0.2.1. Platform images, ports and persistent volume layouts are unchanged.

## 0.2.0 — 2026-10-18

- Add an optional configurable CUDA 12.9 vLLM embedding service.
- Support reuse of local images for regression runs and document versioned Kafka mutations.

## 0.1.0 — 2026-10-05

First coordinated release. See [release notes](https://github.com/open-rec/bigdata-platform/blob/v0.1.0/RELEASE_NOTES.md) for features, compatibility and known limitations.
