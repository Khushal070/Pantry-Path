#!/usr/bin/env bash
# Deploys a release of the repo to the Airflow VM (infra/modules/airflow-vm) and restarts Airflow
# on it. Run as root on the VM by .github/workflows/deploy-data-pipeline.yml:
#
#   sudo bash gcp-deploy.sh <release.tar.gz> <commit-sha>
#
# <release.tar.gz> is `git archive` of the commit: Git-tracked files only. The VM's copy
# of the repo lives on the data disk (REPO below), so pipeline outputs, the DVC cache and
# logs survive deploys and VM rebuilds. A deploy only replaces Git-tracked files: it
# never touches gitignored outputs, but tracked ones (reports/, the .dvc pointers) go
# back to the committed version.
#
# Steps:
#   1. unpack the release and build its image (fails early, before anything is paused)
#   2. wait until no DAG run is running or queued (up to DRAIN_TIMEOUT_MIN), then pause
#      the unpaused DAGs, so no task is killed or runs on a mix of old and new code
#   3. replace the tracked files, delete the ones the release removed
#   4. docker compose up, wait for every service to be healthy
#   5. check that the DAGs import, then unpause the DAGs that were unpaused before
# If a step fails before 3, the DAGs are unpaused again. From 3 on they stay paused (a
# broken release shouldn't run); .deploy/unpause-after-deploy lists the ones to unpause.
set -euo pipefail

TARBALL="${1:?usage: gcp-deploy.sh <release.tar.gz> <commit-sha>}"
SHA="${2:?usage: gcp-deploy.sh <release.tar.gz> <commit-sha>}"
DATA_DISK=/mnt/disks/data
REPO="$DATA_DISK/pantrypath"
STATE="$REPO/.deploy"              # manifest, deployed commit, DAGs to unpause
AIRFLOW_UID=50000                  # the user the Airflow containers run as (compose: user)
DRAIN_TIMEOUT_MIN="${DRAIN_TIMEOUT_MIN:-60}"
HEALTH_TIMEOUT_MIN="${HEALTH_TIMEOUT_MIN:-10}"
SERVICES=(postgres airflow-apiserver airflow-scheduler airflow-dag-processor airflow-triggerer)

