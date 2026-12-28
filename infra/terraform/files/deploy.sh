#!/usr/bin/env bash
# Despliega una imagen de ECR y vuelve a la anterior si no queda sana.
# Uso: deploy.sh <sha-xxxxxxxxxxxx | sha256:digest>
set -euo pipefail

cd /opt/gotenberg
source ./deploy.conf
exec 9>/var/lock/gotenberg-deploy.lock
flock -n 9 || { echo "Ya hay un despliegue en curso"; exit 1; }

ref() { case "$1" in sha256:*) echo "$ECR_REGISTRY/$ECR_REPOSITORY@$1" ;; *) echo "$ECR_REGISTRY/$ECR_REPOSITORY:$1" ;; esac; }
start() { GOTENBERG_IMAGE="$(ref "$1")" docker compose up -d gotenberg; }
healthy() {
  for _ in $(seq 1 30); do
    curl -fsS -m 5 http://localhost:3000/health >/dev/null 2>&1 && return 0
    sleep 3
  done
  return 1
}

NEW="$1"
PREVIOUS="$(cat current-image 2>/dev/null || true)"

export GOTENBERG_API_BASIC_AUTH_USERNAME="$BASIC_AUTH_USERNAME"
GOTENBERG_API_BASIC_AUTH_PASSWORD="$(aws secretsmanager get-secret-value --region "$AWS_REGION" \
  --secret-id "$SECRET_NAME" --query SecretString --output text)"
export GOTENBERG_API_BASIC_AUTH_PASSWORD

aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_REGISTRY" >/dev/null
docker pull --quiet "$(ref "$NEW")" >/dev/null

if start "$NEW" && healthy; then
  echo "$NEW" > current-image
  docker image prune -af --filter "until=720h" >/dev/null || true
  echo "Desplegada: $NEW"
  exit 0
fi

echo "La imagen $NEW no quedó sana"
docker compose logs --tail 40 gotenberg || true
if [ -n "$PREVIOUS" ]; then
  echo "Volviendo a $PREVIOUS"
  start "$PREVIOUS" && healthy && echo "Rollback correcto" || echo "El rollback también falló"
fi
exit 1
