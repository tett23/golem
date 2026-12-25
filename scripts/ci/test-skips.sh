#!/bin/sh
# The number of skipped tests in the latest completed run of ci.yml on main
# that did not skip build (root ADR 0735), on the last line of stdout.
#
#   test-skips.sh [--collect FILE] [--help]
#
# With GOLEM_CI_SKIPS_FILE set and not empty (and without --collect), the
# value is read from the last line of that file without calling gh; the
# measure job of budget.yml has no token (root ADR 0706, root ADR 0735).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)

usage() {
  echo "usage: test-skips.sh [--collect FILE] [--help]"
}

COLLECT=
while [ $# -gt 0 ]; do
  case "$1" in
    --help)
      [ $# -eq 1 ] || { usage >&2; exit 2; }
      usage
      exit 0
      ;;
    --collect)
      [ $# -eq 2 ] && [ -n "$2" ] || { usage >&2; exit 2; }
      COLLECT=$2
      shift 2
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
done

if [ -z "$COLLECT" ] && [ -n "${GOLEM_CI_SKIPS_FILE:-}" ]; then
  [ -f "$GOLEM_CI_SKIPS_FILE" ] || { echo "test-skips: no file $GOLEM_CI_SKIPS_FILE" >&2; exit 1; }
  val=$(awk 'END { print }' "$GOLEM_CI_SKIPS_FILE" | tr -d '\r')
  case "$val" in
    ''|*[!0-9]*)
      echo "test-skips: invalid skip count in $GOLEM_CI_SKIPS_FILE" >&2
      exit 1
      ;;
  esac
  printf '%s\n' "$val"
  exit 0
fi

command -v gh >/dev/null 2>&1 || { echo "test-skips: gh is needed" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "test-skips: jq is needed" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/test-skips.XXXXXX")
trap 'rm -rf "${TMP:?}"' EXIT

REPO=${GH_REPO:-tett23/golem}
LIST=$(gh run list --repo "$REPO" --workflow ci.yml --branch main --status completed --limit 50 --json databaseId --jq '.[].databaseId')

found_run=
for run in $LIST; do
  sh "$HERE/github-api-read.sh" --paginate "repos/$REPO/actions/runs/$run/jobs?per_page=100" |
    jq -s '{jobs: [.[].jobs[]]}' >"$TMP/jobs.json"
  if ! jq -e '([.jobs[] | select(.name | startswith("build ("))] | length > 0) and ([.jobs[] | select(.name | startswith("build (")) | .conclusion != "skipped"] | any)' "$TMP/jobs.json" >/dev/null; then
    continue
  fi
  if jq -e '[.jobs[] | select(((.name | startswith("build (") or startswith("build-outputs (")) and .conclusion != "skipped") or .name == "scripts-linux" or .name == "scripts-macos") | select(.conclusion == "failure" or .conclusion == "cancelled")] | length > 0' "$TMP/jobs.json" >/dev/null; then
    echo "test-skips: skipping run $run (target job failed or cancelled)" >&2
    continue
  fi
  found_run=$run
  break
done

[ -n "$found_run" ] || { echo "test-skips: no completed ci.yml run on main that ran build found" >&2; exit 1; }

total=0

for job_id in $(jq -r '.jobs[] | select((.name | startswith("build (") or startswith("build-outputs (")) and .conclusion != "skipped") | .id' "$TMP/jobs.json"); do
  n=$(sh "$HERE/github-api-read.sh" --allow-escape-sequences "repos/$REPO/actions/jobs/$job_id/logs" | awk '
    {
      sub(/\r$/, "")
      sub(/^\357\273\277/, "")
      sub(/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)?Z /, "")
    }
    /^[0-9]+ tests skipped:/ {
      sum += $1 + 0
    }
    END { print sum + 0 }
  ')
  total=$((total + n))
done

for job_id in $(jq -r '.jobs[] | select((.name == "scripts-linux" or .name == "scripts-macos") and .conclusion != "skipped") | .id' "$TMP/jobs.json"); do
  n=$(sh "$HERE/github-api-read.sh" --allow-escape-sequences "repos/$REPO/actions/jobs/$job_id/logs" | awk '
    function flush() {
      if (has_summary) {
        sum += summary_skips
      } else {
        sum += line_skips
      }
      has_summary = 0
      summary_skips = 0
      line_skips = 0
    }
    {
      sub(/\r$/, "")
      sub(/^\357\273\277/, "")
      sub(/^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9](\.[0-9]+)?Z /, "")
    }
    /^==> / {
      flush()
      next
    }
    /^[0-9]+ tests, [0-9]+ failures, [0-9]+ skipped([[:space:]]|$)/ {
      has_summary = 1
      summary_skips += $5 + 0
      next
    }
    /^(skip: |SKIP )/ {
      line_skips += 1
    }
    END {
      flush()
      print sum + 0
    }
  ')
  total=$((total + n))
done

if [ -n "$COLLECT" ]; then
  mkdir -p "$(dirname "$COLLECT")"
  printf '%s\n' "$total" >"$COLLECT"
else
  printf '%s\n' "$total"
fi
