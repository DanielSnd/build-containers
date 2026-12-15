#!/usr/bin/env bash
# Builds only the macOS build image, godot-osx:<godot branch>-<base distro>, which
# godot-build-scripts uses for `build.sh -b macos`. Needs files/Xcode_16.4.xip (from
# https://developer.apple.com/download/more/ with an Apple ID). Extracting the SDK and building
# osxcross and Apple's clang takes a few hours; later runs reuse the extracted SDK.
#
# Usage: ./build_macos.sh 4.8 f43

set -e
set -o pipefail

basedir=$(cd "$(dirname "$0")"; pwd)
source "$basedir/setup.sh"

if [ -z "$1" ] || [ -z "$2" ]; then
  echo "Usage: $0 <godot branch> <base distro>   (e.g. $0 4.8 f43, matching IMAGE_VERSION in godot-build-scripts)"
  exit 1
fi

img_version=$1-$2
files_root="$basedir/files"
# Keep in step with Dockerfile.osx (ENV OSX_SDK).
XCODE_SDK=16.4
OSX_SDK=15.5

cd "$basedir"
mkdir -p logs

podman_build() {
  "$podman" build \
    --build-arg img_version=${img_version} \
    -v "${files_root}":/root/files:z \
    -t godot-"$1:${img_version}" \
    -f Dockerfile."$1" . \
    2>&1 | tee logs/"$1".log
}

if ! "$podman" image exists godot-fedora:${img_version}; then
  echo "Building the base image godot-fedora:${img_version}..."
  "$podman" build -t godot-fedora:${img_version} -f Dockerfile.base . 2>&1 | tee logs/base.log
fi

if [ ! -e "${files_root}/MacOSX${OSX_SDK}.sdk.tar.xz" ]; then
  if [ ! -r "${files_root}/Xcode_${XCODE_SDK}.xip" ]; then
    echo "Error: files/Xcode_${XCODE_SDK}.xip is required for macOS, but was not found or couldn't be read."
    echo "It can be downloaded from https://developer.apple.com/download/more/ with an Apple ID."
    exit 1
  fi
  echo "Extracting the macOS SDK from Xcode ${XCODE_SDK}. This will take a while."
  podman_build xcode
  # Only the macOS SDK: the iOS, tvOS and visionOS ones are for Dockerfile.appleembedded.
  "$podman" run --rm \
    -v "${files_root}":/root/files:z \
    -e XCODE_SDKV="${XCODE_SDK}" \
    -e OSX_SDKV="${OSX_SDK}" \
    -e EXTRACT_MACOS=1 \
    -e EXTRACT_IOS=0 -e EXTRACT_IOS_SIM=0 \
    -e EXTRACT_TVOS=0 -e EXTRACT_TVOS_SIM=0 \
    -e EXTRACT_VISIONOS=0 -e EXTRACT_VISIONOS_SIM=0 \
    godot-xcode:${img_version} \
    2>&1 | tee logs/xcode_packer.log
fi

podman_build osx
echo "Done: godot-osx:${img_version}. Build macOS with: godot-build-scripts/build.sh -b macos ..."
