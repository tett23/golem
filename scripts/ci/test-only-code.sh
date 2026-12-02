#!/bin/sh
# Checks that the libraries hold no code that only the tests use (root ADR
# 0495): every public name of a package is used by the product (I1), and no
# library has a module named Internal nor a module that only gathers the
# names of other modules for the tests (I5).
#
#   test-only-code.sh [--report] [ROOT]
#
# The packages are ROOT/modules/*/*.cabal, but golem-test-support and
# golem-doc-gen, which only the tests use. The product of a package is the
# Haskell files under the hs-source-dirs of its library and of its
# executables (those of every branch of a flag), not of its test suites
# nor benchmarks.
#
# I1. The public names of a package are the names in the export lists of
# the exposed-modules of its library: a name, an operator, the type or class
# before (..), and the names inside T(a, B); module M re-exports are not
# names of the package, nor is a name that no module of the package
# defines (a module of the package name may re-export the names of another
# package; root ADR 0495 leaves it as it is). A module without an export list exports the names
# of its top-level type signatures and declarations. A public name is used
# when it is a word of the product of the package or of a package that
# depends on it through the build-depends of libraries and executables (the
# reverse closure). These are not uses: the module header with its export
# list, imports, comments, strings, characters and pragmas, fixity
# declarations, the name before :: (its type signature, a field, a method),
# the constructors that a data declaration declares, and the body of the
# top-level declaration of the name itself (from its first line at column 0
# to the next line at column 0 of another name), so that a recursive call
# is not a use. A word is a name, so that a function of the same name in a
# package that may use this one counts as a use (root ADR 0495, test
# design).
#
# I5. A module of a library is wrong when its name is Internal or ends in
# .Internal, or when it is exposed, declares nothing (no line at column 0
# but the header, imports, comments and pragmas) and no product of the
# package nor of the packages that depend on it imports it.
#
# The list ROOT/scripts/ci/test-only-code-allow.tsv (root ADR 0502) takes
# out of the I1 findings the pairs of a file and a name that an accepted ADR
# makes public. A row has three tab-separated columns: the file and the
# name as the finding writes them, and the ADRs that decide it (paths from
# ROOT, separated by commas); empty lines and lines that begin with # are
# skipped, and a missing list is an empty one. A row is wrong when it has
# not three columns, when one of its ADRs is not a file, or when the check
# does not find its pair (the name is used, or the file or the name is
# gone): each wrong row goes to stderr as test-only-code: LIST:LINE: ROW,
# and the exit code is 1, with --report too.
#
# Each finding is a line FILE: NAME (I1) or FILE: module MODULE (I5), sorted.
# With --report the lines go to stdout and the exit code is 0 unless a row
# of the list is wrong; without it they go to stderr and the exit code is 1
# when there is one.
# Exit code 2: the repository cannot be read.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
REPORT=0
if [ "${1:-}" = --report ]; then
  REPORT=1
  shift
fi
ROOT=${1:-$HERE/../..}
ROOT=$(cd "$ROOT" && pwd) || exit 2
WORK=$(mktemp -d "${TMPDIR:-/tmp}/test-only-code.XXXXXX")
trap 'rm -rf "${WORK:?}"' EXIT

ls "$ROOT"/modules/*/*.cabal >/dev/null 2>&1 || {
  printf 'test-only-code: no modules/*/*.cabal under %s\n' "$ROOT" >&2
  exit 2
}

