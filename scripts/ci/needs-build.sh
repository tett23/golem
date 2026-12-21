#!/bin/sh
# Writes whether the changed paths require a build (root ADR 0681).
# Unknown paths and files the build or tests read require a build.
#
#   needs-build.sh < paths        one path per line
#   bash needs-build.sh --null    NUL-delimited paths from changed-paths.sh
#   needs-build.sh --list         docs read by the build or tests, as
#                                 patterns of the shell (one per line)
set -eu
# BUILD_DOCS holds patterns; they are matched by case, never expanded
set -f

BUILD_DOCS="docs/diagnostics/*.md docs/audits/2026-11-17-diagnostic-cause-audit.md"
case "${1-}" in
  --list)
    printf '%s\n' $BUILD_DOCS
    exit 0
    ;;
  --null)
    read_path() { IFS= read -r -d '' path; }
    ;;
  '')
    read_path() { IFS= read -r path || [ -n "$path" ]; }
    ;;
  *) exit 2 ;;
esac

is_document() {
  for input in $BUILD_DOCS; do
    case "$1" in $input) return 1 ;; esac
  done
  case "$1" in
    docs/adr/*.md | docs/*/adr/*.md | \
    docs/research/*.md | docs/*/research/*.md | \
    docs/audit/*.md | docs/*/audit/*.md | docs/audits/*.md | docs/*/audits/*.md | \
    docs/benchmark/*.md | docs/*/benchmark/*.md | docs/benchmarks/*.md | docs/*/benchmarks/*.md | \
    docs/budgets.md | docs/*/budgets.md | docs/glossary.md | docs/*/glossary.md | \
    docs/roadmap.md | docs/*/roadmap.md | docs/specifications.md | docs/*/specifications.md | \
    docs/ci-timings/*.md | docs/compatibility.md | docs/differences-from-tex-and-indesign.md | \
    docs/golem-emet/grammar.md | docs/heap-measurement.md | docs/lean-dependencies.md | \
    docs/manual-policy.md | docs/markup.md)
      return 0 ;;
    */*) return 1 ;;
    README | README.md | README.*.md | CONTRIBUTING | CONTRIBUTING.md | CONTRIBUTING.*.md)
      return 0 ;;
    *) return 1 ;;
  esac
}

seen=false
build=false
path=
while read_path; do
  [ -n "$path" ] || continue
  seen=true
  if ! is_document "$path"; then build=true; fi
done
if [ "$seen" = false ] || [ -n "$path" ]; then build=true; fi
printf '%s\n' "$build"
