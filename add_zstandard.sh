#!/usr/bin/env bash
# Adds the Python `zstandard` module (needed by Godot 4.8+ on Python < 3.14)
# on top of existing images, without rebuilding the toolchains.
# Usage: ./add_zstandard.sh [from_tag] [to_tag]   (default: 4.7-f43 -> 4.8-f43)
set -e

basedir=$(cd $(dirname "$0"); pwd)
source $basedir/setup.sh

from_tag=${1:-4.7-f43}
to_tag=${2:-4.8-f43}

ctx=$(mktemp -d)
trap 'rmdir "$ctx"' EXIT

for p in linux windows web android; do
  if ! "$podman" image exists "godot-$p:${from_tag}"; then
    echo "Skipping $p: godot-$p:${from_tag} not found."
    continue
  fi
  echo "Building godot-$p:${to_tag} from godot-$p:${from_tag}..."
  printf 'FROM localhost/godot-%s:%s\nRUN pip install zstandard\n' "$p" "$from_tag" \
    | "$podman" build -t "godot-$p:${to_tag}" -f - "$ctx"
  "$podman" run --rm "godot-$p:${to_tag}" python3 -c "import zstandard; print('zstandard', zstandard.__version__)"
done