# the packages: pkg.tsv "PKG DIR", dep.tsv "PKG DEP" (the build-depends of
# libraries and executables), dir.tsv "PKG SRCDIR" (relative to ROOT), mod.tsv
# "PKG MODULE LIBDIR..." (the exposed modules and the directories of the
# library)
for c in "$ROOT"/modules/*/*.cabal; do
  d=${c%/*}
  d=${d#"$ROOT"/}
  LC_ALL=C awk -v dir="$d" -v work="$WORK" '
    function flush() {
      if (field == "build-depends" && keep) {
        n = split(value, a, ",")
        for (i = 1; i <= n; i++) {
          w = a[i]; sub(/^[ \t]+/, "", w); sub(/[ \t<>=^].*$/, "", w)
          if (w != "" && w != pkg) deps[w] = 1
        }
      } else if (field == "hs-source-dirs" && keep) {
        n = split(value, a, /[ \t,]+/)
        for (i = 1; i <= n; i++) if (a[i] != "") {
          srcs[a[i]] = 1
          if (stanza == "library") libsrcs[a[i]] = 1
        }
      } else if (field == "exposed-modules" && stanza == "library") {
        n = split(value, a, /[ \t,]+/)
        for (i = 1; i <= n; i++) if (a[i] != "") mods[a[i]] = 1
      }
      field = ""; value = ""
    }
    {
      line = $0; sub(/--.*$/, "", line)
      if (line ~ /^[ \t]*$/) next
      if (line ~ /^[^ \t]/) {
        flush()
        low = tolower(line)
        if (low ~ /^name:/) { pkg = line; sub(/^[^:]*:[ \t]*/, "", pkg); sub(/[ \t]+$/, "", pkg); next }
        if (low ~ /^library([ \t]|$)/) { stanza = "library"; keep = 1; next }
        if (low ~ /^executable[ \t]/) { stanza = "executable"; keep = 1; next }
        if (low ~ /^[a-z-]+[ \t:]/ && low !~ /^[a-z-]+:/) { stanza = "other"; keep = 0; next }
        stanza = "top"; keep = 0
        next
      }
      if (match(line, /^[ \t]+[A-Za-z-]+:/)) {
        flush()
        field = tolower(substr(line, 1, RLENGTH - 1)); sub(/^[ \t]+/, "", field)
        value = substr(line, RLENGTH + 1)
        next
      }
      if (line ~ /^[ \t]+(if|else)([ \t(]|$)/) { flush(); next }
      value = value " " line
    }
    END {
      flush()
      if (pkg == "golem-test-support" || pkg == "golem-doc-gen") exit
      printf "%s %s\n", pkg, dir >> (work "/pkg.tsv")
      for (k in deps) printf "%s %s\n", pkg, k >> (work "/dep.tsv")
      for (k in srcs) printf "%s %s/%s\n", pkg, dir, k >> (work "/dir.tsv")
      libs = ""
      for (k in libsrcs) libs = libs " " dir "/" k
      for (k in mods) printf "%s %s%s\n", pkg, k, libs >> (work "/mod.tsv")
    }
  ' "$c"
done
touch "$WORK/dep.tsv" "$WORK/dir.tsv" "$WORK/mod.tsv"

# users.tsv "PKG USER": the package itself and the packages that depend on
# it through any number of build-depends
LC_ALL=C awk '
  FNR == NR { pkgs[$1] = 1; next }
  { dep[$1, $2] = 1 }
  END {
    for (p in pkgs) for (q in pkgs) if (p == q) reach[q, p] = 1
    for (k in dep) { split(k, a, SUBSEP); if (a[2] in pkgs) reach[a[1], a[2]] = 1 }
    do {
      changed = 0
      for (k in reach) {
        split(k, a, SUBSEP)
        for (m in pkgs) if (((a[2], m) in reach) && !((a[1], m) in reach)) { reach[a[1], m] = 1; changed = 1 }
      }
    } while (changed)
    for (k in reach) { split(k, a, SUBSEP); print a[2], a[1] }
  }
' "$WORK/pkg.tsv" "$WORK/dep.tsv" | LC_ALL=C sort -u >"$WORK/users.tsv"

