#!/usr/bin/env bash
# Checks the built image the way it is meant to run: as a uid of its own,
# with every capability dropped, no-new-privileges and a read-only root
# filesystem.
#
#  1. step-ca starts at all. Upstream's binary carries a file capability
#     (cap_net_bind_service), which the kernel refuses to exec once the
#     capability is dropped; this image's copy has none.
#  2. A new CA is created on first start (DOCKER_STEPCA_INIT_*), Docker's
#     health check reports it healthy, and /health answers.
#  3. It stops promptly on SIGTERM, with exit code 0.
#  4. It starts again from the existing CA, healthy.
#
# Upstream's image is run the same way as a control: if it no longer fails,
# upstream dropped the file capability and this image may be unnecessary,
# which is reported as a warning.
#
# Usage: smoke-test.sh IMAGE VERSION
set -euo pipefail

image="$1"
version="$2"
upstream="smallstep/step-ca:$version"
name="step-ca-uid-smoke"
volume="step-ca-uid-smoke"
uid=54321
port=19000
failures=0

hardened=(--user "$uid:$uid" --read-only --cap-drop ALL --security-opt no-new-privileges:true)
# Docker copies an image's directory into an empty volume on every mount,
# owner included; nocopy keeps the owner set below.
mount=(--mount "type=volume,src=$volume,dst=/home/step,volume-nocopy=true")

ok() { echo "ok   $*"; }
fail() { echo "FAIL $*"; failures=$((failures + 1)); }

cleanup() {
  echo "--- container logs (the generated password left out)"
  docker logs "$name" 2>&1 | grep -v 'password is' || true
  docker rm --force "$name" >/dev/null 2>&1 || true
  docker volume rm "$volume" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# wait_healthy: waits for Docker's health check (the image's own command),
# probed every second while the container starts.
wait_healthy() {
  local status=""
  for _ in $(seq 1 60); do
    status=$(docker inspect --format '{{.State.Health.Status}} {{.State.Status}}' "$name")
    case "$status" in healthy*|*exited*|*dead*) break ;; esac
    sleep 1
  done
  [[ $status == "healthy running" ]]
}

start() { # start ENV...: runs the CA in the background on the volume
  local env=()
  for e in "$@"; do env+=(--env "$e"); done
  docker run --detach --name "$name" "${hardened[@]}" "${mount[@]}" \
    --publish "127.0.0.1:$port:9000" \
    --health-start-period 60s --health-start-interval 1s \
    "${env[@]}" "$image" >/dev/null
}

# --- 1. step-ca starts without capabilities --------------------------------------------
reported=$(docker run --rm "${hardened[@]}" --entrypoint /usr/local/bin/step-ca "$image" version 2>&1 || true)
if grep -q "^Smallstep CA/$version " <<<"$reported"; then
  ok "step-ca $version runs as uid $uid with no capabilities"
else
  fail "step-ca did not run without capabilities: $reported"
fi

if docker pull --quiet "$upstream" >/dev/null 2>&1; then
  if docker run --rm "${hardened[@]}" --entrypoint /usr/local/bin/step-ca "$upstream" version >/dev/null 2>&1; then
    echo "::warning::$upstream now runs without capabilities: upstream may have dropped the file capability, and this image may no longer be needed."
  else
    ok "control: $upstream still refuses to run without capabilities"
  fi
fi

# --- 2. a new CA ---------------------------------------------------------------------------
docker volume create "$volume" >/dev/null
docker run --rm --user 0:0 --cap-drop ALL --cap-add CHOWN "${mount[@]}" \
  --entrypoint chown "$image" "$uid:$uid" /home/step
start "DOCKER_STEPCA_INIT_NAME=Smoke test CA" DOCKER_STEPCA_INIT_DNS_NAMES=localhost

if wait_healthy; then ok "a new CA, healthy"; else fail "the new CA did not become healthy"; fi
health=$(curl --silent --insecure --max-time 5 "https://127.0.0.1:$port/health" || true)
if [[ $health == '{"status":"ok"}' ]]; then ok "/health: $health"; else fail "/health answered '$health'"; fi
running_as=$(docker exec "$name" id -u 2>/dev/null || true)
if [[ $running_as == "$uid" ]]; then ok "runs as uid $uid"; else fail "runs as uid '$running_as'"; fi

# --- 3. a clean stop ---------------------------------------------------------------------
stop_start=$(date +%s)
docker stop --time 30 "$name" >/dev/null
stop_seconds=$(($(date +%s) - stop_start))
exit_code=$(docker inspect --format '{{.State.ExitCode}}' "$name")
if [ "$stop_seconds" -le 10 ] && [ "$exit_code" = 0 ]; then
  ok "stops on SIGTERM ($stop_seconds s, exit code 0)"
else
  fail "stop took $stop_seconds s with exit code $exit_code (want at most 10 s and 0)"
fi

# --- 4. a second start, from the existing CA -------------------------------------------
echo "--- logs of the first start (the generated password left out)"
docker logs "$name" 2>&1 | grep -v 'password is' || true
docker rm "$name" >/dev/null
start
if wait_healthy; then ok "starts again from the existing CA, healthy"; else fail "the existing CA did not start healthy"; fi

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all checks passed"
