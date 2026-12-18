#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${SCRIPT_DIR}"

IMAGE="${IMAGE:-docker.io/gavinmclean/powerdns-admin}"
TAG="${TAG:-latest}"
PLATFORM="${PLATFORM:-}"
PUSH=true
ALSO_TAG_LATEST=true
NO_CACHE=false
ENGINE="${CONTAINER_ENGINE:-}"

usage() {
  cat <<EOF
Build and push the PowerDNS Admin container image to Docker Hub.

Usage:
  ./build-container.sh [options]

Options:
  -i, --image IMAGE        Target image name (default: ${IMAGE})
  -t, --tag TAG            Image tag to build/push (default: ${TAG})
      --no-latest          When using a custom tag, do not also tag/push :latest
  -p, --platform PLATFORM  Target platform(s), e.g. linux/amd64 or linux/amd64,linux/arm64
      --engine ENGINE      Container engine to use: docker or podman (auto-detected)
      --no-cache           Build without using the layer cache
      --no-push            Build locally without pushing to the registry
  -h, --help               Show this help message

Examples:
  ./build-container.sh
  ./build-container.sh --tag v1.2.0
  ./build-container.sh --platform linux/amd64,linux/arm64
  ./build-container.sh --no-push
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -i|--image)
      IMAGE="$2"
      shift 2
      ;;
    -t|--tag)
      TAG="$2"
      shift 2
      ;;
    --no-latest)
      ALSO_TAG_LATEST=false
      shift
      ;;
    -p|--platform)
      PLATFORM="$2"
      shift 2
      ;;
    --engine)
      ENGINE="$2"
      shift 2
      ;;
    --no-cache)
      NO_CACHE=true
      shift
      ;;
    --no-push)
      PUSH=false
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

# Auto-detect container engine if not explicitly specified
if [[ -z "${ENGINE}" ]]; then
  if command -v docker >/dev/null 2>&1; then
    ENGINE="docker"
  elif command -v podman >/dev/null 2>&1; then
    ENGINE="podman"
  else
    echo "Error: Neither 'docker' nor 'podman' was found in PATH." >&2
    exit 1
  fi
fi

# Read RUBY_VERSION from .ruby-version if present
RUBY_VERSION="4.0.10"
if [[ -f "${SCRIPT_DIR}/.ruby-version" ]]; then
  RUBY_VERSION="$(tr -d '[:space:]' < "${SCRIPT_DIR}/.ruby-version")"
fi

TAGS=("${IMAGE}:${TAG}")
if [[ "${TAG}" != "latest" && "${ALSO_TAG_LATEST}" == "true" ]]; then
  TAGS+=("${IMAGE}:latest")
fi

BUILD_ARGS=(
  --file "${SCRIPT_DIR}/Dockerfile"
  --build-arg "RUBY_VERSION=${RUBY_VERSION}"
)

if [[ "${NO_CACHE}" == "true" ]]; then
  BUILD_ARGS+=(--no-cache)
fi

for full_tag in "${TAGS[@]}"; do
  BUILD_ARGS+=(--tag "${full_tag}")
done

echo "==> Engine:       ${ENGINE}"
echo "==> Ruby version: ${RUBY_VERSION}"
echo "==> Image tags:   ${TAGS[*]}"
if [[ -n "${PLATFORM}" ]]; then
  echo "==> Platform(s):  ${PLATFORM}"
fi

# Multi-platform builds with Docker use buildx
if [[ "${ENGINE}" == "docker" && "${PLATFORM}" == *","* ]]; then
  if [[ "${PUSH}" != "true" ]]; then
    echo "Error: Multi-platform Docker builds require pushing (--no-push is not supported with multiple platforms)." >&2
    exit 1
  fi

  echo "==> Building and pushing multi-platform image with docker buildx..."
  docker buildx build \
    --platform "${PLATFORM}" \
    --push \
    "${BUILD_ARGS[@]}" \
    "${SCRIPT_DIR}"
else
  if [[ -n "${PLATFORM}" ]]; then
    BUILD_ARGS+=(--platform "${PLATFORM}")
  fi

  echo "==> Building image..."
  "${ENGINE}" build "${BUILD_ARGS[@]}" "${SCRIPT_DIR}"

  if [[ "${PUSH}" == "true" ]]; then
    for full_tag in "${TAGS[@]}"; do
      echo "==> Pushing ${full_tag}..."
      "${ENGINE}" push "${full_tag}"
    done
  else
    echo "==> Skipping push (--no-push set)."
  fi
fi

echo "==> Done: ${TAGS[*]}"
