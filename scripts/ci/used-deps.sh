#!/bin/sh
# Checks that every golem-* package that a component (library, executable,
# test-suite, benchmark) of a package under modules/ declares in its
# build-depends is imported by a file of the sources of that component
# (root ADR 0493).
#
#   used-deps.sh [ROOT]
#
# The declarations of a component are its own and those of the common
# stanzas it imports (and they import), under any conditional: the fields
# of every branch of an if count. Its sources are every Haskell file (.hs)
# under its hs-source-dirs, those of every branch included (src-plugins of
# a flag), or under the directory of the .cabal file when it has none. The
# modules of a package are the exposed-modules of its library (the one
# without a name), under any conditional.
# A declared package is used when one of the sources has an import of one
# of its modules: a line that starts with import, then (after safe,
# qualified, a package name in quotes and pragmas) the name of the module;
# the name of the module may be on a later line. Comments are not read:
# an import inside {- -} (nested ones too) does not count. The names of
# modules are compared whole, so Golem.DocGen is not a module of golem-doc.
# The import lines are read as they are: one under #if of CPP counts
# whether the branch is on or off.
# The cabal files are read as werror.sh reads them (the names of sections
# and fields in any case, and a field on the lines indented under its
# name), with its own code, so that the checks stay apart
# (docs/adr/0069-lint-scripts-bypassed-by-plain-rewrites.md).
#
# Exit code 0: every declaration is used.
# Exit code 1: some are not; each component and package is one line on
# stderr.
# Exit code 2: the packages cannot be read (no .cabal file under
# ROOT/modules, a .cabal file without a name, an import of a common stanza
# that the file does not have, a hs-source-dirs that is not a directory, a
# declared golem-* package that is not under ROOT/modules).
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=${1:-$HERE/../..}
export LC_ALL=C

cannot() {
  printf 'used-deps: %s\n' "$*" >&2
  exit 2
}

WORK=$(mktemp -d)
trap 'rm -rf "${WORK:?}"' EXIT

