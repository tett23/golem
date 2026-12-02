#!/bin/sh
# Checks that no library nor executable of the repository depends on
# golem-test-support or golem-doc-gen, the packages that only the test
# suites use (docs/adr/0028-shared-test-support-package.md,
# docs/adr/0191-semantic-ir-generator-module.md), and that
# golem-test-support depends on no package of the repository
# (docs/adr/0087-test-support-dependencies-and-shared-fixtures.md), and
# that no test suite depends on a golem-* package that the library of its
# package does not reach (docs/adr/0494-no-golem-dependency-only-in-tests.md),
# but the utility packages, which any component may depend on and whose
# libraries depend on no other golem-* package
# (docs/adr/0505-treat-golem-length-as-a-utility-package.md).
#
#   test-only-deps.sh PLAN_JSON
#
# PLAN_JSON is the plan that cabal resolved (dist-newstyle/cache/plan.json),
# after the conditionals and the imports of the common stanzas.
# The starting points are the libraries (lib, lib:*) and the executables
# (exe:*) of the local packages, both of the per-component elements
# (component-name) and of the per-package ones (the components table),
# except those of golem-test-support and golem-doc-gen themselves. From
# each, the closure follows depends, and the depends of the lib components
# of a per-package element, not exe-depends (the build tools) nor setup:
# the rule of scripts/release/licenses.sh for exe:golem.
#
# The second check starts from the library of golem-test-support (lib of
# a per-component element, or the lib of the components table of a
# per-package one), not from its test suite, which rightly depends on the
# library. The closure follows depends in the same way, and every element
# of style local that it reaches is a package of the repository. It is
# not made for golem-doc-gen, which depends on golem-doc.
#
# The third check (root ADR 0494) takes each test suite (test:*) of a
# local package, of a per-component element or of the components table of
# a per-package one. Each golem-* package of style local that it depends
# on directly is its own package, golem-test-support, golem-doc-gen, a
# utility package (root ADR 0505), or a package that the library of its
# package reaches (lib and lib:*, the closure as above); a package without
# a library is taken from its executables (exe:*).
#
# The fourth check (root ADR 0505) starts from the library of each utility
# package (lib and lib:*, of a per-component element or of the components
# table of a per-package one), not from its test suite. The closure follows
# depends in the same way, and no element of style local that it reaches
# is a golem-* package other than the utility package itself.
#
# Exit code 0: no starting point reaches golem-test-support nor
# golem-doc-gen, golem-test-support reaches no local package, no test
# suite depends on a golem-* package that its library does not reach, and
# no utility package reaches another golem-* package.
# Exit code 1: some do; each starting point and package it reaches, each
# test suite and package, and each library of a utility package and
# package it reaches, is one line on stderr.
# Exit code 2: the plan cannot be read (no file, not JSON, no install-plan).
set -eu

cannot() {
  printf 'test-only-deps: %s\n' "$*" >&2
  exit 2
}

