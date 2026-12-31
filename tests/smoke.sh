#!/usr/bin/env bash
# Does the AppImage start on a machine without Nix?  tests/smoke.sh nvim.AppImage
# Has to run in a container: hosts with Nix (the CI runner too) hide failures.
set -euo pipefail
image=$(realpath "$1")
engine=${ENGINE:-docker}

out=$("$engine" run --rm --privileged --user 1000:1000 -e HOME=/tmp \
  -v "$image:/nvim.AppImage:ro" docker.io/library/ubuntu:24.04 sh -c '
    test ! -e /nix/store &&
    /nvim.AppImage --appimage-extract-and-run --headless "+lua io.write(\"nvim-started\")" +qa 2>&1') || true
echo "$out"
case $out in
  *nvim-started*) ;;
  *) echo "smoke test failed" >&2; exit 1 ;;
esac
