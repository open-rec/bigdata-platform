# Spark and Flink

[OpenRec Data Platform](../README.md)

Run the shell examples from the `bigdata-platform` checkout.

## Spark

A standalone master with two workers, a history server reading `/spark-logs` on HDFS, and JupyterLab.
The image bakes in `spark-sql-kafka-0-10` and its transitive jars, so structured streaming against the
platform's brokers needs no `--packages` at submit time.

`spark/conf/spark-defaults.conf` is bind-mounted, not baked in — edit it and restart the Spark
services, no rebuild:

```shell
./platform.sh restart spark-master spark-worker-1 spark-worker-2 spark-history jupyterlab
```

**Hive integration is enabled by default.** Spark 4.0.4 uses its bundled Thrift client with
`hive.metastore.uris` pointing at the Hive 4 service. This configuration supports the metadata
operations used by OpenRec without falling back to a local Derby
metastore. Start the Hive profile before submitting warehouse jobs; the example cluster does this
automatically.

Submit a job:

```shell
docker exec -it spark-master /opt/spark/bin/spark-submit \
  --master spark://spark-master:7077 /opt/workspace/your_job.py
```

`/opt/workspace` is a shared volume visible to both workers and JupyterLab.

## Flink

Flink 2.2.1 runs one JobManager and two TaskManagers with two slots each. It is parallel to Spark:
both are part of Cluster mode, but deploy a given streaming job to only one engine. Checkpoints and
savepoints use HDFS paths under `/openrec/checkpoints/flink` and `/openrec/savepoints/flink`.

```shell
./platform.sh up flink
docker cp ../data-processor/flink/target/rec-flink-0.2.7.jar \
  flink-jobmanager:/opt/flink/jobs/openrec-features.jar
docker exec flink-jobmanager flink run -d \
  -c com.openrec.dp.flink.DpJob /opt/flink/jobs/openrec-features.jar
```

Open `http://localhost:8087` to inspect jobs, checkpoints and TaskManagers. The image includes the
shaded Hadoop 3.4.1 client jars required by the HDFS sinks. Image construction merges
`flink/conf/flink-conf.yaml` into the upstream `config.yaml`, preserving its JVM module arguments;
rebuild with `./platform.sh build flink` after changing it.

## Java 21 engine compatibility

Spark 4.0.4 (Scala 2.13) and Flink 2.2.1 images run on Java 21. Upgrade the matching
data-processor jars and rec-algorithm runner together. All OpenRec Java application/library
artifacts also require Java 21; this does not imply a platform-wide daemon JVM replacement.
ZooKeeper 3.9.2 and Kafka 3.7.1 use `JRE_BASE_IMAGE=eclipse-temurin:11-jre-jammy`, while
Compose passes that same image to HBase 2.5.10 through the `HBASE_JDK_IMAGE` build argument. The JRE 11 badge describes
these services. HDFS 3.3.6 and Hive 4.0.1 retain the JVMs in their upstream base images;
real Kafka, HDFS, Hive metastore and HBase integration checks passed from the new engines.
Flink Java 21 support remains experimental upstream.

The Flink image supplies shaded Hadoop 3.4.1 clients and preserves upstream JVM module
arguments when merging `flink/conf/flink-conf.yaml` into Flink 2's `config.yaml`.
Do not inject the old Hadoop 2 uber jar or Flink 1.14 RocksDB/JNI jars.

Building new images does not migrate running streaming state. Before recreating an existing
engine cluster, stop submissions, drain jobs, preserve old images and back up checkpoints.
Do not let two engines write the same checkpoint.