[ $# -eq 1 ] || cannot "usage: test-only-deps.sh PLAN_JSON"
PLAN=$1
command -v jq >/dev/null 2>&1 || cannot "jq is needed"
[ -f "$PLAN" ] || cannot "no such file: $PLAN"
jq empty "$PLAN" >/dev/null 2>&1 || cannot "not JSON: $PLAN"
jq -e '(type == "object") and (."install-plan" | type == "array")' "$PLAN" >/dev/null 2>&1 ||
  cannot "no install-plan in $PLAN"

# the packages that only the test suites may use
TEST_ONLY='["golem-test-support", "golem-doc-gen"]'
# the utility packages, which any component may depend on (root ADR 0505)
UTILITY='["golem-length"]'

FOUND=$(jq -r --argjson only "$TEST_ONLY" '
  def starts: test("^(lib|lib:.*|exe:.*)$");
  ."install-plan" as $plan
  | (reduce $plan[] as $e ({}; .[$e.id] = $e)) as $by
  | def deps: (.depends // []) + [(.components // {}) | to_entries[] | select(.key | startswith("lib")) | .value.depends[]?];
    def fix(f): (f) as $n | if $n == . then . else ($n | fix(f)) end;
    def closure: fix(. + [.[] | $by[.] // empty | deps[]] | unique);
  [ $plan[]
    | select(.style == "local" and (."pkg-name" as $p | $only | index($p) | not))
    | ."pkg-name" as $pkg
    | if has("component-name") then
        select(."component-name" | starts) | {name: ($pkg + ":" + ."component-name"), depends: (.depends // [])}
      else
        (.components // {}) | to_entries[] | select(.key | starts) | {name: ($pkg + ":" + .key), depends: (.value.depends // [])}
      end
    | .name as $name
    | (.depends | unique | closure | [.[] | ($by[.] // {})."pkg-name"]) as $reached
    | $only[] | select(. as $p | $reached | index($p))
    | $name + " " + . ]
  | unique[]' "$PLAN") || cannot "cannot read the dependencies from $PLAN"

LOCAL=$(jq -r '
  ."install-plan" as $plan
  | (reduce $plan[] as $e ({}; .[$e.id] = $e)) as $by
  | def deps: (.depends // []) + [(.components // {}) | to_entries[] | select(.key | startswith("lib")) | .value.depends[]?];
    def fix(f): (f) as $n | if $n == . then . else ($n | fix(f)) end;
    def closure: fix(. + [.[] | $by[.] // empty | deps[]] | unique);
  [ $plan[]
    | select(.style == "local" and ."pkg-name" == "golem-test-support")
    | if has("component-name") then
        select(."component-name" == "lib") | (.depends // [])
      else
        (.components.lib.depends // [])
      end
    | .[] ]
  | unique | closure
  | [ .[] | $by[.] // empty | select(.style == "local" and ."pkg-name" != "golem-test-support") | ."pkg-name" ]
  | unique[]' "$PLAN") || cannot "cannot read the dependencies from $PLAN"

SUITES=$(jq -r --argjson only "$TEST_ONLY" --argjson utility "$UTILITY" '
  ."install-plan" as $plan
  | (reduce $plan[] as $e ({}; .[$e.id] = $e)) as $by
  | def deps: (.depends // []) + [(.components // {}) | to_entries[] | select(.key | startswith("lib")) | .value.depends[]?];
    def fix(f): (f) as $n | if $n == . then . else ($n | fix(f)) end;
    def closure: fix(. + [.[] | $by[.] // empty | deps[]] | unique);
    def name: ($by[.] // {})."pkg-name";
  # the components of the local packages: package, component, depends
  [ $plan[]
    | select(.style == "local")
    | ."pkg-name" as $pkg
    | if has("component-name") then {pkg: $pkg, comp: ."component-name", depends: (.depends // [])}
      else (.components // {}) | to_entries[] | {pkg: $pkg, comp: .key, depends: (.value.depends // [])}
      end ] as $comps
  # what the library of each package reaches, or its executables when it has none
  | (reduce ($comps | map(.pkg) | unique)[] as $p ({};
      ([$comps[] | select(.pkg == $p and (.comp | test("^(lib|lib:.*)$")))] ) as $libs
      | (if ($libs | length) > 0 then $libs else [$comps[] | select(.pkg == $p and (.comp | startswith("exe:")))] end) as $roots
      | .[$p] = ([$roots[].depends[]] | unique | closure | map(name))
    )) as $reach
  | [ $comps[]
      | select(.comp | startswith("test:"))
      | .pkg as $pkg
      | ($pkg + ":" + .comp) as $suite
      | .depends[]
      | ($by[.] // {}) as $e
      | select($e.style == "local" and ($e."pkg-name" | startswith("golem-")))
      | $e."pkg-name"
      | select(. != $pkg and (. as $d | $only + $utility | index($d) | not) and (. as $d | $reach[$pkg] | index($d) | not))
      | $suite + " " + . ]
  | unique[]' "$PLAN") || cannot "cannot read the dependencies from $PLAN"

UTILITIES=$(jq -r --argjson utility "$UTILITY" '
  ."install-plan" as $plan
  | (reduce $plan[] as $e ({}; .[$e.id] = $e)) as $by
  | def deps: (.depends // []) + [(.components // {}) | to_entries[] | select(.key | startswith("lib")) | .value.depends[]?];
    def fix(f): (f) as $n | if $n == . then . else ($n | fix(f)) end;
    def closure: fix(. + [.[] | $by[.] // empty | deps[]] | unique);
  [ $plan[]
    | select(.style == "local" and (."pkg-name" as $p | $utility | index($p)))
    | ."pkg-name" as $pkg
    | if has("component-name") then
        select(."component-name" | test("^(lib|lib:.*)$")) | {name: ($pkg + ":" + ."component-name"), depends: (.depends // [])}
      else
        (.components // {}) | to_entries[] | select(.key | test("^(lib|lib:.*)$")) | {name: ($pkg + ":" + .key), depends: (.value.depends // [])}
      end
    | .name as $name
    | .depends | unique | closure
    | .[] | $by[.] // empty
    | select(.style == "local" and (."pkg-name" | startswith("golem-")) and ."pkg-name" != $pkg)
    | $name + " " + ."pkg-name" ]
  | unique[]' "$PLAN") || cannot "cannot read the dependencies from $PLAN"

[ -n "$FOUND" ] || [ -n "$LOCAL" ] || [ -n "$SUITES" ] || [ -n "$UTILITIES" ] || exit 0
if [ -n "$FOUND" ]; then
  printf '%s\n' "$FOUND" | while IFS=' ' read -r c p; do
    printf 'test-only-deps: %s depends on %s, which only test suites may use\n' "$c" "$p" >&2
  done
fi
if [ -n "$LOCAL" ]; then
  printf '%s\n' "$LOCAL" | while IFS= read -r p; do
    printf 'test-only-deps: golem-test-support depends on %s, a package of this repository\n' "$p" >&2
  done
fi
if [ -n "$SUITES" ]; then
  printf '%s\n' "$SUITES" | while IFS=' ' read -r s p; do
    printf 'test-only-deps: %s depends on %s, which the library of its package (its executables when it has none) does not reach\n' "$s" "$p" >&2
  done
fi
if [ -n "$UTILITIES" ]; then
  printf '%s\n' "$UTILITIES" | while IFS=' ' read -r c p; do
    printf 'test-only-deps: %s depends on %s, but a utility package depends on no other golem-* package\n' "$c" "$p" >&2
  done
fi
exit 1
