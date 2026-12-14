#!/bin/sh
# Tests of scripts/ci/cache-usage.sh (root ADR 0706, I7): with
# GOLEM_CACHE_USAGE, the last line of stdout is the active_caches_size_in_bytes
# of that file, and gh is not called; without it, the value is read with gh.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
FAILURES=0
COUNT=0
ok() { COUNT=$((COUNT + 1)); }
ng() {
  COUNT=$((COUNT + 1))
  FAILURES=$((FAILURES + 1))
  printf 'FAIL: %s\n' "$1"
  if [ -s "$WORK/out" ]; then sed 's/^/  stdout: /' "$WORK/out"; fi
  if [ -s "$WORK/err" ]; then sed 's/^/  stderr: /' "$WORK/err"; fi
  return 0
}

# a gh that fails and leaves a mark when it is called
mkdir -p "$WORK/nogh" "$WORK/gh"
cat >"$WORK/nogh/gh" <<FAKE
#!/bin/sh
echo "\$*" >>"$WORK/gh-called"
exit 97
FAKE
# a gh that answers the API of the cache usage with 12345
cat >"$WORK/gh/gh" <<FAKE
#!/bin/sh
echo "\$*" >>"$WORK/gh-args"
case "\$*" in
  *actions/cache/usage*) echo 12345 ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$WORK/nogh/gh" "$WORK/gh/gh"

# usage FAKE [FILE]: runs cache-usage.sh with the gh of FAKE first on the
# PATH, and GOLEM_CACHE_USAGE set to FILE when given
usage() {
  CODE=0
  if [ $# -ge 2 ]; then
    env PATH="$WORK/$1:$PATH" GOLEM_CACHE_USAGE="$2" sh "$HERE/cache-usage.sh" >"$WORK/out" 2>"$WORK/err" || CODE=$?
  else
    env -u GOLEM_CACHE_USAGE PATH="$WORK/$1:$PATH" sh "$HERE/cache-usage.sh" >"$WORK/out" 2>"$WORK/err" || CODE=$?
  fi
}

for n in 0 9999999999; do
  rm -f "$WORK/gh-called"
  printf '{"total_count": 3, "active_caches_size_in_bytes": %s, "active_caches_count": 3}\n' "$n" >"$WORK/usage-$n.json"
  usage nogh "$WORK/usage-$n.json"
  if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "$n" ] && [ ! -e "$WORK/gh-called" ]; then ok; else
    ng "root ADR 0706 I7: GOLEM_CACHE_USAGE of $n gives $n on the last line without gh"
  fi
done

rm -f "$WORK/gh-called"
printf '{"total_count": 0}\n' >"$WORK/usage-none.json"
usage nogh "$WORK/usage-none.json"
if [ "$CODE" != 0 ] && [ ! -e "$WORK/gh-called" ]; then ok; else
  ng "root ADR 0706 I7: a file without active_caches_size_in_bytes fails without gh"
fi

rm -f "$WORK/gh-called"
usage nogh "$WORK/no-such-file.json"
if [ "$CODE" != 0 ] && [ ! -e "$WORK/gh-called" ]; then ok; else
  ng "root ADR 0706 I7: a missing file fails without gh"
fi

usage gh
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = 12345 ] && grep -qF 'repos/tett23/golem/actions/cache/usage' "$WORK/gh-args"; then ok; else
  ng "root ADR 0706 I7: without GOLEM_CACHE_USAGE the value is read with gh"
fi

usage gh ""
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = 12345 ]; then ok; else
  ng "root ADR 0706 I7: an empty GOLEM_CACHE_USAGE reads the value with gh"
fi

if [ "$FAILURES" -eq 0 ]; then
  printf 'test-cache-usage: %s passed\n' "$COUNT"
else
  printf 'test-cache-usage: %s of %s failed\n' "$FAILURES" "$COUNT"
  exit 1
fi
