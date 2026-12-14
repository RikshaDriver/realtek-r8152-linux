#!/usr/bin/env bash
# Compile r8152.ko against an available kernel build tree.
#
#   ./scripts/build-driver.sh                       # newest usable headers
#   KERNELDIR=/usr/src/linux-headers-6.8.0-45-generic ./scripts/build-driver.sh
#   ./scripts/build-driver.sh CONFIG_CTAP_SHORT=OFF # extra make variables
#
# Used by CI and by the Copilot agent: it is the definition of "the change
# builds". It does not install anything.
#
# exit 0  r8152.ko was produced
# exit 1  the build failed
# exit 2  no kernel build tree found
set -uo pipefail

cd "$(dirname "$0")/.." || exit 2

find_kdir() {
  if [ -n "${KERNELDIR:-}" ]; then printf '%s' "$KERNELDIR"; return; fi
  local running="/lib/modules/$(uname -r)/build"
  [ -d "$running" ] && { printf '%s' "$running"; return; }
  ls -1d /usr/src/linux-headers-* /usr/src/kernels/* 2>/dev/null | sort -V | tail -1
}

KDIR="$(find_kdir)"
if [ -z "$KDIR" ] || [ ! -d "$KDIR" ]; then
  cat >&2 <<'EOF'
error: no kernel build tree found.
Install headers, or point KERNELDIR at one, e.g.
  sudo apt-get install -y build-essential linux-headers-generic bc bison flex libelf-dev libssl-dev
  KERNELDIR=/usr/src/linux-headers-$(uname -r) ./scripts/build-driver.sh
EOF
  exit 2
fi

echo "building r8152.ko against $KDIR"
echo "kernel: $(make -s -C "$KDIR" kernelversion 2>/dev/null || echo unknown)"

if ! make -C "$KDIR" M="$PWD" modules "$@"; then
  echo "error: build failed" >&2
  exit 1
fi

ko="$(ls -1 r8152.ko 2>/dev/null || true)"
[ -n "$ko" ] || { echo "error: build finished but r8152.ko is missing" >&2; exit 1; }
echo "ok: $(du -h r8152.ko | cut -f1) r8152.ko"
modinfo r8152.ko 2>/dev/null | grep -E '^(version|vermagic|name):' || true