# the lexer: block comments (which may span lines and nest), line comments,
# strings and characters are taken out, pragmas are dropped, as
# scripts/ci/unsafe-io.sh does
LEX='
  function lex(s,   out, a, b, k, n, c, m, len, nc, pc) {
    out = ""
    while (s != "") {
      if (depth > 0) {
        a = index(s, "{-"); b = index(s, "-}")
        if (a == 0 && b == 0) break
        if (a > 0 && (b == 0 || a < b)) { depth++; s = substr(s, a + 2) }
        else { depth--; s = substr(s, b + 2) }
        continue
      }
      if (instr) {
        n = length(s); k = 1
        while (k <= n) {
          c = substr(s, k, 1)
          if (c == "\\") k += 2
          else if (c == "\"") break
          else k++
        }
        if (k > n) { instr = (k == n + 2); if (!instr) out = out "\"\""; break }
        instr = 0; out = out "\"\""; s = substr(s, k + 1)
        continue
      }
      m = match(s, special)
      if (m == 0) { out = out s; break }
      out = out substr(s, 1, m - 1); s = substr(s, m)
      c = substr(s, 1, 1)
      pc = substr(out, length(out), 1)
      if (c == "{") {
        if (substr(s, 1, 3) == "{-#") {
          k = index(s, "#-}")
          if (k == 0) { depth++; s = substr(s, 4) } else s = substr(s, k + 3)
        } else if (substr(s, 1, 2) == "{-") { depth++; s = substr(s, 3) }
        else { out = out "{"; s = substr(s, 2) }
      } else if (c == "-") {
        match(s, /^-+/); len = RLENGTH
        nc = substr(s, len + 1, 1)
        if (len >= 2 && (pc == "" || index(symbols, pc) == 0) && (nc == "" || index(symbols, nc) == 0)) break
        out = out substr(s, 1, len); s = substr(s, len + 1)
      } else if (c == "\"") {
        instr = 1; s = substr(s, 2)
      } else if (pc ~ ident) {
        out = out q; s = substr(s, 2)
      } else if (substr(s, 2, 1) == "\\" && (k = index(substr(s, 4), q)) > 0) {
        out = out " "; s = substr(s, k + 4)
      } else if (substr(s, 2, 1) != "" && substr(s, 3, 1) == q) {
        out = out " "; s = substr(s, 4)
      } else {
        out = out " "; s = substr(s, 2)
      }
    }
    return out
  }
  BEGIN {
    q = "\047"
    ident = "[A-Za-z0-9_" q "]"
    special = "[-{\"" q "]"
    symbols = "!#$%&*+./<=>?@\\^|~:-"
    opchars = "[-!#$%&*+./<=>?@\\\\^|~:]"
  }
'

