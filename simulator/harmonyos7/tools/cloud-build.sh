#!/usr/bin/env bash
# Offline simulation project; no auto-installation, signing, or device connection.
set -euo pipefail
cd "$(dirname "$0")/.."
action="${1:-doctor}"
if [[ $# -gt 1 || ( "$action" != doctor && "$action" != build ) ]]; then
  printf '%s\n' 'Usage: tools/cloud-build.sh [doctor|build]' >&2
  exit 2
fi
if [[ -n "${DEVECO_CLI:-}" ]]; then
  cli="$(cd "$DEVECO_CLI" && pwd)"
  export PATH="$cli/bin:$cli/hvigor/bin:$cli/ohpm/bin:$cli/tool/node/bin:$cli/sdk/default/openharmony/toolchains:$PATH"
  export DEVECO_SDK_HOME="${DEVECO_SDK_HOME:-$cli/sdk}"
fi
echo "architecture: $(uname -m)"
if [[ -r /dev/kvm && -w /dev/kvm ]]; then echo 'KVM: device node accessible'; else echo 'KVM: device node not accessible'; fi
for t in java javac node ohpm hvigorw hdc emulator; do
  printf '%-9s %s\n' "$t:" "$(command -v "$t" || echo missing)"
done
if [[ "$action" == doctor ]]; then exit 0; fi
for t in java javac node ohpm hvigorw; do
  if ! command -v "$t" >/dev/null; then echo "Build prerequisite missing: $t" >&2; exit 3; fi
done
java -version
hvigorw -v
ohpm install --all
hvigorw assembleHap --mode module -p product=default -p module=entry@default -p buildMode=debug --no-daemon
find entry/build/default/outputs/default -maxdepth 1 -name '*.hap' -type f -exec sha256sum '{}' ';'
