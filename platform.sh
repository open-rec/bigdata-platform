#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# open-rec bigdata-platform control script.
#
# Wraps docker compose so you name a *component* and get its dependency
# closure of profiles. `up hive` starts HDFS and YARN too, because a Hive
# warehouse without them is not a warehouse.
#
#   ./platform.sh up [mode|component...] default: standalone
#   ./platform.sh down [mode|component...] default: standalone
#   ./platform.sh down -v              destroy the whole project and all data
#   ./platform.sh ps
#   ./platform.sh logs [service...]
#   ./platform.sh restart [service...]
#   ./platform.sh build [component...]  build only images with local Dockerfiles
#   ./platform.sh pull [mode|component...] pre-pull third-party images
#   ./platform.sh init [component...]   re-run the bootstrap one-shots
#   ./platform.sh smoke [component...]  verify what is running
#   ./platform.sh shell <target>        zk|kafka|hdfs|hive|hbase|spark|flink|airflow|postgresql|redis|es|prometheus|grafana
#   ./platform.sh config [standalone|cluster]  resolved compose config
# ---------------------------------------------------------------------------
set -euo pipefail

cd "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

readonly COMPONENTS=(zookeeper kafka hdfs yarn hive hbase spark flink airflow postgresql redis elasticsearch monitoring vllm)
readonly STANDALONE_COMPONENTS=(redis elasticsearch monitoring)
readonly CLUSTER_COMPONENTS=(zookeeper kafka hdfs yarn hive hbase spark flink airflow postgresql redis elasticsearch monitoring)

# --- docker compose v2 / v1 ------------------------------------------------
if docker compose version >/dev/null 2>&1; then
  DC=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
  DC=(docker-compose)
else
  echo "error: neither 'docker compose' nor 'docker-compose' is available" >&2
  exit 1
fi

# --- helpers ---------------------------------------------------------------
die() { echo "error: $*" >&2; exit 1; }
note() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }

# A resolved component maps one-to-one to its Compose profile. Dependency
# expansion happens once in dependency_components_for() so every lifecycle
# command uses the same closure.
profiles_for() {
  case "$1" in
    zookeeper|kafka|hdfs|yarn|hive|hbase|spark|flink|airflow|postgresql|redis|elasticsearch|monitoring|vllm)
      echo "$1"
      ;;
    *)         die "unknown component '$1' (valid: ${COMPONENTS[*]} all)" ;;
  esac
}

# Canonical dependency graph shared by up/build/pull/init/smoke. Output is
# order-preserving and de-duplicated so initialization and diagnostics remain
# predictable when several requested components share HDFS or ZooKeeper.
dependency_components_for() {
  local component
  for component in "$@"; do
    case "$component" in
      zookeeper)     echo "zookeeper" ;;
      kafka)         printf '%s\n' zookeeper kafka ;;
      hdfs)          echo "hdfs" ;;
      yarn)          printf '%s\n' hdfs yarn ;;
      hive)          printf '%s\n' hdfs yarn hive ;;
      hbase)         printf '%s\n' zookeeper hdfs hbase ;;
      spark)         printf '%s\n' hdfs spark ;;
      flink)         printf '%s\n' hdfs flink ;;
      airflow)       echo "airflow" ;;
      postgresql)    echo "postgresql" ;;
      redis)         echo "redis" ;;
      elasticsearch) echo "elasticsearch" ;;
      monitoring)    echo "monitoring" ;;
      vllm)          echo "vllm" ;;
      *)             die "unknown component '$component' (valid: ${COMPONENTS[*]})" ;;
    esac
  done | awk '!seen[$0]++'
}

# Names must be checked here, in the main shell: profiles_for runs inside a
# process substitution below, where die() can only kill the subshell — an
# unknown component would otherwise silently expand to no profiles at all.
validate_components() {
  local component
  for component in "$@"; do
    case "$component" in
      zookeeper|kafka|hdfs|yarn|hive|hbase|spark|flink|airflow|postgresql|redis|elasticsearch|monitoring|vllm|all) ;;
      *) die "unknown component '$component' (valid: ${COMPONENTS[*]} all)" ;;
    esac
  done
}

