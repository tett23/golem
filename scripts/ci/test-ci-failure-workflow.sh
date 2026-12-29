#!/bin/sh
# Tests of the report of the scheduled CI and of the budget workflow
# (root ADR 0706, I1-I4): the workflows .github/workflows/ci-failure.yml and
# .github/workflows/budget.yml, and the comparison report (root ADR 0824),
# read with yq (mikefarah's) as JSON for jq.
#
#   test-ci-failure-workflow.sh [DIR]
#
# DIR is the directory of the workflows, .github/workflows of the repository
# unless given. The invariants are checked on DIR, then each row "the test
# fails" of the boundary table of the ADR is checked on a copy of DIR that
# is changed so: the changed copy must break the invariant. The copies pin
# dotfiles by a commit of 40 hexadecimal digits first, so that each row
# breaks its own invariant alone.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
DIR=${1:-$HERE/../../.github/workflows}
WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT
FAILURES=0
COUNT=0
ok() { COUNT=$((COUNT + 1)); }
ng() {
  COUNT=$((COUNT + 1))
  FAILURES=$((FAILURES + 1))
  printf 'FAIL: %s\n' "$1"
  if [ -s "$WORK/why" ]; then sed 's/^/  /' "$WORK/why"; fi
  return 0
}

if ! yq --version 2>/dev/null | grep -q mikefarah; then
  echo "test-ci-failure-workflow: yq of mikefarah is needed" >&2
  exit 1
fi
command -v jq >/dev/null 2>&1 || { echo "test-ci-failure-workflow: jq is needed" >&2; exit 1; }

# the expression of root ADR 0706, "定期の CI の報告", without its spaces
IF_EXPR="\${{ (github.event.workflow_run.event == 'schedule' || github.event.workflow_run.event == 'workflow_dispatch')
    && github.event.workflow_run.head_branch == 'main'
    && github.event.workflow_run.conclusion != 'cancelled' }}"
squeeze() { tr -d ' \t\n'; }

