#!/bin/sh
set -eu
: "${DOCKER_USER:?}" "${IMAGE_TAG:?}"
push_image() {
    attempt=1
    until docker push "$1"; do
        if [ "$attempt" -ge 3 ]; then
            echo "Upload failed after three attempts for $1" >&2
            return 1
        fi
        delay=$((attempt * 10))
        echo "Retrying $1 in ${delay}s" >&2
        sleep "$delay"
        attempt=$((attempt + 1))
    done
}

for tag in "$IMAGE_TAG" latest; do
    for service in api worker frontend; do
        push_image "$DOCKER_USER/beacon-$service:$tag" || exit 1
    done
done