# Expands deployment modes and compatibility aliases so every other function
# only ever sees canonical component names. Modes are the normal user entry
# point; individual components remain available for development and repair.
normalize_components() {
  local component
  for component in "$@"; do
    case "$component" in
      postgres|pg)           echo "postgresql" ;;
      es)                    echo "elasticsearch" ;;
      standalone|storage)    printf '%s\n' "${STANDALONE_COMPONENTS[@]}" ;;
      cluster|all)           printf '%s\n' "${CLUSTER_COMPONENTS[@]}" ;;
      *)                     echo "$component" ;;
    esac
  # Order-preserving dedupe: 'standalone redis' must not process redis twice.
  done | awk '!seen[$0]++'
}

# Turns component names into a deduplicated --profile argument list.
profile_args() {
  local -a wanted=()
  local component profile
  for component in "$@"; do
    for profile in $(profiles_for "$component"); do
      wanted+=("$profile")
    done
  done
  printf '%s\n' "${wanted[@]}" | sort -u | while read -r profile; do
    printf -- '--profile\n%s\n' "$profile"
  done
}

# Every profile, for commands that should see the whole platform (ps, logs,
# down): a service whose profile is not enabled is invisible to compose.
all_profile_args() {
  local profile
  for profile in "${COMPONENTS[@]}"; do
    printf -- '--profile\n%s\n' "$profile"
  done
}

compose() {
  local -a args=()
  mapfile -t args < <(all_profile_args)
  "${DC[@]}" "${args[@]}" "$@"
}

compose_for() {
  local components="$1"; shift
  local -a args=()
  mapfile -t args < <(profile_args $components)
  "${DC[@]}" "${args[@]}" "$@"
}

running() {
  [[ -n "$(compose ps -q "$1" 2>/dev/null)" ]]
}

# One target per locally built image. Compose pulls upstream services such
# as PostgreSQL, Airflow and exporters separately.
build_targets() {
  case "$1" in
    zookeeper)     echo "zookeeper-1" ;;
    kafka)         echo "kafka-1" ;;
    hdfs)          echo "namenode" ;;
    yarn)          echo "resourcemanager" ;;
    hive)          echo "hive-metastore" ;;
    hbase)         echo "hbase-master" ;;
    spark)         echo "spark-master" ;;
    flink)         echo "flink-jobmanager" ;;
    redis)         echo "redis" ;;
    elasticsearch) echo "elasticsearch" ;;
    vllm)          echo "vllm" ;;
    *)             echo "" ;;
  esac
}

# Bootstrap one-shots, per component. Each is idempotent.
init_targets() {
  case "$1" in
    hdfs)  echo "hdfs-init" ;;
    kafka) echo "kafka-init" ;;
    hive)  echo "hive-schema-init hive-libs-init" ;;
    airflow) echo "airflow-init" ;;
    *)     echo "" ;;
  esac
}

