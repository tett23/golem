#!/bin/sh
# The result of the jobs of ci.yml, for the job ci, which is the one check of
# ci.yml that the protection of main requires
# (docs/adr/0021-docs-workflow-and-ci-gate.md).
#
#   gate.sh < needs.json    the needs context (toJSON(needs)) of the job ci
#   gate.sh --names         the jobs that the job ci needs
#
# Required jobs must succeed. Jobs in BUILD_JOBS may be skipped if changes
# succeeded and gave the explicit build=false result (root ADR 0681), and
# scripts-macos also if it gave the explicit scripts=false (root ADR 0817).
# Add new jobs here and to the needs of ci. The optional caches and
# cache-dist jobs are in neither list (docs/adr/0228).
set -eu
BUILD_JOBS="build build-outputs native-deps latex-import-wasm determinism visual release-scripts scripts-macos format plugins editors editors-lsp verapdf wasm wasm-compare parser-fmt-proofs parser-fmt-manuscripts sample-papers line-breaking-proof manuscript-conversion-proof emet emet-sources"
NAMES="changes scripts-linux $BUILD_JOBS"
if [ "${1-}" = --names ]; then
  printf '%s\n' $NAMES
  exit 0
fi
command -v jq >/dev/null 2>&1 || { echo "gate.sh needs jq" >&2; exit 1; }
BAD=$(jq -rs --arg names "$NAMES" --arg build_jobs "$BUILD_JOBS" '
  if length != 1 or (.[0] | type) != "object" then
    error("the needs context is not a JSON object")
  else .[0] end
  | . as $needs
  | ($needs.changes.result == "success" and $needs.changes.outputs.build == "false") as $docs_only
  | ($needs.changes.result == "success" and $needs.changes.outputs.scripts == "false") as $no_scripts
  | ($build_jobs | split(" ")) as $skippable
  | ($names | split(" "))[] as $job
  | ($needs[$job].result // "missing") as $result
  | if $result == "success" then empty
    elif $result == "skipped" and $docs_only and ($skippable | index($job)) != null then empty
    elif $result == "skipped" and $no_scripts and $job == "scripts-macos" then empty
    else "gate: \($job): \($result)"
    end
') || exit 1
if [ -n "$BAD" ]; then
  printf '%s\n' "$BAD" >&2
  exit 1
fi
