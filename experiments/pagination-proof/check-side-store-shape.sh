#!/bin/sh
# Keep the model's association-store boundary tied to the production call,
# whose three sources are those of BesideDisk.lean's chooseStored.
set -eu
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
source=${1:-$root/modules/golem-typeset/src/Golem/Typeset/Flow/Build.hs}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
grep -F 'import Data.Map.Strict qualified as Map' "$source" >/dev/null
awk '
  /^buildFlowCached stages cacheDir globalKey inp geom fonts images prev assumed = do$/ { body = 1 }
  body && /^  besides <- / { capture = 1 }
  capture && /^  -- 2\./ { exit }
  capture { sub(/--.*/, ""); print }
' "$source" | tr -d '[:space:]' >"$tmp/observed"
cat <<'EXPECTED' | tr -d '[:space:]' >"$tmp/expected"
besides <- Map.fromList . concat <$> mapper (\(i, pf) -> maybe (maybe (composeBeside fe widths unitAt i pf) pure (reusedBesideDisk i)) pure (reusedBeside i)) jobs
EXPECTED
diff -u "$tmp/expected" "$tmp/observed"