# --- commands --------------------------------------------------------------
cmd_up() {
  local -a requested=("$@")
  if [[ ${#requested[@]} -eq 0 ]]; then requested=(standalone); fi
  local -a normalized=() components=()
  mapfile -t normalized < <(normalize_components "${requested[@]}")
  validate_components "${normalized[@]}"
  mapfile -t components < <(dependency_components_for "${normalized[@]}")
  # Direct Compose deployments retain the full target set by default.
  case "${requested[*]}" in
    standalone|storage) export PLATFORM_MONITORING_MODE=standalone ;;
    cluster|all) export PLATFORM_MONITORING_MODE=cluster ;;
  esac
  note "starting: ${components[*]}"
  # A locally rebuilt image makes Compose recreate its old container. Docker
  # can try to bind the replacement before the stopped container's
  # userland-proxy has fully released its host port (notably Kafka's 29092),
  # producing a false "address already in use". Remove only stopped
  # containers first; named volumes and all persisted data remain untouched,
  # while running services are deliberately left alone.
  compose_for "${components[*]}" rm -f
  if [[ "${OPENREC_REUSE_IMAGES:-false}" == true ]]; then
    compose_for "${components[*]}" up -d --no-build --pull never
  else
    compose_for "${components[*]}" up -d
  fi
  note "state"
  compose ps
  printf '\nStartup is asynchronous. Check ./platform.sh ps, then run ./platform.sh smoke %s\n' "${requested[*]}"
}

cmd_down() {
  if [[ "${1:-}" == "-v" ]]; then
    [[ $# -eq 1 ]] || die "'down -v' does not accept a mode; it destroys all modes and volumes"
    note "destroying all modes and volumes"
    compose down -v
    return
  fi
  local -a requested=("$@")
  if [[ ${#requested[@]} -eq 0 ]]; then requested=(standalone); fi
  # Component-level down stops only the explicitly requested components. Its
  # dependencies may be shared by other running components (Kafka and HBase
  # share ZooKeeper; Hive, HBase, Spark and Flink share HDFS). Deployment modes
  # are expanded by normalize_components and still stop their complete set.
  local -a components=()
  mapfile -t components < <(normalize_components "${requested[@]}")
  validate_components "${components[@]}"
  note "stopping: ${components[*]}"
  # ZooKeeper owns Kafka's ephemeral /brokers/ids/* registrations. Stopping
  # the whole Compose project concurrently can terminate ZooKeeper before the
  # brokers unregister, causing NodeExists failures on an immediate restart.
  # Stop brokers first while the ZooKeeper ensemble is still healthy.
  local has_kafka=false has_zookeeper=false component
  for component in "${components[@]}"; do
    [[ "${component}" == "kafka" ]] && has_kafka=true
    [[ "${component}" == "zookeeper" ]] && has_zookeeper=true
  done
  if [[ "${has_kafka}" == true && "${has_zookeeper}" == true ]]; then
    compose stop kafka-init kafka-1 kafka-2 kafka-3
  fi
  compose_for "${components[*]}" stop
}

cmd_ps() { compose ps "$@"; }

cmd_logs() {
  if [[ $# -eq 0 ]]; then
    compose logs -f --tail=200
  else
    compose logs -f --tail=200 "$@"
  fi
}

cmd_restart() {
  [[ $# -eq 0 ]] && die "restart needs at least one service name (see ./platform.sh ps)"
  compose restart "$@"
}

cmd_build() {
  local -a requested=("$@")
  if [[ ${#requested[@]} -eq 0 ]]; then requested=(standalone); fi
  local -a normalized=() components=()
  mapfile -t normalized < <(normalize_components "${requested[@]}")
  validate_components "${normalized[@]}"
  mapfile -t components < <(dependency_components_for "${normalized[@]}")
  local component target
  local -a targets=()
  for component in "${components[@]}"; do
    for target in $(build_targets "$component"); do
      targets+=("$target")
    done
  done
  if [[ ${#targets[@]} -eq 0 ]]; then
    note "nothing to build for: ${components[*]}"
    return 0
  fi
  note "building images for: ${components[*]}"
  compose build "${targets[@]}"
}

cmd_pull() {
  local -a requested=("$@")
  if [[ ${#requested[@]} -eq 0 ]]; then requested=(all); fi
  local -a normalized=() components=()
  mapfile -t normalized < <(normalize_components "${requested[@]}")
  validate_components "${normalized[@]}"
  mapfile -t components < <(dependency_components_for "${normalized[@]}")
  note "pulling third-party images for: ${components[*]} (locally built ones are skipped)"
  # --ignore-buildable landed in a later Compose 2.x. Detect it up front so
  # normal pull progress and genuine registry errors are never hidden.
  if "${DC[@]}" pull --help 2>&1 | grep -q -- '--ignore-buildable'; then
    compose_for "${components[*]}" pull --ignore-buildable
  else
    # Older Compose tries locally-built image names too; keep going after those
    # expected misses while still showing every result to the operator.
    compose_for "${components[*]}" pull --ignore-pull-failures
  fi
}

cmd_init() {
  local -a requested=("$@")
  if [[ ${#requested[@]} -eq 0 ]]; then requested=(standalone); fi
  local -a normalized=() components=()
  mapfile -t normalized < <(normalize_components "${requested[@]}")
  validate_components "${normalized[@]}"
  mapfile -t components < <(dependency_components_for "${normalized[@]}")
  local component target
  for component in "${components[@]}"; do
    for target in $(init_targets "$component"); do
      note "init: $target"
      compose run --rm --no-deps "$target"
    done
  done
}

check() {
  local label="$1"; shift
  local output
  printf '  %-34s' "$label"
  if output=$("$@" 2>&1); then
    printf 'ok\n'
    if [[ -n "${SMOKE_VERBOSE:-}" ]]; then sed 's/^/      /' <<<"$output"; fi
  else
    printf 'FAILED\n'
    sed 's/^/      /' <<<"$output"
    SMOKE_FAILED=1
    SMOKE_FAILURES+=("$label")
  fi
  # Explicit: a non-zero return here would trip `set -e` in the caller.
  return 0
}

smoke_zookeeper() {
  local i
  for i in 1 2 3; do
    check "zookeeper-$i serving" compose exec -T "zookeeper-$i" \
      bash -c 'exec 3<>/dev/tcp/127.0.0.1/2181; printf srvr >&3; grep -E "^Mode: (leader|follower)" <&3'
  done
}

smoke_kafka() {
  check "kafka topics" compose exec -T kafka-1 \
    kafka-topics.sh --bootstrap-server kafka-1:9092 --list
}

smoke_hdfs() {
  check "hdfs live datanodes" compose exec -T namenode \
    bash -c 'hdfs dfsadmin -report | grep -E "^Live datanodes" | grep -qv "(0)"'
  check "hdfs warehouse dir" compose exec -T namenode \
    hdfs dfs -test -d /user/hive/warehouse
  check "hdfs spark-logs dir" compose exec -T namenode \
    hdfs dfs -test -d /spark-logs
  check "hdfs openrec feature dirs" compose exec -T namenode \
    hdfs dfs -test -d /openrec/checkpoints/flink
}

smoke_yarn() {
  check "yarn nodemanagers running" compose exec -T resourcemanager \
    bash -c 'yarn node -list 2>/dev/null | grep -q RUNNING'
}

smoke_hive() {
  check "hdfs Tez runtime archive" compose exec -T namenode \
    hdfs dfs -test -e /apps/tez/tez.tar.gz
  check "hiveserver2 query" compose exec -T hiveserver2 \
    /opt/hive/bin/beeline -u jdbc:hive2://hiveserver2:10000 -n hive --silent=true -e 'show databases;'
  # Metadata-only statements do not start Tez. A temporary table keeps this
  # check isolated while exercising HiveServer2 -> Tez -> YARN end to end.
  check "hive Tez execution" compose exec -T hiveserver2 bash -c \
    '/opt/hive/bin/beeline -u jdbc:hive2://hiveserver2:10000 -n hive --silent=true --showHeader=false --outputformat=tsv2 -e "create temporary table openrec_tez_smoke (value int); insert into openrec_tez_smoke values (1),(2),(3); select sum(value) from openrec_tez_smoke;" 2>/dev/null | grep -qx 6'
}

smoke_hbase() {
  check "hbase cluster status" compose exec -T hbase-master \
    bash -c 'echo "status" | hbase shell -n'
  check "hbase thrift port" compose exec -T hbase-thrift \
    bash -c 'exec 3<>/dev/tcp/127.0.0.1/9090'
}

smoke_spark() {
  check "spark alive workers" compose exec -T spark-master python3 -c '
import json, sys, urllib.request
d = json.load(urllib.request.urlopen("http://spark-master:8080/json/"))
alive = [w for w in d.get("workers", []) if w.get("state") == "ALIVE"]
print("alive workers:", len(alive))
sys.exit(0 if alive else 1)'
}

smoke_flink() {
  local taskmanagers="${FLINK_EXPECTED_TASKMANAGERS:-2}"
  local slots_per_taskmanager="${FLINK_TASK_SLOTS:-2}"
  local total_slots=$((taskmanagers * slots_per_taskmanager))
  check "flink ${taskmanagers} taskmanagers" compose exec -T flink-jobmanager bash -c \
    "curl -fsS http://flink-jobmanager:8081/taskmanagers | grep -o '\"id\"' | wc -l | grep -qx ${taskmanagers}"
  check "flink ${total_slots} task slots" compose exec -T flink-jobmanager bash -c \
    "curl -fsS http://flink-jobmanager:8081/overview | grep -Eq 'slots-total[^0-9]*${total_slots}'"
}

smoke_airflow() {
  check "airflow API health" compose exec -T airflow-api-server \
    curl -fsS http://localhost:8080/api/v2/monitor/health
  check "airflow scheduler heartbeat" compose exec -T airflow-scheduler \
    bash -c 'airflow jobs check --job-type SchedulerJob --hostname "$HOSTNAME"'
  check "airflow DAG processor" compose exec -T airflow-dag-processor \
    bash -c 'airflow jobs check --job-type DagProcessorJob --hostname "$HOSTNAME"'
}

smoke_postgresql() {
  check "postgresql application user" compose exec -T postgresql sh -ec '
    PGPASSWORD=$APP_DB_PASSWORD psql -h 127.0.0.1 -U "$APP_DB_USER" -d "$POSTGRES_DB" -v ON_ERROR_STOP=1 \
      -c "BEGIN; CREATE TEMP TABLE smoke(id integer); INSERT INTO smoke VALUES(1); ROLLBACK"
  '
}

smoke_redis() {
  # sh, not bash: the redis image is alpine-based and ships busybox only.
  check "redis responds" compose exec -T redis redis-cli ping
  check "redis read/write" compose exec -T redis \
    sh -c 'redis-cli set openrec:smoke ok >/dev/null && test "$(redis-cli get openrec:smoke)" = ok && redis-cli del openrec:smoke >/dev/null'
  check "redis persistence enabled" compose exec -T redis \
    sh -c 'redis-cli config get appendonly | grep -qx yes'
}

smoke_elasticsearch() {
  # https + basic auth, exactly how rec-server's EsConfig connects.
  check "elasticsearch cluster health" compose exec -T elasticsearch \
    bash -c 'curl -sf --cacert config/certs/ca/ca.crt -u "elastic:$ELASTIC_PASSWORD" "https://localhost:9200/_cluster/health?wait_for_status=yellow&timeout=10s"'
  check "elasticsearch cluster name" compose exec -T elasticsearch bash -ec '
    actual=$(curl -sf --cacert config/certs/ca/ca.crt -u "elastic:$ELASTIC_PASSWORD" "https://localhost:9200/_cat/health?h=cluster")
    echo "expected ${ES_CLUSTER_NAME:?}, got $actual"
    [[ "$actual" == "$ES_CLUSTER_NAME" ]]
  '
  check "elasticsearch rejects anonymous" compose exec -T elasticsearch \
    bash -c '! curl -sf --cacert config/certs/ca/ca.crt https://localhost:9200/_cluster/health'
}

smoke_vllm() {
  check "vLLM embeddings" compose exec -T vllm python3 /opt/openrec/probe.py embed
}

smoke_monitoring() {
  check "prometheus ready" compose exec -T prometheus \
    wget -q -O /dev/null http://localhost:9090/-/ready
  check "prometheus self target up" compose exec -T prometheus \
    sh -c 'attempt=0; while [ "$attempt" -lt 30 ]; do
      wget -q -O - '\''http://localhost:9090/api/v1/query?query=up%7Bjob%3D%22prometheus%22%7D'\'' \
        | grep -q '\''"value":\[[^]]*,"1"\]'\'' && exit 0
      attempt=$((attempt + 1)); sleep 1
    done; exit 1'
  check "grafana healthy" compose exec -T grafana \
    sh -c 'attempt=0; while [ "$attempt" -lt 30 ]; do
      wget -q -O - http://localhost:3000/api/health 2>/dev/null \
        | grep -q '\''"database": *"ok"'\'' && exit 0
      attempt=$((attempt + 1)); sleep 1
    done
    echo "Grafana health endpoint was not ready after 30 seconds" >&2
    exit 1'
}

component_running() {
  case "$1" in
    zookeeper)
      running zookeeper-1 && running zookeeper-2 && running zookeeper-3 ;;
    kafka)
      running kafka-1 && running kafka-2 && running kafka-3 && running kafka-exporter ;;
    hdfs)
      running namenode && running datanode-1 && running datanode-2 ;;
    yarn)
      running resourcemanager && running nodemanager-1 && running nodemanager-2 ;;
    hive)
      running hive-metastore-db && running hive-metastore && running hiveserver2 ;;
    hbase)
      running hbase-master && running hbase-regionserver-1 \
        && running hbase-regionserver-2 && running hbase-thrift && running blackbox-exporter ;;
    spark)
      running spark-master && running spark-worker-1 && running spark-worker-2 \
        && running spark-history && running jupyterlab ;;
    flink)
      running flink-jobmanager && running flink-taskmanager-1 && running flink-taskmanager-2 ;;
    airflow)
      running airflow-db && running airflow-api-server && running airflow-scheduler \
        && running airflow-dag-processor ;;
    postgresql) running postgresql ;;
    redis) running redis && running redis-exporter ;;
    elasticsearch) running elasticsearch && running elasticsearch-exporter ;;
    monitoring) running prometheus && running grafana ;;
    vllm) running vllm ;;
    *) die "unknown component '$1'" ;;
  esac
}

cmd_smoke() {
  local -a requested=("$@")
  if [[ ${#requested[@]} -eq 0 ]]; then requested=(standalone); fi
  local -a normalized=() components=()
  mapfile -t normalized < <(normalize_components "${requested[@]}")
  validate_components "${normalized[@]}"
  mapfile -t components < <(dependency_components_for "${normalized[@]}")
  SMOKE_FAILED=0
  SMOKE_FAILURES=()
  local component
  for component in "${components[@]}"; do
    if ! component_running "$component"; then
      note "$component: required service is not running"
      SMOKE_FAILED=1
      SMOKE_FAILURES+=("$component is not running")
      continue
    fi
    note "$component"
    "smoke_$component"
  done
  if [[ "$SMOKE_FAILED" -ne 0 ]]; then
    printf '\nFailed smoke checks:\n' >&2
    printf '  - %s\n' "${SMOKE_FAILURES[@]}" >&2
    note "smoke test FAILED — see above (logs: ./platform.sh logs <service>)"
    return 1
  fi
  note "all checks passed"
}

cmd_shell() {
  local target="${1:-}"
  case "$target" in
    zk)    compose exec zookeeper-1 zkCli.sh -server localhost:2181 ;;
    kafka) compose exec kafka-1 bash ;;
    hdfs)  compose exec namenode bash ;;
    hive)  compose exec hiveserver2 /opt/hive/bin/beeline -u jdbc:hive2://hiveserver2:10000 -n hive ;;
    hbase) compose exec hbase-master hbase shell ;;
    spark) compose exec spark-master /opt/spark/bin/spark-sql ;;
    flink) compose exec flink-jobmanager bash ;;
    airflow) compose exec airflow-scheduler bash ;;
    postgresql) compose exec postgresql sh -c 'PGPASSWORD=$APP_DB_PASSWORD exec psql -h 127.0.0.1 -U "$APP_DB_USER" -d "$POSTGRES_DB"' ;;
    redis) compose exec redis redis-cli ;;
    es)    compose exec elasticsearch bash ;;
    prometheus) compose exec prometheus sh ;;
    grafana) compose exec grafana sh ;;
    *)     die "shell target must be one of: zk kafka hdfs hive hbase spark flink airflow postgresql redis es prometheus grafana" ;;
  esac
}

