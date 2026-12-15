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
  containerfile=$(printf 'FROM localhost/godot-%s:%s\nRUN pip install zstandard\n' "$p" "$from_tag")
  if [ "$p" == "linux" ]; then
    # The Linux SDK buildroots bundle their own Python (3.11, no pip) and scons,
    # and the build puts the SDK bin/ first in PATH, so install zstandard there too.
    containerfile+=$'\n'"RUN for s in \$GODOT_SDK_LINUX_X86_64 \$GODOT_SDK_LINUX_X86_32 \$GODOT_SDK_LINUX_ARM64 \$GODOT_SDK_LINUX_ARM32; do \\
      sp=\$(\$s/bin/python3 -c 'import sysconfig; print(sysconfig.get_paths()[\"purelib\"])') && \\
      pyver=\$(\$s/bin/python3 -c 'import sys; print(\"%d.%d\" % sys.version_info[:2])') && \\
      pip install --root-user-action=ignore --only-binary=:all: --implementation cp --python-version \$pyver --target \$sp zstandard || exit 1; \\
    done"
  fi
  printf '%s\n' "$containerfile" | "$podman" build -t "godot-$p:${to_tag}" -f - "$ctx"
  "$podman" run --rm "godot-$p:${to_tag}" python3 -c "import zstandard; print('zstandard', zstandard.__version__)"
  if [ "$p" == "linux" ]; then
    "$podman" run --rm "godot-$p:${to_tag}" bash -c 'for s in $GODOT_SDK_LINUX_X86_64 $GODOT_SDK_LINUX_X86_32 $GODOT_SDK_LINUX_ARM64 $GODOT_SDK_LINUX_ARM32; do echo -n "$s: "; $s/bin/python3 -c "import zstandard; print(\"zstandard\", zstandard.__version__)" || exit 1; done'
  fi
done
