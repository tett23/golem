#!/bin/sh
# root ADR 0670: check the Lean propositions of line breaking.
#
#   check.sh [--complete | --design] [DIR]
#
# DIR (default: this directory) holds modules.txt, the modules in the order of
# their imports, one per line, and a .lean file for each. Every module is
# compiled with `lean -o` in that order into one directory, so that a module
# is checked against the .olean files of the modules it imports.
#
# The check then lists the holes:
#   hole FILE:LINE DECL           a sorry, admit or sorryAx in the source,
#                                 outside comments and strings
#   infected DECL direct          DECL depends on sorryAx and has a hole
#   infected DECL via D1 -> D2..  DECL depends on sorryAx through D1, D2...
#   unchecked MODULE REASON       MODULE or a module it imports did not build
#
# Without --complete (the first stage of root ADR 0670, before the maintainer
# approves the propositions) holes are reported and allowed. With --complete
# (the second stage) any hole, any declaration that depends on sorryAx, and
# any unchecked module fails. Always failing: a module that does not build,
# and an axiom that is neither one of Lean's (propext, Classical.choice,
# Quot.sound) nor listed in DIR/axioms.txt (the axioms the maintainer
# approved; sorryAx is allowed only without --complete).
#
# The approved design (root ADR 0670 I1): when DIR/approved.txt exists, its
# lines are the design the maintainer approved,
#   statement DECL HASH           the statement of a lemma or conclusion
#   definition DECL HASH          a definition, with its auxiliary definitions
#   edge FROM TO                  a planned dependency: TO uses FROM
# and the check fails, in both stages, on
#   unapproved statement DECL     DECL is missing or its statement changed
#   unapproved definition DECL    DECL is missing or its definition changed
#   unplanned dependency A -> B   B uses A, directly or through declarations
#                                 that are not in approved.txt, and no edge
#                                 A B is planned
# and lists the dependencies that the proofs have between the statements:
#   uses B A                      B uses A as above
# A changed premise, definition or planned edge thus needs a new approval,
# which updates approved.txt. `check.sh --design DIR` prints the statement
# and definition lines of the declarations in DIR, to record an approval.
set -eu

complete=0
design=0
case "${1-}" in
  --complete) complete=1; shift ;;
  --design) design=1; shift ;;
esac
here=$(cd "$(dirname "$0")" && pwd)
dir=$(cd "${1:-$here}" && pwd)
lean=${LEAN:-lean}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/line-breaking-proof.XXXXXX")
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

[ -f "$dir/modules.txt" ] || { echo "missing $dir/modules.txt" >&2; exit 1; }
modules=$(grep -v '^#' "$dir/modules.txt" | grep -v '^$')

# Compile in the order of modules.txt. A module that fails, and every later
# module that imports a failed one, is unchecked.
failed=
for m in $modules; do
  reason=
  for f in $failed; do
    if grep -Eq "^import[[:space:]]+$f([[:space:]]|$)" "$dir/$m.lean"; then
      reason="imports $f"
    fi
  done
  if [ -z "$reason" ]; then
    if ! (cd "$dir" && LEAN_PATH="$tmp" "$lean" -o "$tmp/$m.olean" "$m.lean") \
      > "$tmp/$m.log" 2>&1; then
      reason="did not build"
      grep -v "declaration uses 'sorry'" "$tmp/$m.log" >&2 || true
    fi
  fi
  if [ -n "$reason" ]; then
    echo "unchecked $m $reason"
    failed="$failed $m"
  fi
done

# Holes in the source, outside line comments, nested block comments and
# string literals. Each is named by the last declaration above it, with the
# namespaces open at that line.
strip() {
  awk '
    BEGIN { depth = 0 }
    {
      out = ""; s = $0; i = 1; n = length(s); instr = 0
      while (i <= n) {
        c = substr(s, i, 1); d = substr(s, i, 2)
        if (instr) {
          if (c == "\\") { i += 2; continue }
          if (c == "\"") { instr = 0; out = out " " }
          i++; continue
        }
        if (depth > 0) {
          if (d == "/-") { depth++; i += 2; continue }
          if (d == "-/") { depth--; i += 2; continue }
          i++; continue
        }
        if (d == "/-") { depth = 1; i += 2; continue }
        if (d == "--") break
        if (c == "\"") { instr = 1; out = out " "; i++; continue }
        out = out c; i++
      }
      print out
    }' "$1"
}
for m in $modules; do
  strip "$dir/$m.lean" | awk -v file="$m.lean" '
    function full(name,   k, p) {
      p = ""
      for (k = 1; k <= top; k++) p = p ns[k] "."
      return p name
    }
    $1 == "namespace" { ns[++top] = $2; next }
    $1 == "end" && top > 0 && $2 == ns[top] { top--; next }
    {
      for (k = 1; k <= NF; k++) {
        if ($k ~ /^(theorem|lemma|def|abbrev|instance|structure|inductive|axiom)$/ && k < NF) {
          decl = full($(k + 1)); break
        }
      }
    }
    /(^|[^A-Za-z0-9_.'"'"'])(sorry|admit|sorryAx)([^A-Za-z0-9_'"'"'!?]|$)/ {
      print "hole " file ":" NR " " decl
    }'
