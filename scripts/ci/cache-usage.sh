#!/bin/sh
# The bytes of the active caches of Actions of tett23/golem, the measure of
# the budget "Actions のキャッシュの合計" of the list of budgets (docs/adr/0228
# I5), on the last line of stdout.
#
#   cache-usage.sh
#
# With GOLEM_CACHE_USAGE set and not empty, the value is the
# active_caches_size_in_bytes of that file, a response of the API
# repos/tett23/golem/actions/cache/usage that a job with a token wrote
# beforehand, and gh is not called; the job of budget.yml that measures has
# no token (root ADR 0706). Without it, the value is read with gh.
set -eu
if [ -n "${GOLEM_CACHE_USAGE:-}" ]; then
  [ -f "$GOLEM_CACHE_USAGE" ] || { echo "cache-usage: no file $GOLEM_CACHE_USAGE" >&2; exit 1; }
  jq -er '.active_caches_size_in_bytes | if type == "number" then . else error("not a number") end' "$GOLEM_CACHE_USAGE"
else
  gh api repos/tett23/golem/actions/cache/usage --jq '.active_caches_size_in_bytes'
fi
