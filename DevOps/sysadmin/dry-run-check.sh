#!/usr/bin/env bash
# Checks one lab machine before the exam. Run it after the fresh 3-node cluster is up:
#
#   bash dry-run-check.sh
#
# It tests what the exam needs, prints PASS / FAIL / WARN for each check, and deletes
# everything it created. FAIL = the exam will break on this machine. WARN = fix it if you can.
# Exit code = number of FAILs (0 means ready).

PORT="${PORT:-8080}"
NS=dry-run-check
FAILS=0
WARNS=0
PORT_BUSY=no
TMP=$(mktemp -d)

pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILS=$((FAILS + 1)); }
warn() { echo "WARN  $1"; WARNS=$((WARNS + 1)); }
have() { command -v "$1" >/dev/null 2>&1; }
port_free() { ! (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

cleanup() {
  [ -f "$TMP/compose.yaml" ] && docker compose -f "$TMP/compose.yaml" -p dry-run-check down -v >/dev/null 2>&1
  kubectl delete namespace "$NS" --wait=false >/dev/null 2>&1
  docker rmi -f dry-run-check/local:1 dry-run-check/npm:1 >/dev/null 2>&1
  rm -rf "$TMP"
}
trap cleanup EXIT

echo "Machine: $(hostname)   $(date '+%Y-%m-%d %H:%M %Z')"

echo "== 0. Machine and tools"
for t in docker kubectl git curl unzip; do
  if have "$t"; then pass "$t installed"; else fail "$t not installed"; fi
done
if docker compose version >/dev/null 2>&1; then pass "docker compose works"; else fail "docker compose not available"; fi
if have code || have gedit || have nano || have vim; then pass "a code editor is installed"; else warn "no code editor found (VS Code recommended)"; fi
if have firefox || have google-chrome || have chromium || have chromium-browser; then pass "a web browser is installed"; else warn "no web browser found"; fi

MEM_GB=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo 2>/dev/null)
if [ -n "$MEM_GB" ] && [ "$MEM_GB" -lt 8 ]; then warn "only ${MEM_GB} GB RAM (8 GB or more recommended)"; else pass "RAM ${MEM_GB:-?} GB"; fi
DISK_GB=$(df -Pk "$HOME" | awk 'NR==2 {printf "%d", $4/1024/1024}')
if [ "$DISK_GB" -lt 15 ]; then fail "only ${DISK_GB} GB free in $HOME (need 15 GB)"; else pass "${DISK_GB} GB free in $HOME"; fi
if have timedatectl && timedatectl show -p NTPSynchronized --value 2>/dev/null | grep -q yes; then
  pass "clock is synchronised"
else
  warn "clock may not be synchronised (wrong time breaks HTTPS logins): $(date)"
fi

echo "== 1. Docker Desktop and cluster"
if docker info >/dev/null 2>&1; then pass "Docker engine is running"; else fail "Docker engine not reachable (is Docker Desktop started?)"; fi
CTX=$(kubectl config current-context 2>/dev/null)
if [ "$CTX" = "docker-desktop" ]; then pass "kubectl context is docker-desktop"; else fail "kubectl context is '$CTX' (run: kubectl config use-context docker-desktop)"; fi
K8S_OK=yes
if ! API_ERR=$(kubectl get --raw /readyz 2>&1 >/dev/null); then
  K8S_OK=no
  fail "kubectl cannot talk to the cluster: $(echo "$API_ERR" | tail -n 1 | cut -c1-200)"
  echo "      Wait until Kubernetes shows as running; if it still fails, Reset Kubernetes cluster."
fi
READY=$(kubectl get nodes --no-headers 2>/dev/null | awk '$2 == "Ready"' | wc -l | tr -d ' ')
if [ "$READY" = "3" ]; then pass "3 nodes Ready"; else fail "expected 3 Ready nodes, found $READY"; fi
if kubectl get storageclass 2>/dev/null | grep -q '(default)'; then
  pass "a default StorageClass exists"
else
  fail "no default StorageClass"
fi
LEFT=$(kubectl get deploy,sts,cronjob,svc,pvc -n default --no-headers 2>/dev/null | grep -v '^service/kubernetes ' | wc -l | tr -d ' ')
if [ "$LEFT" = "0" ]; then pass "default namespace is empty"; else fail "default namespace has $LEFT objects left (reset the Kubernetes cluster)"; fi

echo "== 2. Previous student logged out"
if grep -q 'index.docker.io' "$HOME/.docker/config.json" 2>/dev/null || docker info 2>/dev/null | grep -q '^ *Username:'; then
  warn "Docker looks logged in (run: docker logout, and sign out in Docker Desktop)"
else
  pass "Docker not logged in"
fi
if [ -s "$HOME/.git-credentials" ]; then warn "~/.git-credentials exists (delete it)"; else pass "no ~/.git-credentials"; fi
if have gh && gh auth status >/dev/null 2>&1; then warn "gh CLI is logged in (run: gh auth logout)"; else pass "gh CLI not logged in"; fi
if [ -n "$(git config --global user.email 2>/dev/null)" ]; then
  warn "git global user.email is set to someone ($(git config --global user.name)); clear it: git config --global --unset user.email; git config --global --unset user.name"
else
  pass "no git identity left from a previous student"
fi
N=$(docker ps -aq --filter label=com.docker.compose.project 2>/dev/null | wc -l | tr -d ' ')
if [ "$N" = "0" ]; then pass "no Compose containers left"; else warn "$N Compose containers left (see README, step 3)"; fi
N=$(docker images --format '{{.Repository}}' 2>/dev/null | grep -cE -- '-(backend|frontend)$')
if [ "$N" = "0" ]; then pass "no exam images left"; else warn "$N old -backend/-frontend images left (see README, step 3)"; fi

echo "== 3. Internet (from this machine)"
for url in https://github.com https://hub.docker.com https://registry-1.docker.io/v2/ https://registry.npmjs.org/express; do
  CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$url")
  if [ "$CODE" != "000" ]; then pass "reach $url (HTTP $CODE)"; else fail "cannot reach $url"; fi
done
if git ls-remote https://github.com/git/git.git HEAD >/dev/null 2>&1; then pass "git can talk to GitHub over HTTPS"; else fail "git cannot reach GitHub over HTTPS (proxy?)"; fi

echo "== 4. Base images on this machine (pulls any that are missing)"
for img in node:24-alpine nginx:alpine postgres:17-alpine busybox:1.36; do
  if docker image inspect "$img" >/dev/null 2>&1; then
    pass "$img present"
  elif docker pull -q "$img" >/dev/null 2>&1; then
    pass "$img pulled"
  else
    fail "$img missing and could not be pulled from Docker Hub"
  fi
done

echo "== 5. docker build can run npm (internet inside a build)"
mkdir -p "$TMP/npm"
printf 'FROM node:24-alpine\nWORKDIR /app\nRUN npm init -y >/dev/null && npm install --no-audit --no-fund ms@2.1.3\n' > "$TMP/npm/Dockerfile"
if timeout 300 docker build -q -t dry-run-check/npm:1 "$TMP/npm" >/dev/null 2>"$TMP/npm.log"; then
  pass "npm install works inside docker build"
else
  fail "npm install fails inside docker build (proxy/DNS in Docker Desktop?): $(tail -n 3 "$TMP/npm.log" | tr '\n' ' ')"
fi

echo "== 6. Docker Compose publishes localhost:$PORT"
if ! port_free "$PORT"; then
  fail "something already listens on localhost:$PORT (stop it, or Compose and port-forward cannot use it)"
  PORT_BUSY=yes
else
  pass "localhost:$PORT is free"
  cat > "$TMP/compose.yaml" <<EOF
services:
  web:
    image: nginx:alpine
    ports:
      - "$PORT:80"
  db:
    image: postgres:17-alpine
    environment:
      POSTGRES_PASSWORD: check
    volumes:
      - dbdata:/var/lib/postgresql/data
volumes:
  dbdata:
EOF
  if docker compose -f "$TMP/compose.yaml" -p dry-run-check up -d >/dev/null 2>&1; then
    OK=no
    for i in $(seq 1 15); do
      if curl -s -o /dev/null --max-time 2 "http://localhost:$PORT/"; then OK=yes; break; fi
      sleep 2
    done
    if [ "$OK" = "yes" ]; then pass "Compose app answers at http://localhost:$PORT"; else fail "Compose app does not answer at http://localhost:$PORT"; fi
    OK=no
    for i in $(seq 1 20); do
      if docker compose -f "$TMP/compose.yaml" -p dry-run-check exec -T db pg_isready -U postgres >/dev/null 2>&1; then OK=yes; break; fi
      sleep 2
    done
    if [ "$OK" = "yes" ]; then pass "postgres:17-alpine starts with a named volume"; else fail "postgres:17-alpine did not become ready under Compose"; fi
  else
    fail "docker compose up failed"
  fi
  docker compose -f "$TMP/compose.yaml" -p dry-run-check down -v >/dev/null 2>&1
  rm -f "$TMP/compose.yaml"
fi

if [ "$K8S_OK" = "no" ]; then
  echo "SKIP  Kubernetes checks 7-9: kubectl cannot talk to the cluster (see section 1)"
else
# Remove anything left from an earlier run, and wait until it is gone.
kubectl delete namespace "$NS" --ignore-not-found --wait=true >/dev/null 2>&1
kubectl create namespace "$NS" >/dev/null

echo "== 7. Kubernetes: image from Docker Hub, PVC, Service DNS, port-forward"
cat <<EOF | kubectl apply -n "$NS" -f - >/dev/null
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: check-data
spec:
  accessModes:
    - ReadWriteOnce
  resources:
    requests:
      storage: 100Mi
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: web
spec:
  replicas: 1
  selector:
    matchLabels:
      app: web
  template:
    metadata:
      labels:
        app: web
    spec:
      containers:
        - name: web
          image: nginx:alpine
          ports:
            - containerPort: 80
          volumeMounts:
            - name: data
              mountPath: /data
      volumes:
        - name: data
          persistentVolumeClaim:
            claimName: check-data
---
apiVersion: v1
kind: Service
metadata:
  name: web
spec:
  selector:
    app: web
  ports:
    - port: 80
      targetPort: 80
EOF

if kubectl rollout status -n "$NS" deployment/web --timeout=180s >/dev/null 2>&1; then
  pass "pod with nginx:alpine is running"
else
  fail "nginx:alpine pod did not start (kubectl describe pod -n $NS)"
fi

if [ "$(kubectl get pvc -n "$NS" check-data -o jsonpath='{.status.phase}')" = "Bound" ]; then
  pass "PVC bound"
else
  fail "PVC not bound"
fi

if kubectl run dns-check -n "$NS" --image=busybox:1.36 --restart=Never --rm -i --quiet \
     --command -- wget -q -O /dev/null -T 5 http://web >/dev/null 2>&1; then
  pass "a pod reaches another pod by Service name (cluster DNS works)"
else
  fail "a pod cannot reach Service 'web' by name (cluster DNS / pod network broken)"
fi

if [ "$PORT_BUSY" = "yes" ]; then
  echo "SKIP  port-forward check: localhost:$PORT was already taken"
else
  kubectl port-forward -n "$NS" service/web "$PORT:80" >/dev/null 2>&1 &
  PF_PID=$!
  OK=no
  for i in $(seq 1 15); do
    if curl -s -o /dev/null --max-time 2 "http://localhost:$PORT/"; then OK=yes; break; fi
    sleep 2
  done
  kill "$PF_PID" >/dev/null 2>&1
  wait "$PF_PID" 2>/dev/null
  if [ "$OK" = "yes" ]; then
    pass "kubectl port-forward service/web $PORT:80 answers at http://localhost:$PORT"
  else
    fail "kubectl port-forward does not answer at http://localhost:$PORT"
  fi
fi

echo "== 8. CronJob with timeZone and a manual run (batch 3)"
cat <<EOF | kubectl apply -n "$NS" -f - >/dev/null 2>"$TMP/cj.log"
apiVersion: batch/v1
kind: CronJob
metadata:
  name: check-cron
spec:
  schedule: "30 1 * * *"
  timeZone: "Asia/Kolkata"
  concurrencyPolicy: Forbid
  jobTemplate:
    spec:
      backoffLimit: 2
      template:
        spec:
          restartPolicy: OnFailure
          containers:
            - name: check
              image: postgres:17-alpine
              command:
                - pg_dump
                - --version
EOF
if [ -s "$TMP/cj.log" ]; then
  fail "CronJob with timeZone rejected: $(cat "$TMP/cj.log")"
elif kubectl create job -n "$NS" check-run-1 --from=cronjob/check-cron >/dev/null 2>&1 \
     && kubectl wait -n "$NS" --for=condition=complete job/check-run-1 --timeout=120s >/dev/null 2>&1; then
  pass "kubectl create job --from=cronjob runs to completion"
else
  fail "manual Job from the CronJob did not complete"
fi

echo "== 9. Locally built image, never pushed"
mkdir -p "$TMP/local"
printf 'FROM busybox:1.36\nCMD ["sh", "-c", "echo local-image-ok; sleep 3600"]\n' > "$TMP/local/Dockerfile"
docker build -q -t dry-run-check/local:1 "$TMP/local" >/dev/null 2>&1
kubectl run local -n "$NS" --image=dry-run-check/local:1 --image-pull-policy=IfNotPresent >/dev/null
if kubectl wait -n "$NS" --for=condition=Ready pod/local --timeout=60s >/dev/null 2>&1; then
  pass "cluster runs a locally built image (students could skip Docker Hub; the paper still asks for it)"
else
  echo "INFO  cluster cannot see locally built images; students must push to Docker Hub (the paper asks for this anyway)"
fi
fi

echo
if [ "$FAILS" = "0" ]; then
  echo "All checks passed. ($WARNS warning(s))"
else
  echo "$FAILS check(s) failed, $WARNS warning(s)."
fi
exit "$FAILS"
