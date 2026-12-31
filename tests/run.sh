#!/usr/bin/env bash
# Behaviour tests against a built nvim:  tests/run.sh [path/to/nvim] [scenario...]
set -euo pipefail
nvim=$(realpath "${1:-result/bin/nvim}")
shift || true
scenarios=("${@:-clean user debug presets presets-reopen}")
read -ra scenarios <<<"${scenarios[*]}"
spec=$(realpath "$(dirname "$0")/spec.lua")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
rc=0

# tools a developer's host is likely to provide itself
tools="gcc g++ cc c++ as ld make cmake ctest just bear lldb dlv go gofmt python3 node npm git fish tar gzip unzip curl"

stub() { printf '#!/bin/sh\nexit 0\n' >"$1" && chmod +x "$1"; }

for s in "${scenarios[@]}"; do
  d=$tmp/${s%-reopen} # "-reopen": second start in the same directories
  mkdir -p "$d"/{home,bin,work,data/nvim/site/parser}
  path=$PATH
  case $s in
    clean)
      for t in $tools; do stub "$d/bin/$t"; done
      path=$d/bin:$PATH
      ;;
    user)
      stub "$d/bin/p4"
      path=$d/bin:$PATH
      mkdir -p "$d/data/nvim/site/queries/mine" "$d/config/nvim/lua/plugins"
      echo 'vim.g.user_plugin_loaded = true return {}' >"$d/config/nvim/lua/plugins/mine.lua"
      echo '{"extras":["lazyvim.plugins.extras.coding.nvim-cmp"],"version":8}' >"$d/config/nvim/lazyvim.json"
      echo '{"version":3,"configurePresets":[{"name":"a","cmakeExecutable":"${sourceDir}/my-cmake"}]}' >"$d/work/CMakePresets.json"
      touch "$d/work/CMakeLists.txt"
      ;;
    presets)
      cat >"$d/work/CMakeLists.txt" <<'END'
cmake_minimum_required(VERSION 3.20)
project(t CXX)
add_executable(t main.cpp)
END
      printf '#ifdef IS_DEBUG\nint a = in_debug;\n#else\nint a = in_release;\n#endif\nint main() {}\n' >"$d/work/main.cpp"
      cat >"$d/work/CMakePresets.json" <<'END'
{"version":3,"configurePresets":[
 {"name":"debug","binaryDir":"${sourceDir}/build/debug","cacheVariables":{"CMAKE_CXX_FLAGS":"-DIS_DEBUG"}},
 {"name":"release","binaryDir":"${sourceDir}/build/release"}]}
END
      ;;
  esac
  (
    cd "$d/work"
    env -u P4CLIENT HOME="$d/home" PATH="$path" \
      XDG_CONFIG_HOME="$d/config" XDG_DATA_HOME="$d/data" XDG_STATE_HOME="$d/state" XDG_CACHE_HOME="$d/cache" \
      LD_LIBRARY_PATH=/host/lib HOST_LD_LIBRARY_PATH=/host/lib \
      HOST_BIN="$d/bin" HOST_TOOLS="$tools" SCENARIO="$s" \
      timeout 180 "$nvim" --headless -c "luafile $spec" -c "cq!"
  ) || rc=1
  echo
done
exit $rc
