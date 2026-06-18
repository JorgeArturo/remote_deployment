#!/usr/bin/env bash
set -euo pipefail

# Usage: ./deploy_app.sh [TAG] [CLUSTER]
# Builds backend/frontend images, loads them into a local k8s cluster (kind/minikube/k3d/microk8s/Docker Desktop)
# and applies k8s manifests (runs envsubst on k8s/*.yaml to replace ${DOCKER_REPO} and ${TAG}).

TAG=${1:-latest}
CLUSTER=${2:-}
DOCKER_REPO=${DOCKER_REPO:-}

# Compose image names (if DOCKER_REPO empty, use local names)
if [ -n "$DOCKER_REPO" ]; then
  IMAGE_BACKEND="${DOCKER_REPO}/backend:${TAG}"
  IMAGE_FRONTEND="${DOCKER_REPO}/frontend:${TAG}"
else
  IMAGE_BACKEND="backend:${TAG}"
  IMAGE_FRONTEND="frontend:${TAG}"
fi

echo "TAG=$TAG"
echo "Images: $IMAGE_BACKEND , $IMAGE_FRONTEND"

# 1) Build images
echo "Building backend..."
docker build -t "$IMAGE_BACKEND" ./backend

echo "Building frontend..."
docker build -t "$IMAGE_FRONTEND" ./frontend

# 2) Load images into cluster runtime
# Try kind
if command -v kind >/dev/null 2>&1 && kind get clusters | sed -n '1p' >/dev/null 2>&1; then
  echo "Detected kind"
  if [ -n "$CLUSTER" ]; then
    kind load docker-image "$IMAGE_BACKEND" --name "$CLUSTER"
    kind load docker-image "$IMAGE_FRONTEND" --name "$CLUSTER"
  else
    kind load docker-image "$IMAGE_BACKEND"
    kind load docker-image "$IMAGE_FRONTEND"
  fi

# Try minikube
elif command -v minikube >/dev/null 2>&1 && minikube status >/dev/null 2>&1; then
  echo "Detected minikube"
  minikube image load "$IMAGE_BACKEND"
  minikube image load "$IMAGE_FRONTEND"

# Try k3d
elif command -v k3d >/dev/null 2>&1 && k3d cluster list >/dev/null 2>&1; then
  echo "Detected k3d"
  if [ -n "$CLUSTER" ]; then
    k3d image import "$IMAGE_BACKEND" -c "$CLUSTER"
    k3d image import "$IMAGE_FRONTEND" -c "$CLUSTER"
  else
    k3d image import "$IMAGE_BACKEND"
    k3d image import "$IMAGE_FRONTEND"
  fi

# Try microk8s
elif command -v microk8s >/dev/null 2>&1 || command -v microk8s.kubectl >/dev/null 2>&1; then
  echo "Detected microk8s"
  TMPDIR=$(mktemp -d)
  docker save "$IMAGE_BACKEND" -o "$TMPDIR/backend.tar"
  docker save "$IMAGE_FRONTEND" -o "$TMPDIR/frontend.tar"
  microk8s ctr image import "$TMPDIR/backend.tar"
  microk8s ctr image import "$TMPDIR/frontend.tar"
  rm -rf "$TMPDIR"

# Fallback: assume Docker Desktop or shared docker daemon
else
  echo "No special loader detected — assuming cluster shares Docker daemon (Docker Desktop) or images already available"
fi

# 3) Render k8s manifests with envsubst and apply
export TAG
export DOCKER_REPO
TMPDIR=$(mktemp -d)
for f in k8s/*.yaml; do
  if [ -f "$f" ]; then
    envsubst < "$f" > "$TMPDIR/$(basename "$f")"
  fi
done

echo "Applying manifests..."
kubectl apply -f "$TMPDIR"

# Cleanup
rm -rf "$TMPDIR"

echo "Deployment complete. Check pods: kubectl get pods -o wide"
