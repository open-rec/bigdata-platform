# bigdata-platform v0.2.2

Part of the OpenRec v0.2.2 source distribution.

- Allow applications to supply monitoring, Kafka topics and Airflow configuration through Compose overlays.
- Use the OpenRec distribution's `platform/platform.sh` for OpenRec deployments. Direct platform startup uses generic defaults.
- Preserve existing named volumes when switching deployments. Review custom overrides before restarting services.

Use the [pinned component set](https://github.com/open-rec/openrec/blob/v0.2.2/release/openrec.json)
and the [upgrade and rollback guide](https://github.com/open-rec/openrec/blob/v0.2.2/RELEASE_NOTES.md).
See the [changelog](https://github.com/open-rec/bigdata-platform/blob/v0.2.2/CHANGELOG.md).