usage() {
  cat <<EOF
open-rec bigdata-platform — docker compose control script

  ./platform.sh up [mode|component...] start a mode or selected components
                                       (default: standalone)
  ./platform.sh down [mode|component...] stop a mode (default: standalone)
  ./platform.sh down -v              destroy all modes and delete all volumes
  ./platform.sh ps                    container state
  ./platform.sh logs [service...]     follow logs
  ./platform.sh restart <service...>  restart named services
  ./platform.sh build [mode|component...] build local images (default: standalone)
  ./platform.sh pull [mode|component...] pre-pull third-party images (default: all)
  ./platform.sh init [mode|component...] re-run bootstrap one-shots
  ./platform.sh smoke [mode|component...] verify a mode (default: standalone)
  ./platform.sh shell <target>        zk|kafka|hdfs|hive|hbase|spark|flink|airflow|postgresql|redis|es|prometheus|grafana
  ./platform.sh config                dump the resolved compose config

modes:
  standalone -> ${STANDALONE_COMPONENTS[*]}
  cluster    -> ${CLUSTER_COMPONENTS[*]}

components: ${COMPONENTS[*]}
aliases: storage (= standalone), all (= cluster), es (= elasticsearch), pg/postgres (= postgresql)

Components are groups of services. For example, up monitoring starts Prometheus
and Grafana. up es starts Elasticsearch and its exporter. For just the node,
run docker compose --profile elasticsearch up -d elasticsearch.

dependency closures (used by up/build/pull/init/smoke):
  kafka -> zookeeper kafka          hive  -> hdfs yarn hive
  yarn  -> hdfs yarn                hbase -> zookeeper hdfs hbase
  spark -> hdfs spark               flink -> hdfs flink
  airflow, postgresql, redis, elasticsearch, monitoring -> themselves

Component-level down stops only the named component; down standalone/cluster
stops every component in that deployment mode.
EOF
}

main() {
  local cmd="${1:-}"
  [[ $# -gt 0 ]] && shift || true
  case "$cmd" in
    up)      cmd_up "$@" ;;
    down)    cmd_down "$@" ;;
    ps)      cmd_ps "$@" ;;
    logs)    cmd_logs "$@" ;;
    restart) cmd_restart "$@" ;;
    build)   cmd_build "$@" ;;
    pull)    cmd_pull "$@" ;;
    init)    cmd_init "$@" ;;
    smoke)   cmd_smoke "$@" ;;
    shell)   cmd_shell "$@" ;;
    config)
      case "${1:-}" in
        standalone|cluster)
          local -a selected
          mapfile -t selected < <(normalize_components "$1")
          shift
          compose_for "${selected[*]}" config "$@" ;;
        *) compose config "$@" ;;
      esac ;;
    ""|-h|--help|help) usage ;;
    *)       usage; die "unknown command '$cmd'" ;;
  esac
}

main "$@"