# the awk program that reads a cabal file. It writes
#   N PACKAGE                      the name of the package
#   M MODULE                       a module of its library
#   D COMPONENT<TAB>PACKAGE        a golem-* package that a component declares
#   S COMPONENT<TAB>DIR            a source directory of a component
#   E MESSAGE                      the file cannot be read
READ='
  function close_field(   v, n, w, i, p) {
    if (field == "" || scope == "") { field = ""; value = ""; return }
    v = value
    if (field == "build-depends") {
      n = split(v, w, ",")
      for (i = 1; i <= n; i++) {
        p = w[i]; sub(/^[ \t]+/, "", p); sub(/[^A-Za-z0-9:-].*$/, "", p); sub(/:.*$/, "", p)
        if (p ~ /^golem-/) deps[scope] = deps[scope] " " p
      }
    } else if (field == "hs-source-dirs") {
      gsub(/[",]/, " ", v); dirs[scope] = dirs[scope] " " v; hasdirs[scope] = 1
    } else if (field == "import") {
      gsub(/[ \t,]+/, " ", v); imports[scope] = imports[scope] " " v
    } else if (field == "exposed-modules" && scope == "library") {
      gsub(/,/, " ", v); n = split(v, w, " ")
      for (i = 1; i <= n; i++) print "M " w[i]
    }
    field = ""; value = ""
  }
  /^[ \t]*--/ || /^[ \t]*$/ { next }
  /^[^ \t]/ {
    close_field()
    scope = ""
    if (match($0, /^[A-Za-z][A-Za-z0-9_-]*[ \t]*:/)) {
      if (tolower($1) ~ /^name:?$/) { v = substr($0, RLENGTH + 1); gsub(/[ \t]/, "", v); name = v }
      next
    }
    kind = tolower($1)
    if (kind == "common") { scope = "common " $2; known[scope] = 1 }
    else if (kind ~ /^(library|executable|test-suite|benchmark|foreign-library)$/) {
      scope = kind; if (NF > 1) scope = scope " " $2
      order[++n] = scope
    }
    next
  }
  {
    match($0, /^[ \t]*/); indent = RLENGTH
    if (field != "" && indent > field_indent) { value = value " " substr($0, indent + 1); next }
    close_field()
    if (match($0, /^[ \t]+[A-Za-z][A-Za-z0-9_-]*[ \t]*:/)) {
      f = substr($0, indent + 1, RLENGTH - indent); sub(/[ \t]*:$/, "", f)
      field = tolower(f); field_indent = indent
      value = substr($0, RLENGTH + 1)
    }
  }
  END {
    close_field()
    if (name == "") { print "E no name"; exit }
    print "N " name
    for (i = 1; i <= n; i++) {
      c = order[i]
      # the common stanzas that c imports, and those they import
      split("", seen); queue[1] = c; seen[c] = 1; q = 1; k = 1
      while (q <= k) {
        s = queue[q++]
        m = split(imports[s], names, " ")
        for (j = 1; j <= m; j++) {
          t = "common " names[j]
          if (!(t in known)) { print "E no common stanza " names[j]; exit }
          if (!(t in seen)) { seen[t] = 1; queue[++k] = t }
        }
      }
      d = 0
      for (j = 1; j <= k; j++) {
        s = queue[j]
        m = split(deps[s], names, " ")
        for (l = 1; l <= m; l++) print "D " c "\t" names[l]
        m = split(dirs[s], names, " ")
        for (l = 1; l <= m; l++) { print "S " c "\t" names[l]; d = 1 }
      }
      if (!d) print "S " c "\t."
    }
  }
'

# the names of the modules that the Haskell files import, one per line.
# Comments in {- -} (nested) and after -- are dropped, and so are the
# strings, so that "{-" in one does not start a comment.
IMPORTS='
  function strip(line,   out, i, ch, two) {
    if (depth == 0 && index(line, "{-") == 0 && index(line, "\"") == 0 && index(line, "--") == 0) return line
    if (depth > 0 && index(line, "{-") == 0 && index(line, "-}") == 0) return ""
    out = ""
    i = 1
    while (i <= length(line)) {
      ch = substr(line, i, 1); two = substr(line, i, 2)
      if (depth > 0) {
        if (two == "{-") { depth++; i += 2 }
        else if (two == "-}") { depth--; i += 2 }
        else i++
      } else if (two == "{-") { depth = 1; i += 2 }
      else if (two == "--" && substr(line, i) ~ /^--+([^!#$%&*+.\/<=>?@\\^|~:]|$)/) break
      else if (ch == "\"") {
        i++
        while (i <= length(line) && substr(line, i, 1) != "\"") { if (substr(line, i, 1) == "\\") i++; i++ }
        i++; out = out " "
      } else { out = out ch; i++ }
    }
    return out
  }
  FNR == 1 { depth = 0; want = 0 }
  {
    line = strip($0)
    # the imports come before the first declaration at the left edge
    if (line ~ /^[a-z_]/ && line !~ /^(import|module|where)([ \t]|$)/) nextfile
    if (line ~ /^import([ \t]|$)/) { want = 1; sub(/^import/, "", line) }
    else if (want && line ~ /^[^ \t]/ && line !~ /^[ \t]*$/) want = 0
    if (!want) next
    n = split(line, w, /[ \t(]+/)
    for (i = 1; i <= n; i++) {
      if (w[i] == "" || w[i] == "safe" || w[i] == "qualified") continue
      if (w[i] ~ /^[A-Z][A-Za-z0-9_'\'']*(\.[A-Z][A-Za-z0-9_'\'']*)*$/) { print w[i]; want = 0; break }
      want = 0; break
    }
  }
'

set -- "$ROOT"/modules/*/*.cabal
[ -f "$1" ] || cannot "no .cabal file under $ROOT/modules"
: >"$WORK/modules"
: >"$WORK/declared"
: >"$WORK/dirs"
: >"$WORK/names"
for cabal in "$@"; do
  [ -r "$cabal" ] || cannot "cannot read $cabal"
  awk "$READ" "$cabal" >"$WORK/read" || cannot "cannot read $cabal"
  if grep -q '^E ' "$WORK/read"; then cannot "$cabal: $(sed -n 's/^E //p' "$WORK/read" | head -1)"; fi
  pkg=$(sed -n 's/^N //p' "$WORK/read")
  printf "%s\n" "$pkg" >>"$WORK/names"
  dir=$(dirname "$cabal")
  sed -n "s/^M /$pkg /p" "$WORK/read" >>"$WORK/modules"
  sed -n "s/^D /$pkg /p" "$WORK/read" >>"$WORK/declared"
  sed -n 's/^S //p' "$WORK/read" | while IFS="$(printf '\t')" read -r c d; do
    [ -d "$dir/$d" ] || { printf '%s\n' "$cabal: no directory $d" >"$WORK/bad"; break; }
    printf '%s %s\t%s\n' "$pkg" "$c" "$dir/$d"
  done >>"$WORK/dirs"
  [ ! -s "$WORK/bad" ] || cannot "$(cat "$WORK/bad")"
done

# a declared package must be under ROOT/modules, to know its modules
sort -u -o "$WORK/names" "$WORK/names"
missing=$(cut -f2 "$WORK/declared" | sort -u | comm -23 - "$WORK/names" | head -1)
[ -z "$missing" ] || cannot "$missing is declared but not under $ROOT/modules"

# the modules each source directory imports
cut -f2 "$WORK/dirs" | sort -u >"$WORK/dirlist"
: >"$WORK/imported"
while IFS= read -r d; do
  find "$d" -type f -name '*.hs' -not -path '*/dist-newstyle/*' -exec awk "$IMPORTS" {} + |
    sort -u | sed "s|^|$d	|" >>"$WORK/imported"
done <"$WORK/dirlist"

# the declarations no source of the component imports a module of
UNUSED=$(awk -F'\t' '
  FILENAME == ARGV[1] { split($0, w, " "); owner[w[2]] = owner[w[2]] " " w[1] ":"; next }
  FILENAME == ARGV[2] { byDir[$1] = byDir[$1] " " $2; next }
  FILENAME == ARGV[3] { dirsOf[$1] = dirsOf[$1] "\t" $2; next }
  {
    comp = $1; dep = $2
    if ((comp SUBSEP dep) in done) next
    done[comp, dep] = 1
    n = split(dirsOf[comp], ds, "\t"); used = 0
    for (i = 1; i <= n && !used; i++) {
      if (ds[i] == "") continue
      m = split(byDir[ds[i]], ms, " ")
      for (j = 1; j <= m; j++) if (index(owner[ms[j]] " ", " " dep ": ") > 0) { used = 1; break }
    }
    if (!used) print comp "\t" dep
  }
' "$WORK/modules" "$WORK/imported" "$WORK/dirs" "$WORK/declared") || cannot "cannot compare the imports"

[ -n "$UNUSED" ] || exit 0
printf '%s\n' "$UNUSED" | sort | while IFS="$(printf '\t')" read -r comp dep; do
  printf 'used-deps: %s declares %s, but no source of it imports a module of it\n' "$comp" "$dep" >&2
done
exit 1
