# hardened.sh CWASM WASM MANUSCRIPT: the host ./host, signed ad hoc with the Hardened Runtime and each entitlement
set -u
D=$(mktemp -d "${TMPDIR:-/tmp}/h.XXXXXX") || exit 1; csrutil status || true
for k in none allow-jit allow-unsigned-executable-memory; do
  cp host "$D/h"
  if [ $k = none ]; then codesign -f -s - -o runtime "$D/h"
  else
    printf '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>com.apple.security.cs.%s</key><true/></dict></plist>' $k > "$D/e.plist"
    codesign -f -s - -o runtime --entitlements "$D/e.plist" "$D/h"
  fi
  codesign -dv "$D/h" 2>&1 | grep flags
  r=0; "$D/h" run f "$1" "$3" "$D/o" > "$D/log" 2>&1 || r=$?; echo "$k: the cwasm mapped from its file: exit $r: $(tail -1 "$D/log")"
  r=0; MEM=1 "$D/h" run f "$1" "$3" "$D/o" > "$D/log" 2>&1 || r=$?; echo "$k: the cwasm from memory: exit $r: $(tail -1 "$D/log")"
  r=0; MEM=1 "$D/h" run f "$2" "$3" "$D/o" > "$D/log" 2>&1 || r=$?; echo "$k: the wasm compiled in the process: exit $r: $(tail -1 "$D/log")"
done
exit 0
