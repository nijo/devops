#!/usr/bin/env bash
# Day 4, Lab 8.1: install Jenkins, pre-configured, as a standalone Docker Compose service (no minikube needed)
# Run from the course repository: bash sample-apps/jenkins/install-jenkins.sh   (about 10 minutes)
# - No setup wizard; admin user + settings from Configuration as Code (~/jenkins/casc/jenkins.yaml)
# - Plugins pre-installed (latest compatible) from ~/jenkins/plugins.txt
# - Image adds: docker CLI, kubectl, maven, ansible; pipelines use the VM's Docker via docker.sock
# - Admin password generated on the VM: ~/jenkins/secrets/admin_password (dir mode 700)
# - Optional: ~/jenkins/k8s-connect.sh links Jenkins to minikube; k8s-disconnect.sh removes the link
set -euo pipefail
trap 'echo; echo "INSTALL FAILED at line $LINENO. Fix the message above, then run the script again: it is safe to re-run."' ERR
fail() { echo "ERROR: $*"; exit 1; }

JDIR="$HOME/jenkins"
mkdir -p "$JDIR/kube" "$JDIR/casc" "$JDIR/secrets"
chmod 700 "$JDIR/secrets"
cd "$JDIR"

# Port for the Jenkins UI: JENKINS_PORT if set, else the port from an earlier run (~/jenkins/port),
# else the first free port in 8080-8099. Re-running the script keeps the same address.
port_free() { ! ss -ltnH "sport = :$1" | grep -q .; }
if [ -z "${JENKINS_PORT:-}" ]; then
  PREV=$(cat "$JDIR/port" 2>/dev/null || true)
  if [ -n "$PREV" ] && { port_free "$PREV" || [ -n "$(docker ps -q --filter name='^jenkins$' --filter publish="$PREV")" ]; }; then
    JENKINS_PORT=$PREV
  else
    for p in $(seq 8080 8099); do port_free "$p" && { JENKINS_PORT=$p; break; }; done
  fi
fi
[ -n "${JENKINS_PORT:-}" ] || { echo "No free port in 8080-8099. Choose one: JENKINS_PORT=<port> bash $0"; exit 1; }
echo "$JENKINS_PORT" > "$JDIR/port"
[ "$JENKINS_PORT" = 8080 ] || echo "NOTE: port 8080 is in use, so Jenkins will use port $JENKINS_PORT"

echo "==> [1/6] Pre-checks"
for c in docker curl jq ss; do command -v "$c" >/dev/null || fail "'$c' is not installed"; done
docker info >/dev/null 2>&1 || fail "Docker not reachable (docker group active? try: newgrp docker)"
docker compose version >/dev/null 2>&1 || fail "Docker Compose plugin missing (sudo apt-get install docker-compose-plugin)"
DOCKER_GID=$(getent group docker | cut -d: -f3)
[ -n "$DOCKER_GID" ] || fail "No 'docker' group on this machine"
FREE_GB=$(df -Pk "$HOME" /var/lib/docker 2>/dev/null | awk 'NR>1 {print int($4/1048576)}' | sort -n | head -1)
[ "${FREE_GB:-0}" -ge 5 ] || fail "Less than 5 GB free disk (found ${FREE_GB:-0} GB); free some space first"
OTHER=$(docker ps -a --filter name='^jenkins$' --format '{{.Label "com.docker.compose.project"}}')
[ -z "$(docker ps -aq --filter name='^jenkins$')" ] || [ "$OTHER" = jenkins ] \
  || fail "A container named 'jenkins' exists that this script did not create. Remove or rename it first"
echo "docker GID = ${DOCKER_GID}"

echo "==> [2/6] Admin password (generated once, kept on the VM only)"
if [ ! -s "$JDIR/secrets/admin_password" ]; then
  # pipefail off here: head stops after 20 chars and tr exits with SIGPIPE, which is expected
  ( set +o pipefail; LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 20 > "$JDIR/secrets/admin_password" )
fi
[ "$(wc -c < "$JDIR/secrets/admin_password")" -eq 20 ] || { echo "Password generation failed"; exit 1; }
chmod 644 "$JDIR/secrets/admin_password"   # dir is 700 (host-private); 644 lets the jenkins uid read the mounted secret
echo "stored in $JDIR/secrets/admin_password"

echo "==> [3/6] plugins.txt + Configuration as Code"
cat > "$JDIR/plugins.txt" <<'P'
configuration-as-code
workflow-aggregator
pipeline-stage-view
pipeline-graph-view
git
github
github-branch-source
credentials-binding
ssh-agent
docker-workflow
ansible
kubernetes-cli
junit
timestamper
ws-cleanup
build-timeout
matrix-auth
P

