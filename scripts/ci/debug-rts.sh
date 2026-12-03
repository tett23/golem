#!/bin/sh
# The test suites under the watchdog of golem-test-support, linked with the
# debug RTS in the nightly workflow debug-rts-nightly.yml (root ADR 0520,
# root ADR 0523). With the cabal flag debug-rts of their packages, the
# watchdog writes every Haskell thread with printAllThreads of the debug
# RTS before it aborts, and the test-suite sections of these suites alone
# are linked with -debug; the libraries and the executables, golem among
# them, are not. The pull requests never build with the flag.
#
#   debug-rts.sh suites          the targets of cabal, PACKAGE:test:SUITE,
#                                one per line
#   debug-rts.sh config          the lines of cabal.project.local that turn
#                                on the flag of the packages of the suites
#   debug-rts.sh stanzas CABAL...  the components whose ghc-options have
#                                -debug, COMPONENT|CONDITIONS, one per line:
#                                a common section is replaced by the
#                                sections that import it, and CONDITIONS
#                                are those of the if lines around -debug,
#                                joined by " && "
#   debug-rts.sh way PROGRAM     the RTS way of a Haskell program, from
#                                PROGRAM +RTS --info -RTS
#   debug-rts.sh check GOLEM SUITE...  fails unless GOLEM is linked without
#                                the debug RTS and every SUITE with it
#                                (root ADR 0523 I1, I2)
set -eu
usage() { echo "usage: debug-rts.sh suites|config|stanzas CABAL...|way PROGRAM|check GOLEM SUITE..." >&2; exit 2; }
[ $# -ge 1 ] || usage
export LC_ALL=C

# the eight suites that call watchTests (root ADR 0523), and the suite of
# golem-test-support that checks root ADR 0520 I1 on the threaded runtime
suites() {
  cat <<'EOF'
golem-cli:test:golem-cli-test
golem-driver:test:golem-driver-cli-test
golem-driver:test:golem-driver-output-test
golem-driver:test:golem-driver-page-test
golem-driver:test:golem-driver-parallel-test
golem-driver:test:golem-driver-pdf-test
golem-emet:test:golem-emet-test
golem-test-support:test:golem-test-support-debug-rts-test
golem-test-support:test:golem-test-support-test
EOF
}

way() {
  # the line ("RTS way", "rts_thr_debug") of +RTS --info
  "$1" +RTS --info -RTS 2>/dev/null | sed -n 's/^ *,* *("RTS way", *"\([^"]*\)").*/\1/p'
}

case "$1" in
  suites)
    [ $# -eq 1 ] || usage
    suites
    ;;
  config)
    [ $# -eq 1 ] || usage
    echo '-- written by scripts/ci/debug-rts.sh (root ADR 0523)'
    suites | sed 's/:.*//' | sort -u | while read -r p; do
      printf 'package %s\n  flags: +debug-rts\n' "$p"
    done
    ;;
  stanzas)
    shift
    [ $# -ge 1 ] || usage
    for f in "$@"; do
      [ -f "$f" ] || { echo "debug-rts.sh: no file $f" >&2; exit 1; }
      awk '
        function indent(s) { match(s, /^ */); return RLENGTH }
        /^[ \t]*(--|$)/ { next }
        /^[A-Za-z]/ {
          kind = tolower($1); name = $2
          stanza = (name == "" ? kind : kind " " name)
          if (kind == "common") commons[name] = 1
          else if (kind ~ /^(library|executable|foreign-library|test-suite|benchmark)$/) order[++n] = stanza
          depth = 0
          next
        }
        {
          i = indent($0)
          while (depth > 0 && ind[depth] >= i) depth--
          line = $0; sub(/^ */, "", line)
          if (tolower(line) ~ /^if /) { ind[++depth] = i; c[depth] = substr(line, 4); next }
          if (tolower(line) ~ /^else$/) { ind[++depth] = i; c[depth] = "!(" c[depth + 1] ")"; next }
          if (tolower(line) ~ /^import:/) { sub(/^[^:]*:[ ]*/, "", line); imports[stanza] = imports[stanza] " " line; next }
          if (tolower(line) ~ /^ghc-options:/ && line ~ /(^|[ :"])-debug([ "]|$)/) {
            cond = ""
            for (k = 1; k <= depth; k++) cond = cond (k > 1 ? " && " : "") c[k]
            debug[stanza] = debug[stanza] "\n" cond
          }
        }
        END {
          for (j = 1; j <= n; j++) {
            s = order[j]; all = debug[s]
            m = split(imports[s], im, /[ ,]+/)
            for (k = 1; k <= m; k++) if (im[k] != "") all = all debug["common " im[k]]
            l = split(all, cs, "\n")
            for (k = 2; k <= l; k++) print s "|" cs[k]
          }
        }
      ' "$f"
    done
    ;;
  way)
    [ $# -eq 2 ] || usage
    w=$(way "$2")
    [ -n "$w" ] || { echo "debug-rts.sh: no RTS way in $2 +RTS --info" >&2; exit 1; }
    echo "$w"
    ;;
  check)
    [ $# -ge 3 ] || usage
    shift
    status=0
    golem=$1
    shift
    w=$(way "$golem")
    case "$w" in
      '') echo "debug-rts.sh: no RTS way in $golem +RTS --info" >&2; status=1 ;;
      *debug*) echo "root ADR 0523 I1: $golem is linked with the debug RTS ($w)" >&2; status=1 ;;
      *) echo "$golem: $w" ;;
    esac
    for s in "$@"; do
      w=$(way "$s")
      case "$w" in
        '') echo "debug-rts.sh: no RTS way in $s +RTS --info" >&2; status=1 ;;
        *_debug) echo "$s: $w" ;;
        *) echo "root ADR 0523 I2: $s is not linked with the debug RTS ($w)" >&2; status=1 ;;
      esac
    done
    exit "$status"
    ;;
  *) usage ;;
esac