done > "$tmp/holes"
[ "$design" -eq 1 ] || cat "$tmp/holes"

# The declarations, their references and their axioms, from the Lean
# environment. Auxiliary declarations (no position) are kept in the graph so
# that a path through them still joins the declarations that use them.
built=
for m in $modules; do
  case " $failed " in
    *" $m "*) ;;
    *) built="$built $m" ;;
  esac
done
: > "$tmp/deps"
if [ -n "$built" ]; then
  {
    echo "import Lean"
    for m in $built; do echo "import $m"; done
    cat <<'EOF'
open Lean Elab Command
#eval show CommandElabM Unit from do
  let env ← getEnv
  let mods : List Name := [MODULES]
  -- the compiler's own constants (_cstage, specializations) are not
  -- declarations and carry its axioms lcProof and lcUnreachable
  let compiler (n : Name) : Bool := n.components.any fun c =>
    let t := c.toString
    t.startsWith "_cstage" || t.startsWith "_spec" || t == "_at"
  let ours (n : Name) : Bool :=
    !compiler n &&
    match env.getModuleIdxFor? n with
    | some i => mods.contains (env.header.moduleNames.get! i.toNat)
    | none => false
  -- the design: the fingerprint of a statement is the hash of its type; of a
  -- definition that the statements use, directly or through other
  -- definitions, the hash of its type and value
  let fingerprint (ci : ConstantInfo) : UInt64 :=
    match ci with
    | .defnInfo v => mixHash (hash v.type) (hash v.value)
    | _ => hash ci.type
  let mut todo : Array Name := #[]
  for (n, ci) in env.constants.toList do
    if ours n then
      let line ← match (← findDeclarationRanges? n) with
        | some r => pure (toString r.range.pos.line)
        | none => pure "-"
      IO.println s!"decl {n} {line}"
      if line != "-" then
        if let .thmInfo v := ci then
          IO.println s!"design statement {n} {fingerprint ci}"
          todo := todo ++ v.type.getUsedConstants.filter ours
      let used := ci.type.getUsedConstants ++ ((ci.value?.map Expr.getUsedConstants).getD #[])
      for u in used do
        if ours u || u == ``sorryAx then IO.println s!"ref {n} {u}"
      -- the closure that #print axioms prints (Lean 4.7.0 has no collectAxioms)
      let ((), st) := ((CollectAxioms.collect n).run env).run {}
      for a in st.axioms do IO.println s!"axiom {n} {a}"
  let mut seen : NameSet := {}
  while !todo.isEmpty do
    let u := todo.back
    todo := todo.pop
    if seen.contains u then continue
    seen := seen.insert u
    if let some cu := env.find? u then
      if !(cu matches .thmInfo _) then
        IO.println s!"design definition {u} {fingerprint cu}"
        let used := cu.type.getUsedConstants ++ ((cu.value?.map Expr.getUsedConstants).getD #[])
        let used := match cu with
          | .inductInfo v => v.ctors.foldl (fun acc c =>
              acc ++ (((env.find? c).map fun (d : ConstantInfo) => d.type.getUsedConstants).getD #[])) used
          | _ => used
        todo := todo ++ used.filter ours
EOF
  } | sed "s/\[MODULES\]/[$(for m in $built; do printf '`%s, ' "$m"; done | sed 's/, $//')]/" \
    > "$tmp/Deps.lean"
  (cd "$tmp" && LEAN_PATH="$tmp" "$lean" Deps.lean) > "$tmp/deps" 2> "$tmp/deps.err" || {
    cat "$tmp/deps" "$tmp/deps.err" >&2
    echo "could not read the declarations from the Lean environment" >&2
    exit 1
  }
fi

if [ "$design" -eq 1 ]; then
  awk '$1 == "design" { print $2, $3, $4 }' "$tmp/deps" | sort
  [ -z "$failed" ] || exit 1
  exit 0
fi

# Infected declarations with a position: direct when the source has a hole
# in it, otherwise the shortest path of references to one that has.
awk '
  FNR == 1 { file++ }
  file == 1 { direct[$3] = 1; next }
  $1 == "decl" { line[$2] = $3; next }
  $1 == "ref" { if ($2 != $3) { nref[$2]++; refs[$2, nref[$2]] = $3 }; next }
  $1 == "axiom" && $3 == "sorryAx" { infected[$2] = 1; next }
  END {
    for (d in infected) {
      if (line[d] == "-") continue
      if (d in direct) { print "infected " d " direct"; continue }
      # breadth-first search towards a declaration with a hole
      delete seen; delete from; head = 1; tail = 1; q[1] = d; seen[d] = 1; hit = ""
      while (head <= tail && hit == "") {
        x = q[head++]
        for (k = 1; k <= nref[x]; k++) {
          y = refs[x, k]
          if (y in seen || !(y in infected)) continue
          seen[y] = 1; from[y] = x; q[++tail] = y
          if (y in direct) { hit = y; break }
        }
      }
      if (hit == "") { print "infected " d " via unknown"; continue }
      path = hit; z = hit
      while (z != d) { z = from[z]; if (line[z] != "-") path = z " -> " path }
      print "infected " d " via " path
    }
  }' "$tmp/holes" "$tmp/deps" | sort > "$tmp/infected"
cat "$tmp/infected"

# Axioms outside Lean's own and the approved list.
approved="propext Classical.choice Quot.sound"
if [ -f "$dir/axioms.txt" ]; then
  approved="$approved $(grep -v '^#' "$dir/axioms.txt" | tr '\n' ' ')"
fi
[ "$complete" -eq 1 ] || approved="$approved sorryAx"
bad=$(awk -v ok="$approved" '
  BEGIN { n = split(ok, a, " "); for (i = 1; i <= n; i++) allowed[a[i]] = 1 }
  $1 == "axiom" && !($3 in allowed) { print "unapproved axiom " $3 " in " $2 }' "$tmp/deps" | sort -u)

# The approved design: statements, definitions and the planned edges.
: > "$tmp/design"
if [ -f "$dir/approved.txt" ]; then
  awk '
    FNR == 1 { file++ }
    file == 1 && ($1 == "statement" || $1 == "definition") { want[$2] = $1; hash[$2] = $3; next }
    file == 1 && $1 == "edge" { planned[$2, $3] = 1; next }
    file == 1 { next }
    $1 == "design" { have[$3] = $4; next }
    $1 == "ref" { if ($2 != $3) { nref[$2]++; refs[$2, nref[$2]] = $3 }; next }
    END {
      for (d in want) if (!(d in have) || have[d] != hash[d]) print "unapproved " want[d] " " d
      # the statements each statement uses, through declarations outside
      # approved.txt
      for (t in want) {
        if (want[t] != "statement") continue
        delete seen; head = 1; tail = 1; q[1] = t; seen[t] = 1
        while (head <= tail) {
          x = q[head++]
          for (k = 1; k <= nref[x]; k++) {
            y = refs[x, k]
            if (y in seen) continue
            seen[y] = 1
            if ((y in want) && want[y] == "statement") {
              print "uses " t " " y
              if (!((y, t) in planned)) print "unplanned dependency " y " -> " t
            } else if (!(y in want)) {
              q[++tail] = y
            }
          }
        }
      }
    }' "$dir/approved.txt" "$tmp/deps" | sort > "$tmp/design"
  grep '^uses ' "$tmp/design" || true
fi
undesigned=$(grep -v '^uses ' "$tmp/design" || true)

holes=$(wc -l < "$tmp/holes" | tr -d ' ')
infected=$(wc -l < "$tmp/infected" | tr -d ' ')
decls=$(awk '$1 == "decl" && $3 != "-"' "$tmp/deps" | wc -l | tr -d ' ')
echo "summary: $decls declarations, $holes holes in the source, $infected declarations depend on sorryAx"

status=0
if [ -n "$failed" ]; then
  echo "some modules are unchecked" >&2
  status=1
fi
if [ -n "$bad" ]; then
  echo "$bad" >&2
  status=1
fi
if [ -n "$undesigned" ]; then
  echo "$undesigned" >&2
  status=1
fi
if [ "$complete" -eq 1 ] && [ "$holes" -gt 0 -o "$infected" -gt 0 ]; then
  echo "the proof is not complete" >&2
  status=1
fi
exit "$status"