# uses.tsv "PKG WORD": the words of the product of each package
while read -r pkg sdir; do
  [ -d "$ROOT/$sdir" ] || continue
  find "$ROOT/$sdir" -name '*.hs' | LC_ALL=C sort | while read -r f; do
    LC_ALL=C awk -v pkg="$pkg" -v defs="$WORK/defs.tsv" "$LEX"'
      # words W: prints the words of W but EXCL
      function words(w, excl,   t) {
        while (match(w, "[A-Za-z_]" ident "*|" opchars "+")) {
          t = substr(w, RSTART, RLENGTH)
          if (RSTART > 1 && substr(w, RSTART - 1, 1) ~ /[0-9]/ && t ~ /^[A-Za-z_]/) t = ""
          if (t != "" && t != excl) print pkg, t
          w = substr(w, RSTART + RLENGTH)
        }
      }
      {
        code = lex($0)
        if (header) { if (code ~ /(^|[^A-Za-z0-9_])where([ \t]|$)/) header = 0; next }
        if (code ~ /^module([ \t]|$)/) {
          if (code !~ /(^|[^A-Za-z0-9_])where([ \t]|$)/) header = 1
          next
        }
        if (code ~ /^[^ \t]/) {
          inimport = 0; indata = 0
          if (code ~ /^import([ \t]|$)/) { inimport = 1; next }
          if (code ~ /^infix[lr]?[ \t]/) { current = ""; skip = 1; next }
          skip = 0
          current = ""
          if (code ~ /^(data|newtype)([ \t]|$)/) indata = 1
          if (code ~ /^(data|newtype|type|class)([ \t]|$)/) {
            h = code
            if (match(h, /=>/)) h = substr(h, RSTART + 2)
            else sub(/^[a-z]+[ \t]+/, "", h)
            sub(/^[ \t]*(family|instance)[ \t]+/, "", h)
            sub(/^[ \t(]+/, "", h)
            if (match(h, "^[A-Z]" ident "*")) current = substr(h, 1, RLENGTH)
          } else if (code ~ /^pattern[ \t]/) {
            h = code; sub(/^pattern[ \t]+/, "", h)
            if (match(h, "^[A-Z]" ident "*")) current = substr(h, 1, RLENGTH)
          } else if (code ~ /^foreign[ \t]/) {
            if (match(code, "[a-z_]" ident "*[ \t]*::")) { current = substr(code, RSTART, RLENGTH); sub(/[ \t]*::$/, "", current) }
          } else if (code ~ /^\(/) {
            if (match(code, "^\\(" opchars "+\\)")) current = substr(code, 2, RLENGTH - 2)
          } else if (match(code, "^[a-z_]" ident "*")) {
            current = substr(code, 1, RLENGTH)
            rest = substr(code, RLENGTH + 1)
            # an operator defined infix: x <+> y = ...
            if (current !~ /^(instance|deriving|default|where)$/ && match(rest, "^[ \t]+" opchars "+[ \t]")) {
              op = substr(rest, RSTART, RLENGTH); gsub(/[ \t]/, "", op)
              if (op !~ /^(=|\||::|->|<-|@|~|=>|\\)$/) current = op
            }
            if (current ~ /^(instance|deriving|default|where)$/) current = ""
          }
        } else if (inimport || skip) next
        if (current != "") print pkg, current >> defs
        line = code
        # the names before :: (signatures, fields, methods, GADT constructors)
        while (match(line, "(^|[{,(])[ \t]*[A-Za-z_]" ident "*([ \t]*,[ \t]*[A-Za-z_]" ident "*)*[ \t]*::")) {
          pre = substr(line, 1, RSTART - 1); mid = substr(line, RSTART, RLENGTH); post = substr(line, RSTART + RLENGTH)
          dm = mid
          while (match(dm, "[A-Za-z_]" ident "*")) { print pkg, substr(dm, RSTART, RLENGTH) >> defs; dm = substr(dm, RSTART + RLENGTH) }
          gsub(/[A-Za-z_][A-Za-z0-9_\047]*/, " ", mid)
          line = pre mid post
        }
        # the operators before :: at column 0: (<+>) :: ...
        if (match(line, "^\\(" opchars "+\\)[ \t]*::")) {
          dm = substr(line, 2, RLENGTH); sub(/\).*$/, "", dm); print pkg, dm >> defs
          line = substr(line, RLENGTH + 1)
        }
        # the constructors that a data declaration declares
        if (indata) {
          while (match(line, "(^|[=|])[ \t]*(forall[^.]*\\.)?[ \t]*[A-Z]" ident "*")) {
            pre = substr(line, 1, RSTART - 1); mid = substr(line, RSTART, RLENGTH); post = substr(line, RSTART + RLENGTH)
            if (match(mid, "[A-Z]" ident "*$")) print pkg, substr(mid, RSTART, RLENGTH) >> defs
            sub(/[A-Z][A-Za-z0-9_\047]*$/, "_", mid)
            line = pre mid post
          }
        }
        words(line, current)
      }
    ' "$f"
  done
done <"$WORK/dir.tsv" | LC_ALL=C sort -u >"$WORK/uses.tsv"

# exports.tsv "PKG FILE NAME" and modules.tsv "PKG FILE MODULE DECLARES"
while read -r pkg mod libs; do
  rel=$(printf '%s' "$mod" | tr . /).hs
  file=
  for l in $libs; do
    if [ -f "$ROOT/$l/$rel" ]; then
      file=$l/$rel
      break
    fi
  done
  [ -n "$file" ] || continue
  LC_ALL=C awk -v pkg="$pkg" -v file="$file" -v mod="$mod" "$LEX"'
    function entry(e,   n, inner, a, i, t) {
      gsub(/^[ \t]+|[ \t]+$/, "", e)
      if (e == "" || e ~ /^module[ \t]/) return
      sub(/^(type|pattern)[ \t]+/, "", e)
      inner = ""
      if (match(e, /\(.*\)$/) && e !~ /^\(/) { inner = substr(e, RSTART + 1, RLENGTH - 2); e = substr(e, 1, RSTART - 1) }
      gsub(/^[ \t(]+|[ \t)]+$/, "", e)
      if (e != "") print pkg, file, e
      if (inner != "" && inner !~ /\.\./) {
        n = split(inner, a, ",")
        for (i = 1; i <= n; i++) { t = a[i]; gsub(/^[ \t(]+|[ \t)]+$/, "", t); sub(/^(type|pattern)[ \t]+/, "", t); if (t != "") print pkg, file, t }
      }
    }
    {
      code = lex($0)
      if (!done) {
        head = head " " code
        if (head ~ /(^|[^A-Za-z0-9_])module[ \t]/ && head ~ /[^A-Za-z0-9_]where([ \t]|$)/) {
          done = 1
          h = head
          sub(/^.*module[ \t]+[A-Za-z0-9_.]+[ \t]*/, "", h)
          if (h ~ /^\(/) {
            explicit = 1
            h = substr(h, 2); depth2 = 0; e = ""
            n = length(h)
            for (i = 1; i <= n; i++) {
              c = substr(h, i, 1)
              if (c == "(") depth2++
              else if (c == ")") { if (depth2 == 0) break; depth2-- }
              if (c == "," && depth2 == 0) { entry(e); e = "" } else e = e c
            }
            entry(e)
          }
        }
        next
      }
      if (code ~ /^[^ \t]/ && code !~ /^import([ \t]|$)/) declares = 1
      if (!explicit) {
        if (match(code, "^[a-z_]" ident "*([ \t]*,[ \t]*[a-z_]" ident "*)*[ \t]*::")) {
          s = substr(code, 1, RLENGTH); sub(/::$/, "", s); n = split(s, a, /[ \t,]+/)
          for (i = 1; i <= n; i++) if (a[i] != "") print pkg, file, a[i]
        } else if (match(code, "^(data|newtype|type|class)[ \t]+")) {
          s = substr(code, RLENGTH + 1)
          if (match(s, /=>/)) s = substr(s, RSTART + 2)
          sub(/^[ \t(]+/, "", s)
          if (match(s, "^[A-Z]" ident "*")) print pkg, file, substr(s, 1, RLENGTH)
        }
      }
    }
    END { printf "%s %s %s %d\n", pkg, file, mod, declares > "/dev/stderr" }
  ' "$ROOT/$file" 2>>"$WORK/modules.tsv"
done <"$WORK/mod.tsv" | LC_ALL=C sort -u >"$WORK/exports.tsv"

# imports.tsv "PKG MODULE": the modules that the product of each package
# imports
while read -r pkg sdir; do
  [ -d "$ROOT/$sdir" ] || continue
  find "$ROOT/$sdir" -name '*.hs' -exec awk -v pkg="$pkg" '
    /^import[ \t]/ { s = $0; sub(/^import[ \t]+/, "", s); sub(/^(safe|qualified|\{-#[^#]*#-\})[ \t]+/, "", s); sub(/^"[^"]*"[ \t]+/, "", s); sub(/[ \t(].*$/, "", s); print pkg, s }
  ' {} +
done <"$WORK/dir.tsv" | LC_ALL=C sort -u >"$WORK/imports.tsv"

# an exported name that the package does not define is a re-export of
# another package: it is a name of that package, not of this one
touch "$WORK/defs.tsv"
LC_ALL=C awk '
  FILENAME ~ /users\.tsv$/ { users[$1] = users[$1] " " $2; next }
  FILENAME ~ /uses\.tsv$/ { used[$1, $2] = 1; next }
  FILENAME ~ /defs\.tsv$/ { defined[$1, $2] = 1; next }
  FILENAME ~ /imports\.tsv$/ { imported[$1, $2] = 1; next }
  FILENAME ~ /exports\.tsv$/ {
    if (!(($1, $3) in defined)) next
    n = split(users[$1], u, " "); ok = 0
    for (i = 1; i <= n; i++) if ((u[i], $3) in used) { ok = 1; break }
    if (!ok) print $2 ": " $3
    next
  }
  FILENAME ~ /modules\.tsv$/ {
    m = $3
    if (m == "Internal" || m ~ /\.Internal$/) { print $2 ": module " m; next }
    if ($4 == 0) {
      n = split(users[$1], u, " "); ok = 0
      for (i = 1; i <= n; i++) if ((u[i], m) in imported) { ok = 1; break }
      if (!ok) print $2 ": module " m
    }
  }
' "$WORK/users.tsv" "$WORK/uses.tsv" "$WORK/defs.tsv" "$WORK/imports.tsv" "$WORK/exports.tsv" "$WORK/modules.tsv" |
  LC_ALL=C sort -u >"$WORK/found"

# the list of root ADR 0502: rows.tsv "LINE<tab>FILE: NAME", adrs.tsv
# "LINE<tab>ADR" and bad "LINE" (a row that has not three columns, names an
# ADR that is not there, or names a pair that the check does not report)
LIST=scripts/ci/test-only-code-allow.tsv
: >"$WORK/rows.tsv"
: >"$WORK/adrs.tsv"
: >"$WORK/bad"
if [ -f "$ROOT/$LIST" ]; then
  LC_ALL=C awk -F '\t' -v work="$WORK" '
    /^[ \t]*$/ || /^#/ { next }
    NF != 3 { print FNR >> (work "/bad"); next }
    {
      print FNR "\t" $1 ": " $2 >> (work "/rows.tsv")
      n = split($3, a, ",")
      for (i = 1; i <= n; i++) print FNR "\t" a[i] >> (work "/adrs.tsv")
    }
  ' "$ROOT/$LIST"
fi
TAB=$(printf '\t')
while IFS=$TAB read -r n adr; do
  if [ -z "$adr" ] || [ ! -f "$ROOT/$adr" ]; then printf '%s\n' "$n"; fi
done <"$WORK/adrs.tsv" >>"$WORK/bad"
# the I1 lines of the listed pairs leave the report
LC_ALL=C awk -v bad="$WORK/bad" '
  FILENAME ~ /rows\.tsv$/ {
    t = index($0, "\t"); k = substr($0, t + 1)
    row[k] = row[k] " " substr($0, 1, t - 1)
    next
  }
  $0 !~ /: module [^ ]+$/ && ($0 in row) { seen[$0] = 1; next }
  { print }
  END {
    for (k in row) if (!(k in seen)) {
      n = split(row[k], a, " ")
      for (i = 1; i <= n; i++) print a[i] >> bad
    }
  }
' "$WORK/rows.tsv" "$WORK/found" >"$WORK/report"

if [ "$REPORT" = 1 ]; then
  cat "$WORK/report"
else
  sed 's/^/test-only-code: /' "$WORK/report" >&2
fi
if [ -s "$WORK/bad" ]; then
  LC_ALL=C sort -n -u "$WORK/bad" | LC_ALL=C awk -v list="$LIST" '
    FNR == NR { wrong[$1] = 1; next }
    FNR in wrong { printf "test-only-code: %s:%d: %s\n", list, FNR, $0 }
  ' - "$ROOT/$LIST" >&2
  exit 1
fi
if [ "$REPORT" = 0 ] && [ -s "$WORK/report" ]; then
  exit 1
fi
exit 0
