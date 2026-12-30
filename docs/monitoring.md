# Monitoring

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## Observability

Both deployment modes include the `monitoring` component. It runs Prometheus and
Grafana from `PROMETHEUS_IMAGE` and `GRAFANA_IMAGE`, with the scrape configuration
and data source mounted from [monitoring](../monitoring). To start just this pair,
run the following commands.

```shell
./platform.sh up monitoring
./platform.sh smoke monitoring
./platform.sh down monitoring
```

Redis, Elasticsearch, Kafka and HBase each start their own exporter. Starting
`monitoring` alone leaves those targets down until their components are running.
To start Prometheus on its own, see [single-service startup](lifecycle.md#select-a-single-service).

Prometheus is available at <http://localhost:9091>. Grafana is available at
<http://localhost:3000>; the default credentials come from `GRAFANA_ADMIN_USER` and
`GRAFANA_ADMIN_PASSWORD` in `.env`. Grafana's default Prometheus data source is provisioned
automatically, so dashboards and exporters can be added without manual data-source setup.
The `standalone` launcher collects Prometheus, Redis and Elasticsearch. The
`cluster` launcher also collects Kafka and HBase. For a standalone monitoring
stack started separately, use `PLATFORM_MONITORING_MODE=standalone ./platform.sh up monitoring`.
Direct Compose deployments default to the cluster target list.
The base configuration includes infrastructure scrape jobs and a Prometheus data source.
Applications can mount extra scrape files under `/etc/prometheus/scrape.d/*.yml`.
Each file contains a `scrape_configs` list. Use a Compose override to add a Grafana
dashboard provider under `/etc/grafana/provisioning/dashboards`. The base configuration
leaves anonymous access and embedding disabled. Prometheus retains metrics for 15 days by default; change `PROMETHEUS_RETENTION` in `.env` when a
different local retention window is required.
