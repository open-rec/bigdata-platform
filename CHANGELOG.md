# Changelog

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