cat > "$JDIR/casc/jenkins.yaml" <<'Y'
jenkins:
  systemMessage: "DevOps Lab Jenkins - configured as code (~/jenkins/casc/jenkins.yaml)"
  numExecutors: 2
  mode: NORMAL
  securityRealm:
    local:
      allowsSignup: false
      users:
        - id: "admin"
          name: "Lab Admin"
          password: "${admin_password}"
  authorizationStrategy:
    loggedInUsersCanDoAnything:
      allowAnonymousRead: false
unclassified:
  location:
    url: "http://localhost:${JENKINS_PORT}/"
Y

echo "==> [4/6] Dockerfile + docker-compose.yml + optional Kubernetes helpers"
cat > "$JDIR/Dockerfile" <<'DOCKERFILE'
# Versions checked 2026-12-11: Jenkins LTS 2.580.3 on JDK 25, Maven 3.10.3, kubectl v1.37.4, Ansible latest (pip)
FROM jenkins/jenkins:2.580.3-lts-jdk25
ARG MAVEN_VERSION=3.10.3
ARG KUBECTL_VERSION=v1.37.4
USER root
RUN echo 'Acquire::Retries "5";' > /etc/apt/apt.conf.d/80retries \
 && apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl gnupg python3-venv \
 && install -m 0755 -d /etc/apt/keyrings \
 && curl --retry 5 --retry-all-errors -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc \
 && chmod a+r /etc/apt/keyrings/docker.asc \
 && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo "$VERSION_CODENAME") stable" > /etc/apt/sources.list.d/docker.list \
 && apt-get update \
 && apt-get install -y --no-install-recommends docker-ce-cli docker-buildx-plugin \
 && MURL="https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/${MAVEN_VERSION}/apache-maven-${MAVEN_VERSION}-bin.tar.gz" \
 && curl --retry 5 --retry-all-errors -fsSLo /tmp/maven.tgz "$MURL" \
 && echo "$(curl --retry 5 --retry-all-errors -fsSL "${MURL}.sha512" | cut -d' ' -f1)  /tmp/maven.tgz" | sha512sum -c - \
 && tar -xzf /tmp/maven.tgz -C /opt && ln -s "/opt/apache-maven-${MAVEN_VERSION}" /opt/maven \
 && ln -s /opt/maven/bin/mvn /usr/local/bin/mvn && rm /tmp/maven.tgz \
 && python3 -m venv /opt/ansible && /opt/ansible/bin/pip install --no-cache-dir --retries 10 --timeout 60 ansible \
 && ln -s /opt/ansible/bin/ansible* /usr/local/bin/ \
 && ARCH=$(dpkg --print-architecture) \
 && curl --retry 5 --retry-all-errors -fsSLo /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${ARCH}/kubectl" \
 && chmod 0755 /usr/local/bin/kubectl \
 && rm -rf /var/lib/apt/lists/*
USER jenkins
COPY plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt
DOCKERFILE

cat > "$JDIR/docker-compose.yml" <<COMPOSE
services:
  jenkins:
    build: .
    image: lab-jenkins:lts
    container_name: jenkins
    restart: unless-stopped
    ports:
      - "${JENKINS_PORT}:8080"   # agent port 50000 not published: labs build on the built-in node
    group_add:
      - "${DOCKER_GID}"
    environment:
      JAVA_OPTS: "-Xmx1g -Djenkins.install.runSetupWizard=false"
      CASC_JENKINS_CONFIG: /casc/jenkins.yaml
      KUBECONFIG: /kube/config
      JENKINS_PORT: "${JENKINS_PORT}"   # used by casc/jenkins.yaml for the Jenkins URL
    secrets:
      - admin_password
    mem_limit: 2g
    volumes:
      - jenkins_home:/var/jenkins_home
      - /var/run/docker.sock:/var/run/docker.sock
      - ./casc:/casc:ro
      - ./kube:/kube:ro
secrets:
  admin_password:
    file: ./secrets/admin_password
volumes:
  jenkins_home:
COMPOSE

cat > "$JDIR/k8s-connect.sh" <<'K'
#!/usr/bin/env bash
# Let Jenkins talk to minikube (Jenkins -> Kubernetes). Safe to run again at any time.
set -euo pipefail
trap 'echo "k8s-connect FAILED at line $LINENO: Jenkins is NOT connected. Read the error above, then run this script again."' ERR
cd "$HOME/jenkins"
minikube status >/dev/null 2>&1 || minikube start
minikube update-context >/dev/null   # repairs a stale kubectl context after minikube restarts
kubectl wait --for=condition=Ready node/minikube --timeout=180s
kubectl config view --flatten --minify --context=minikube > kube/config
chmod 644 kube/config
docker network connect minikube jenkins 2>/dev/null || true
if [ "$(docker inspect -f '{{.State.Running}}' jenkins 2>/dev/null)" = true ]; then
  docker exec jenkins kubectl get nodes
else
  echo "Jenkins is stopped. It uses this connection once started: cd ~/jenkins && docker compose start"
fi
echo "Jenkins connected to minikube. Undo with: ~/jenkins/k8s-disconnect.sh"
K
cat > "$JDIR/k8s-disconnect.sh" <<'K'
#!/usr/bin/env bash
# Remove the Jenkins <-> minikube link so Jenkins starts without minikube
docker network disconnect minikube jenkins 2>/dev/null || true
rm -f "$HOME/jenkins/kube/config"
echo "Jenkins disconnected from minikube."
K
chmod +x "$JDIR/k8s-connect.sh" "$JDIR/k8s-disconnect.sh"

echo "==> [5/6] Build (plugins download here) and start Jenkins"
for attempt in 1 2 3; do
  docker compose build && break
  [ "$attempt" = 3 ] && fail "Image build failed 3 times (network?). Check the internet connection, then re-run"
  echo "Build failed (attempt $attempt of 3), retrying in 20 s..."; sleep 20
done
docker compose up -d

echo "Waiting for Jenkins UI..."
for i in $(seq 1 72); do
  [ "$(curl -s -o /dev/null -w '%{http_code}' http://localhost:${JENKINS_PORT}/login)" = 200 ] && break
  sleep 5
done
[ "$(curl -s -o /dev/null -w '%{http_code}' http://localhost:${JENKINS_PORT}/login)" = 200 ] || {
  echo "Jenkins did not answer within 6 minutes. Last log lines:"; docker logs --tail 30 jenkins
  fail "Jenkins did not start. Check the log above (often low memory: free -h), then re-run"; }

PW=$(cat "$JDIR/secrets/admin_password")
echo
echo "==> [6/6] Verification"
docker ps --filter name=jenkins --format 'container: {{.Names}}  {{.Status}}  {{.Ports}}'
echo "--- UI HTTP:        $(curl -s -o /dev/null -w '%{http_code}' http://localhost:${JENKINS_PORT}/login)"
echo "--- admin login:    $(curl -s -u "admin:$PW" http://localhost:${JENKINS_PORT}/whoAmI/api/json | jq -r '.name + " authenticated=" + (.authenticated|tostring)')"
echo "--- jenkins core:   $(curl -s -u "admin:$PW" -I http://localhost:${JENKINS_PORT}/api/json | grep -i '^x-jenkins:' | tr -d '\r')"
echo "--- plugins active: $(curl -s -u "admin:$PW" "http://localhost:${JENKINS_PORT}/pluginManager/api/json?depth=1" | jq '[.plugins[] | select(.active)] | length')"
for p in configuration-as-code workflow-aggregator git docker-workflow ansible kubernetes-cli; do
  v=$(curl -s -u "admin:$PW" "http://localhost:${JENKINS_PORT}/pluginManager/api/json?depth=1" | jq -r --arg p "$p" '.plugins[] | select(.shortName==$p) | .version')
  echo "      plugin $p: ${v:-MISSING}"
done
echo "--- docker from Jenkins:  $(docker exec jenkins docker version --format 'client {{.Client.Version}} / server {{.Server.Version}}')"
echo "--- kubectl (client):     $(docker exec jenkins kubectl version --client | head -1)"
echo "--- maven:   $(docker exec jenkins mvn -v | head -1)"
echo "--- ansible: $(docker exec jenkins ansible --version | head -1)"
echo "--- java:    $(docker exec jenkins java -version 2>&1 | head -1)"
echo "--- minikube: $(s=$(minikube status --format '{{.Host}}' 2>/dev/null | head -1); echo "${s:-Stopped}")  (not needed by Jenkins)"
echo
echo "==> Stopping Jenkins to free CPU/RAM"
docker compose stop
echo
echo "DONE. Jenkins is installed, configured and stopped."
echo "Login:  admin / password in ~/jenkins/secrets/admin_password  (cat it; don't share screenshots of it)"
echo "Start:  cd ~/jenkins && docker compose start    -> http://localhost:${JENKINS_PORT}"
echo "Jenkins address (also saved in ~/jenkins/port): http://localhost:${JENKINS_PORT}"
echo "Stop:   cd ~/jenkins && docker compose stop"
echo "Optional K8s demo: ~/jenkins/k8s-connect.sh   (undo: ~/jenkins/k8s-disconnect.sh)"
