#!/usr/bin/env bash
set -euo pipefail

APP_NAME="${APP_NAME:-sample-cicd-app}"
AWS_REGION="${AWS_REGION:-us-east-1}"
ECR_REPO_URI="${ECR_REPO_URI:-}"
IMAGE_TAG="${IMAGE_TAG:-latest}"
HOST_PORT="${HOST_PORT:-80}"
APP_PORT="${APP_PORT:-3000}"
CONTAINER_NAME="${CONTAINER_NAME:-${APP_NAME}-prod}"

if [[ -z "${ECR_REPO_URI}" ]]; then
  echo "ERROR: ECR_REPO_URI is required"
  exit 1
fi

FULL_IMAGE="${ECR_REPO_URI}:${IMAGE_TAG}"

echo "deploying ${FULL_IMAGE} -> port ${HOST_PORT}"

# ecr login
aws ecr get-login-password --region "${AWS_REGION}" | \
  docker login --username AWS --password-stdin "${ECR_REPO_URI}"

docker pull "${FULL_IMAGE}"

# stop old container if running
if docker ps -q --filter "name=${CONTAINER_NAME}" | grep -q .; then
  echo "stopping existing container..."
  docker stop --time=30 "${CONTAINER_NAME}"
  docker rm "${CONTAINER_NAME}"
fi

docker run \
  --detach \
  --name "${CONTAINER_NAME}" \
  --restart unless-stopped \
  --publish "${HOST_PORT}:${APP_PORT}" \
  --env NODE_ENV=production \
  --env APP_VERSION="${IMAGE_TAG}" \
  --log-driver json-file \
  --log-opt max-size=50m \
  --log-opt max-file=3 \
  --memory="256m" \
  --cpus="0.5" \
  "${FULL_IMAGE}"

# wait for app to come up
MAX_RETRIES=10
for i in $(seq 1 ${MAX_RETRIES}); do
  HTTP_STATUS=$(curl -s -o /dev/null -w "%{http_code}" "http://localhost:${HOST_PORT}/health" 2>/dev/null || echo "000")

  if [[ "${HTTP_STATUS}" == "200" ]]; then
    echo "app is healthy (attempt ${i})"
    break
  fi

  echo "attempt ${i}/${MAX_RETRIES}: got ${HTTP_STATUS}, retrying..."
  sleep 3

  if [[ "${i}" == "${MAX_RETRIES}" ]]; then
    echo "health check failed after ${MAX_RETRIES} attempts"
    docker logs --tail=50 "${CONTAINER_NAME}"
    exit 1
  fi
done

echo "deployment complete"
echo "url: http://localhost:${HOST_PORT}"

docker image prune -f --filter "dangling=true" || true
