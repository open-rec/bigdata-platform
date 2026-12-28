# bigdata-platform v0.2.5

- Skip Kafka and HBase scrapes in Standalone to avoid false alarms. Cluster keeps both exporters.
- Split the operations reference into focused deployment and service guides.
- Keep the existing storage images and topology. OpenRec supplies its experiment topic and dashboards through the distribution overrides.

For deployment and rollback, follow the [OpenRec v0.2.5 release notes](https://github.com/open-rec/openrec/blob/v0.2.5/RELEASE_NOTES.md).