log() { echo "[deploy $(date -u +%H:%M:%S)] $*"; }
die() { echo "[deploy] error: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run as root (sudo)"
[[ -f "$TARBALL" ]] || die "$TARBALL not found"

# The repo copy must be on the data disk, never on the boot disk
mountpoint -q "$DATA_DISK" || die "$DATA_DISK is not mounted"

# One deploy at a time (GitHub's concurrency group covers CI; this covers manual runs)
exec 9>/var/lock/pantrypath-deploy.lock
flock -n 9 || die "another deploy is running"

# ---- Airflow helpers: read state from Postgres, act through the Airflow CLI ----

container() {  # the running container of a compose service, or nothing
  docker ps -q --filter label=com.docker.compose.project=pantrypath \
    --filter "label=com.docker.compose.service=$1"
}
sql() {  # psql over the container's local socket, which needs no password
  docker exec "$(container postgres)" psql -U airflow -d airflow -tAc "$1"
}
airflow_cli() { docker exec "$(container airflow-scheduler)" airflow "$@"; }
active_runs() { sql "SELECT count(*) FROM dag_run WHERE state IN ('running', 'queued')"; }
unpaused_dags() { sql "SELECT dag_id FROM dag WHERE NOT is_paused ORDER BY dag_id"; }

pause_all()   { local d; for d in "$@"; do airflow_cli dags pause "$d" >/dev/null; done; }
unpause_all() { local d; for d in "$@"; do airflow_cli dags unpause "$d" >/dev/null; done; }

PAUSED=()          # DAGs this deploy paused
SWAPPED=false      # true once the files are replaced
on_exit() {
  local code=$?
  rm -rf "${STAGING:-}"
  if [[ $code -ne 0 && ${#PAUSED[@]} -gt 0 ]]; then
    if [[ $SWAPPED == false ]]; then
      log "failed before changing anything: unpausing ${PAUSED[*]}"
      unpause_all "${PAUSED[@]}" || log "could not unpause; do it in the UI"
    else
      log "failed after the new files went in: DAGs stay paused (${PAUSED[*]}); see $STATE/unpause-after-deploy"
    fi
  fi
  exit $code
}
trap on_exit EXIT

# ---- 1. Unpack and build ----

log "deploying ${SHA:0:12}"
STAGING="$(mktemp -d)"
tar -xzf "$TARBALL" -C "$STAGING"
(cd "$STAGING" && find . \( -type f -o -type l \) | sort) > "$STAGING.manifest"

log "building the image"
docker compose -f "$STAGING/data-pipeline/docker-compose.yaml" build --quiet

# ---- 2. Wait for DAG runs, then pause ----

if [[ -n "$(container airflow-scheduler)" && -n "$(container postgres)" ]]; then
  deadline=$(( $(date +%s) + DRAIN_TIMEOUT_MIN * 60 ))
  while :; do
    while (( $(active_runs) > 0 )); do
      (( $(date +%s) < deadline )) \
        || die "DAG runs still active after ${DRAIN_TIMEOUT_MIN} min; nothing changed, re-run the deploy later"
      log "waiting: $(active_runs) DAG run(s) running or queued"
      sleep 30
    done
    mapfile -t PAUSED < <(unpaused_dags)
    pause_all "${PAUSED[@]}"
    # A run can start between the check and the pause: if one did, let it finish first
    (( $(active_runs) == 0 )) && break
    log "a run started while pausing; unpausing to let it finish"
    unpause_all "${PAUSED[@]}"
    PAUSED=()
  done
  log "no active runs; paused: ${PAUSED[*]:-none}"
else
  log "Airflow isn't running (first deploy?): nothing to wait for"
fi

# ---- 3. Replace the tracked files ----

mkdir -p "$REPO"
chown "$AIRFLOW_UID:0" "$REPO"
mkdir -p "$STATE"
printf '%s\n' "${PAUSED[@]}" > "$STATE/unpause-after-deploy"
SWAPPED=true

# Files the previous release had and this one doesn't (paths come from our own manifest)
if [[ -f "$STATE/manifest" ]]; then
  removed=$(comm -23 "$STATE/manifest" "$STAGING.manifest")
  if [[ -n "$removed" ]]; then
    log "removing $(wc -l <<< "$removed") file(s) deleted in Git"
    while IFS= read -r rel; do rm -f -- "$REPO/${rel#./}"; done <<< "$removed"
  fi
fi

# As the Airflow user, so the pipeline can write next to the code (no passwd entry needed)
setpriv --reuid "$AIRFLOW_UID" --regid 0 --clear-groups \
  tar -xzf "$TARBALL" -C "$REPO" --no-same-owner --no-same-permissions
# DVC needs a Git repo (it writes .gitignore entries); the archive has no .git
if [[ ! -d "$REPO/.git" ]]; then
  setpriv --reuid "$AIRFLOW_UID" --regid 0 --clear-groups \
    env HOME="$REPO" git -C "$REPO" init -q   # HOME: root's isn't readable by this user
fi
mv "$STAGING.manifest" "$STATE/manifest"
echo "$SHA" > "$STATE/deployed-commit"

# ---- 4. Restart Airflow on the new release ----

log "starting Airflow"
"$REPO/data-pipeline/scripts/gcp-compose.sh" up -d --remove-orphans

health_deadline=$(( $(date +%s) + HEALTH_TIMEOUT_MIN * 60 ))
for svc in "${SERVICES[@]}"; do
  until [[ "$(docker inspect -f '{{.State.Health.Status}}' "$(container "$svc")" 2>/dev/null)" == healthy ]]; do
    (( $(date +%s) < health_deadline )) || die "$svc not healthy after ${HEALTH_TIMEOUT_MIN} min"
    sleep 10
  done
  log "$svc healthy"
done
init=$(docker ps -aq --filter label=com.docker.compose.project=pantrypath \
  --filter label=com.docker.compose.service=airflow-init | head -1)
[[ "$(docker inspect -f '{{.State.ExitCode}}' "$init")" == 0 ]] || die "airflow-init failed"

# ---- 5. Check the DAGs, then unpause ----

# The dag-processor re-parses every 30 s; give it two passes over the new files
sleep 60
errors=$(sql "SELECT count(*) FROM import_error")
if (( errors > 0 )); then
  sql "SELECT filename, left(stacktrace, 500) FROM import_error" >&2
  die "$errors DAG file(s) failed to import"
fi

if [[ ${#PAUSED[@]} -gt 0 ]]; then
  unpause_all "${PAUSED[@]}"
  log "unpaused: ${PAUSED[*]}"
fi
: > "$STATE/unpause-after-deploy"
PAUSED=()
rm -f "$TARBALL"
log "deployed ${SHA:0:12}"