# all DIR: the workflows of DIR as one JSON array of {file, wf}
all() {
  for f in "$1"/*.yml; do
    yq -o=json '.' "$f" | jq --arg file "$(basename "$f")" '{file: $file, wf: .}' || return 1
  done | jq -s '.'
}

# i1 DIR: the workflows that ci-failure.yml watches are the names of the
# workflows that have on.schedule
i1() {
  all "$1" >"$WORK/all.json" || return 1
  jq -e '
    ([.[] | select(.wf.on | type == "object" and has("schedule")) | .wf.name] | unique) as $scheduled
    | ([.[] | select(.file == "ci-failure.yml") | .wf.on.workflow_run.workflows // [] | .[]] | unique) as $watched
    | if $scheduled == $watched and ($scheduled | length) > 0 then true
      else error("scheduled \($scheduled) but watched \($watched)") end' "$WORK/all.json" >/dev/null 2>"$WORK/why"
}

# i2 DIR: the only job of ci-failure.yml has the permissions actions: read,
# contents: read, issues: write and the if of the ADR, and the workflow
# watches the completed runs
i2() {
  yq -o=json '.' "$1/ci-failure.yml" >"$WORK/cf.json" 2>"$WORK/why" || return 1
  jq -e --arg expr "$(printf '%s' "$IF_EXPR" | squeeze)" '
    (.jobs | keys) as $jobs
    | if $jobs != ["report"] then error("jobs \($jobs)") else . end
    | if .jobs.report.permissions != {actions: "read", contents: "read", issues: "write"}
      then error("permissions \(.jobs.report.permissions)") else . end
    | if (.jobs.report.if | tostring | gsub("[ \t\n]"; "")) != $expr
      then error("if \(.jobs.report.if)") else . end
    | if .on.workflow_run.types != ["completed"] then error("types \(.on.workflow_run.types)") else . end
    | if (.permissions // {}) != {} then error("workflow permissions \(.permissions)") else true end
  ' "$WORK/cf.json" >/dev/null 2>"$WORK/why"
}

# the steps of a job, as JSON lines, from a workflow in JSON: $f and $job
JOB_STEPS='.jobs[$job].steps // [] | .[]'
CHECKOUT='select((.uses // "") | startswith("actions/checkout@"))'

# i3 DIR: the job of ci-failure.yml and the jobs measure and report of
# budget.yml check out tett23/dotfiles once, at a commit of 40 hexadecimal
# digits, with persist-credentials false; the job of ci-failure.yml and the
# report jobs also check out nothing else and run no cabal
i3() {
  yq -o=json '.' "$1/ci-failure.yml" >"$WORK/cf.json" 2>"$WORK/why" || return 1
  yq -o=json '.' "$1/budget.yml" >"$WORK/budget.json" 2>"$WORK/why" || return 1
  yq -o=json '.' "$1/typesetting-comparison.yml" >"$WORK/typesetting.json" 2>"$WORK/why" || return 1
  for spec in cf.json:report:only budget.json:measure:also budget.json:report:only typesetting.json:report:only; do
    file=${spec%%:*} rest=${spec#*:}
    job=${rest%%:*} only=${rest#*:}
    jq -e --arg job "$job" --arg only "$only" "
      if has(\"jobs\") and (.jobs | has(\$job)) then . else error(\"no job \" + \$job) end
      | [$JOB_STEPS | $CHECKOUT] as \$checkouts
      | [\$checkouts[] | select(.with.repository == \"tett23/dotfiles\")] as \$dotfiles
      | if (\$dotfiles | length) != 1 then error(\$job + \": \(\$dotfiles | length) checkouts of dotfiles\") else . end
      | if (\$dotfiles[0].with.ref | tostring | test(\"^[0-9a-f]{40}\$\")) | not
        then error(\$job + \": dotfiles at \(\$dotfiles[0].with.ref)\") else . end
      | if \$checkouts | all(.with[\"persist-credentials\"] == false) | not
        then error(\$job + \": a checkout keeps its credentials\") else . end
      | if \$only == \"only\" and (\$checkouts | length) != 1 then error(\$job + \": checks out more than dotfiles\") else . end
      | if \$only == \"only\" and ([$JOB_STEPS | .run // \"\" | test(\"cabal\")] | any)
        then error(\$job + \": runs cabal\") else true end
    " "$WORK/$file" >/dev/null 2>"$WORK/why" || return 1
  done
}

# i4 DIR: only the three report jobs may write issues. The measure and
# compare jobs get contents: read and do not receive a token in env or run.
i4() {
  all "$1" >"$WORK/all.json" || return 1
  jq -e '
    def has_token($wf; $job):
      ([$wf.env // {}, $job.env // {}, ($job.steps // [] | .[] | .env // {})] | map(tojson)
       + [$job.steps // [] | .[] | .run // ""])
      | any(.[]; test("GH_TOKEN|github\\.token"));
    ([.[] | .file as $file | .wf as $wf | ($wf.jobs // {}) | to_entries[]
      | select((.value.permissions // $wf.permissions // {}) | type == "object" and .issues == "write")
      | "\($file)/\(.key)"] | sort) as $writers
    | if $writers != ["budget.yml/report", "ci-failure.yml/report", "typesetting-comparison.yml/report"]
      then error("issues: write in \($writers)") else . end
    | ([.[] | select(.file == "budget.yml") | .wf][0]) as $b
    | if $b == null or ($b.jobs.measure // null) == null then error("no job measure in budget.yml") else . end
    | $b.jobs.measure as $m
    | if $m.permissions != {contents: "read"} then error("measure has \($m.permissions)") else . end
    | if has_token($b; $m) then error("measure has a token") else . end
    | ([.[] | select(.file == "typesetting-comparison.yml") | .wf][0]) as $t
    | if ($t.on | keys) != ["workflow_dispatch"] or $t.jobs.report.needs != "compare"
      then error("typesetting comparison triggers or job dependency") else . end
    | if $t.permissions != {} or $t.jobs.compare.permissions != {contents: "read"} or
         $t.jobs.report.permissions != {contents: "read", issues: "write"}
      then error("typesetting comparison job permissions") else . end
    | if has_token($t; $t.jobs.compare) then error("compare has a token") else true end
  ' "$WORK/all.json" >/dev/null 2>"$WORK/why"
}

# check NAME INVARIANT DIR: the invariant holds on DIR
check() {
  if "$2" "$3"; then ok; else ng "$1"; fi
}
# breaks NAME INVARIANT DIR: the invariant does not hold on DIR
breaks() {
  if "$2" "$3"; then : >"$WORK/why"; ng "$1"; else ok; fi
}

: >"$WORK/why"
check "root ADR 0706 I1: ci-failure.yml watches every workflow with on.schedule, and only those" i1 "$DIR"
check "root ADR 0706 I2: the one job of ci-failure.yml has the permissions and the if of the ADR" i2 "$DIR"
check "root ADR 0706 I3: dotfiles is checked out once at a commit of 40 hexadecimal digits, without credentials" i3 "$DIR"
check "root ADR 0706 I4: only the three report jobs have issues: write, and measure and compare have no token" i4 "$DIR"

# copy NAME: a copy of DIR in $WORK/NAME, dotfiles pinned by a commit
copy() {
  rm -rf "${WORK:?}/$1"
  mkdir -p "$WORK/$1"
  cp "$DIR"/*.yml "$WORK/$1/"
  for f in ci-failure.yml budget.yml typesetting-comparison.yml; do
    [ -f "$WORK/$1/$f" ] || continue
    yq -i '(.jobs[].steps[] | select(.with.repository == "tett23/dotfiles") | .with.ref) = "0123456789abcdef0123456789abcdef01234567"' "$WORK/$1/$f"
  done
  printf '%s\n' "$WORK/$1"
}

BASE=$(copy base)
check "root ADR 0706 I1: the copy pinned by a commit keeps I1" i1 "$BASE"
check "root ADR 0706 I2: the copy pinned by a commit keeps I2" i2 "$BASE"
check "root ADR 0706 I3: the copy pinned by a commit keeps I3" i3 "$BASE"
check "root ADR 0706 I4: the copy pinned by a commit keeps I4" i4 "$BASE"

# a new scheduled workflow that ci-failure.yml does not watch
D=$(copy new-schedule)
printf 'name: Another nightly\non:\n  schedule:\n    - cron: "1 2 * * *"\npermissions:\n  contents: read\njobs:\n  a:\n    runs-on: ubuntu-24.04\n    steps:\n      - run: "true"\n' >"$D/another.yml"
breaks "root ADR 0706 I1: a scheduled workflow that ci-failure.yml does not watch fails" i1 "$D"
# a watched workflow that has no schedule
D=$(copy no-schedule)
yq -i 'del(.on.schedule)' "$D/race.yml"
breaks "root ADR 0706 I1: a watched workflow without on.schedule fails" i1 "$D"

D=$(copy contents-write)
yq -i '.jobs.report.permissions.contents = "write"' "$D/ci-failure.yml"
breaks "root ADR 0706 I2: contents: write on the job of ci-failure.yml fails" i2 "$D"
D=$(copy no-head-branch)
yq -i ".jobs.report.if = \"\${{ (github.event.workflow_run.event == 'schedule' || github.event.workflow_run.event == 'workflow_dispatch') && github.event.workflow_run.conclusion != 'cancelled' }}\"" "$D/ci-failure.yml"
breaks "root ADR 0706 I2: an if without the condition of head_branch fails" i2 "$D"
D=$(copy two-jobs)
yq -i '.jobs.other = .jobs.report' "$D/ci-failure.yml"
breaks "root ADR 0706 I2: a second job in ci-failure.yml fails" i2 "$D"

for job in ci-failure.yml:report budget.yml:measure budget.yml:report typesetting-comparison.yml:report; do
  f=${job%%:*} j=${job#*:}
  D=$(copy "master-$j-$f")
  yq -i "(.jobs.$j.steps[] | select(.with.repository == \"tett23/dotfiles\") | .with.ref) = \"master\"" "$D/$f"
  breaks "root ADR 0706 I3: dotfiles at master in $f $j fails" i3 "$D"
  D=$(copy "credentials-$j-$f")
  yq -i "(.jobs.$j.steps[] | select(.with.repository == \"tett23/dotfiles\") | .with.persist-credentials) = true" "$D/$f"
  breaks "root ADR 0706 I3: dotfiles with persist-credentials true in $f $j fails" i3 "$D"
done
D=$(copy golem-in-report)
yq -i '.jobs.report.steps = [{"uses": "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1", "with": {"persist-credentials": false}}] + .jobs.report.steps' "$D/budget.yml"
breaks "root ADR 0706 I3: a checkout of golem in the job report of budget.yml fails" i3 "$D"
D=$(copy cabal-in-report)
yq -i '.jobs.report.steps += [{"run": "cabal build all"}]' "$D/ci-failure.yml"
breaks "root ADR 0706 I3: cabal in the job of ci-failure.yml fails" i3 "$D"

D=$(copy token-in-measure)
yq -i '(.jobs.measure.steps[] | select(.run != null and (.run | test("budget-check"))) | .env.GH_TOKEN) = "${{ github.token }}"' "$D/budget.yml"
breaks "root ADR 0706 I4: GH_TOKEN in the job measure of budget.yml fails" i4 "$D"
D=$(copy token-in-measure-run)
yq -i '.jobs.measure.steps += [{"run": "echo ${{ github.token }}"}]' "$D/budget.yml"
breaks "root ADR 0706 I4: github.token in a run of the job measure fails" i4 "$D"
D=$(copy measure-actions-read)
yq -i '.jobs.measure.permissions.actions = "read"' "$D/budget.yml"
breaks "root ADR 0706 I4: actions: read on the job measure fails" i4 "$D"
D=$(copy issues-write-elsewhere)
yq -i '.jobs.collect.permissions.issues = "write"' "$D/budget.yml"
breaks "root ADR 0706 I4: issues: write on the job collect fails" i4 "$D"
D=$(copy token-in-compare)
yq -i '.jobs.compare.env.GH_TOKEN = "${{ github.token }}"' "$D/typesetting-comparison.yml"
breaks "root ADR 0824 I3: the comparison job has no token" i4 "$D"
D=$(copy write-in-compare)
yq -i '.jobs.compare.permissions.issues = "write"' "$D/typesetting-comparison.yml"
breaks "root ADR 0824 I3: the comparison job has no issues permission" i4 "$D"
D=$(copy workflow-issues-write)
yq -i '.permissions = {"issues": "write"}' "$D/race.yml"
breaks "root ADR 0706 I4: issues: write on a whole scheduled workflow fails" i4 "$D"

if [ "$FAILURES" -eq 0 ]; then
  printf 'test-ci-failure-workflow: %s passed\n' "$COUNT"
else
  printf 'test-ci-failure-workflow: %s of %s failed\n' "$FAILURES" "$COUNT"
  exit 1
fi
