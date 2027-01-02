#!/bin/sh
# Tests of the CI scripts (docs/adr/0009-ci-speed.md). The scripts-linux job of
# .github/workflows/ci.yml runs this when changes requires a build (root ADR 0681).
# GOLEM_SCRIPT_TEST_SCOPE selects all (default), linux, or macos (root ADR 0748):
# linux runs Linux-only and external-tool checks and fails if required tools are
# missing; macos runs BSD compatibility checks and macOS-only checks without
# emitting skip lines for Linux-owned checks. Full coverage is linux + macos.
set -u
# BEGIN_SCRIPT_TEST_SCOPE
GOLEM_SCRIPT_TEST_SCOPE=${GOLEM_SCRIPT_TEST_SCOPE:-all}
case "$GOLEM_SCRIPT_TEST_SCOPE" in
  all | linux | macos) ;;
  *)
    printf 'invalid GOLEM_SCRIPT_TEST_SCOPE: %s (expected all, linux, or macos)\n' "$GOLEM_SCRIPT_TEST_SCOPE" >&2
    exit 2
    ;;
esac
# script_scope_action KIND AVAILABLE -> run | skip | omit | fail
# KIND is linux-tool, linux-only, or macos-only; AVAILABLE is 1 or 0.
script_scope_action() {
  kind=$1 avail=$2
  case "$GOLEM_SCRIPT_TEST_SCOPE:$kind:$avail" in
    all:*:1 | linux:linux-tool:1 | linux:linux-only:1 | macos:macos-only:1) printf 'run\n' ;;
    all:*:0) printf 'skip\n' ;;
    macos:linux-tool:* | macos:linux-only:* | linux:macos-only:*) printf 'omit\n' ;;
    linux:linux-tool:0 | linux:linux-only:0 | macos:macos-only:0) printf 'fail\n' ;;
  esac
}
# END_SCRIPT_TEST_SCOPE
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
# the sleep of the fake host deno-hangs, if it is still there, is stopped by
# the PID it wrote, whether the tests pass or fail (docs/adr/0303 I7)
trap 'kill_hang; rm -rf "${WORK:?}"' EXIT
kill_hang() {
  if [ -s "${CB:-$WORK}/hang.pid" ]; then kill "$(cat "${CB:-$WORK}/hang.pid")" 2>/dev/null || :; fi
}
FAILURES=0
COUNT=0

ok() { COUNT=$((COUNT + 1)); }
ng() {
  COUNT=$((COUNT + 1))
  FAILURES=$((FAILURES + 1))
  printf 'FAIL: %s\n' "$1"
  if [ -s "$WORK/out" ]; then sed 's/^/  stdout: /' "$WORK/out"; fi
  if [ -s "$WORK/err" ]; then sed 's/^/  stderr: /' "$WORK/err"; fi
  return 0
}

# run CMD...: stdin from $WORK/in, stdout to $WORK/out, stderr to $WORK/err,
# the exit code to $CODE
run() {
  CODE=0
  "$@" <"$WORK/in" >"$WORK/out" 2>"$WORK/err" || CODE=$?
}

# expect NAME CODE [STDOUT]: checks the result of the last run
expect() {
  name=$1 code=$2
  if [ "$CODE" != "$code" ]; then
    ng "$name (exit code $CODE, expected $code)"
    return 0
  fi
  if [ $# -ge 3 ] && [ "$(cat "$WORK/out")" != "$3" ]; then
    ng "$name (stdout)"
    printf '  expected: %s\n' "$3"
    return 0
  fi
  ok
}

# skip COUNT NAME: COUNT checks did not run; said on stderr and counted in
# the summary (docs/adr/0077)
SKIPPED=0
skip() {
  SKIPPED=$((SKIPPED + $1))
  printf 'SKIP %s %s\n' "$1" "$2" >&2
}

# fixture NAME CMD...: runs a command that builds the input of the tests.
# A failure stops the tests with its output: a broken fixture would make
# the later checks pass or fail for another reason (docs/adr/0077)
fixture() {
  name=$1
  shift
  # not in an if nor before || or &&, which would turn off set -e in CMD
  "$@" >"$WORK/fixture.log" 2>&1
  fixture_code=$?
  if [ "$fixture_code" != 0 ]; then
    printf 'FIXTURE FAILED: %s\n' "$name"
    sed 's/^/  /' "$WORK/fixture.log"
    exit 1
  fi
}

# git_repo DIR: a new repository at DIR on the branch main, which commits
# and tags as ci, without signing whatever the configuration of the user
git_repo() {
  mkdir -p "$1" &&
    git -C "$1" init -q -b main &&
    git -C "$1" config user.email ci@example.com &&
    git -C "$1" config user.name ci &&
    git -C "$1" config commit.gpgsign false &&
    git -C "$1" config tag.gpgsign false
}

# ---------------------------------------------------------------- needs-build.sh

needs_build() { sh "$HERE/needs-build.sh"; }

# paths NAME EXPECTED PATH...: the paths, one per line, are the input
paths() {
  name=$1 expected=$2
  shift 2
  : >"$WORK/in"
  for p in "$@"; do printf '%s\n' "$p" >>"$WORK/in"; done
  run needs_build
  expect "needs-build: $name" 0 "$expected"
}

paths "golem-pdf ADR 0024 A1: ledger decisions" true docs/golem-pdf/x4-ledger/decisions.tsv
paths "golem-pdf ADR 0024 A2: pinned record" true docs/golem-pdf/x4-ledger/evidence/control.md
paths "golem-pdf ADR 0024 A1: ordinary notes" false docs/golem-pdf/research/notes.md
paths "empty input" true
paths "an ADR" false docs/adr/0009-ci-speed.md
paths "Markdown at the root" false README.md CONTRIBUTING.en.md
paths "docs only" false docs/specifications.md docs/golem-pdf/adr/0005-producer.md
paths "a cited bibliography research note" false docs/research/bibliography-styles.md
paths "docs and a module" true docs/specifications.md modules/golem-font/src/Golem/Font.hs
paths "a workflow" true .github/workflows/ci.yml
paths "a script" true scripts/determinism.sh
paths "root ADR 0578 I2: an example manuscript" true examples/driver/single-page/kanikosen.gm
paths "root ADR 0716: a manuscript of samples/" true samples/kanikosen/kanikosen.gm
paths "Markdown under modules/" true modules/golem-layout/test/data/knuth-plass/README.md
paths "VERSION" true VERSION
paths "a directory that starts with docs" true docsx/a.md
paths "a file named docs" true docs
paths "a path with a space" false "docs/research/a b.md"

printf 'docs/research/a.md' >"$WORK/in"
run needs_build
expect "needs-build: no newline at the end" 0 false

paths "a document that the tests read" true docs/diagnostics/02.md
paths "the rules of the diagnostic codes, which the tests read" true docs/diagnostics/diagnostics.md
paths "it with another document" true docs/diagnostics/e05.md docs/specifications.md
paths "the policy of the manuals (docs/adr/0024)" false docs/manual-policy.md
paths "the developer manual (docs/adr/0024)" true manual-dev/style.toml
paths "the textlint dependency lock (root ADR 0681)" true tools/textlint/package-lock.json tools/textlint/rules/scan.js
paths "the textlint configuration and docs (root ADR 0681)" true tools/textlint/config/docs.js docs/specifications.md
paths "the textlint tool and a module (docs/adr/0036)" true tools/textlint/package.json modules/golem-font/src/Golem/Font.hs
paths "the textlint script (docs/adr/0036)" true scripts/ci/textlint.sh
paths "a directory that starts with tools/textlint" true tools/textlintx/a.js

paths "root_adr0681_i1_docs: README, CONTRIBUTING, research and budgets" false README CONTRIBUTING docs/research/report.md docs/budgets.md
paths "root_adr0681_i2_inputs: the Emet recipe catalog" true extensions/recipes.toml
paths "root_adr0681_i2_inputs: an input referenced by the recipe catalog" true extensions/recipes/number/input.gm
paths "root_adr0681_i2_inputs: an unclassified path" true docs/unclassified.md
paths "root_adr0681_i2_inputs: a configuration file under docs" true docs/research/suite.toml

needs_build_list() { sh "$HERE/needs-build.sh" --list; }
: >"$WORK/in"
run needs_build_list
# the audit is read by diagnostic-split-ledger.sh (root ADR 0744)
expect "needs-build: the documents that the build reads (docs/adr/0024)" 0 "$(printf 'docs/diagnostics/*.md\ndocs/audits/2026-11-17-diagnostic-cause-audit.md')"

# ---------------------------------------------------------------- changed-paths.sh
# (docs/adr/0021-docs-workflow-and-ci-gate.md)

changed_paths() { sh "$HERE/changed-paths.sh" "$@"; }
# git_repo commits and tags even when the configuration of the user signs
# every commit and tag with a gpg that fails; a plain repository does not
# (docs/adr/0077)
printf '[commit]\n\tgpgsign = true\n[tag]\n\tgpgsign = true\n[gpg]\n\tprogram = false\n' >"$WORK/signing.gitconfig"
# signed_commit DIR INIT...: INIT makes a repository at DIR, then a commit
# and an annotated tag, with the configuration that signs
signed_commit() (
  dir=$1
  shift
  GIT_CONFIG_GLOBAL=$WORK/signing.gitconfig
  export GIT_CONFIG_GLOBAL
  "$@" "$dir" && echo a >"$dir/a" && git -C "$dir" add a &&
    git -C "$dir" -c user.email=ci@example.com -c user.name=ci commit -q -m a &&
    git -C "$dir" -c user.email=ci@example.com -c user.name=ci tag -a -m t v1
) >/dev/null 2>&1
plain_repo() { mkdir -p "$1" && git -C "$1" init -q -b main; }
if signed_commit "$WORK/signing-plain" plain_repo; then ng "git_repo: the configuration that signs breaks a plain repository"; else ok; fi
if signed_commit "$WORK/signing-fixture" git_repo; then ok; else ng "git_repo: a fixture commits and tags without signing"; fi

G=$WORK/git
changed_paths_repo() (
  set -e
  git_repo "$G"
  cd "$G"
  echo a >a.hs && git add a.hs && git commit -q -m a
  git checkout -q -b topic
  mkdir -p docs && echo x >docs/x.md && echo s >"docs/a b.md" && echo j >docs/日本語.md
  git add docs && git commit -q -m x
  git checkout -q main
  echo b >b.hs && git add b.hs && git commit -q -m b
  # a move of a module file into docs/, with rename detection on as git
  # has it by default (docs/adr/0070)
  git checkout -q -b moved
  git config diff.renames true
  mkdir -p docs && git mv a.hs docs/moved.md && git commit -q -m moved
  git checkout -q main
)
fixture "the repository of changed-paths.sh" changed_paths_repo
MAIN=$(git -C "$G" rev-parse main)
MAIN1=$(git -C "$G" rev-parse main~1)
TOPIC=$(git -C "$G" rev-parse topic)
MOVED=$(git -C "$G" rev-parse moved)
: >"$WORK/in"
in_g() { (cd "$G" && changed_paths "$@"); }
run in_g pull_request "$MAIN" "$TOPIC"
expect "changed-paths: a pull request from the merge base" 0 "docs/a b.md
docs/x.md
docs/日本語.md"
run in_g push "$MAIN1" "$MAIN"
expect "changed-paths: a push" 0 "b.hs"
run in_g push "$MAIN" "$MOVED"
expect "changed-paths: a move is the path it left and the path it took (docs/adr/0070)" 0 "a.hs
docs/moved.md"
cp "$WORK/out" "$WORK/in"
run needs_build
expect "changed-paths: a module file moved into docs/ needs the build (docs/adr/0070)" 0 true
: >"$WORK/in"
run in_g push 0000000000000000000000000000000000000000 "$MAIN"
expect "changed-paths: a push that creates the branch" 3 ""
run in_g push "" "$MAIN"
expect "changed-paths: a push without before" 3 ""
run in_g workflow_dispatch
expect "changed-paths: workflow_dispatch" 3 ""
run in_g pull_request 1234567890123456789012345678901234567890 "$TOPIC"
if [ "$CODE" != 0 ] && [ "$CODE" != 3 ]; then ok; else ng "changed-paths: a commit that does not exist (exit code $CODE)"; fi

# ---------------------------------------------------------------- abi-version.sh
# (docs/adr/0052-plugin-abi-version-bump-rule.md)

AV=$WORK/abi
# abi_repo: a repository with the three files at ABI 1, tagged v0.0.1
# abi_git ARG...: git in $AV, as a fixture
abi_git() { fixture "abi-version: git $*" git -C "$AV" "$@"; }
abi_repo() {
  rm -rf "$AV"
  fixture "abi-version: the repository" git_repo "$AV"
  mkdir -p "$AV/modules/golem-doc/schema" "$AV/modules/golem-doc/src/Golem/Doc"
  printf '; the IR\ndocument = { version: uint }\n' >"$AV/modules/golem-doc/schema/golem-doc.cddl"
  printf -- '-- | The checks\nmodule Golem.Doc.Validate where\n\n{- | a block\ncomment -}\ncheck :: Int -> Bool\ncheck n = n > 0 -- positive\n' >"$AV/modules/golem-doc/src/Golem/Doc/Validate.hs"
  printf 'module Golem.Doc.IR where\n\nabiVersion :: Int\nabiVersion = 1\n' >"$AV/modules/golem-doc/src/Golem/Doc/IR.hs"
  abi_git add .
  abi_git commit -q -m release
  abi_git tag v0.0.1
}
# abi_change NAME CODE [STDERR-WORD...]: commits the changes made in $AV, then runs the script
abi_change() {
  # not name: fixture sets it
  abi_name=$1 abi_code=$2
  shift 2
  abi_git add -A
  abi_git commit -q --allow-empty -m change
  : >"$WORK/in"
  run env GOLEM_ROOT="$AV" sh "$HERE/abi-version.sh"
  expect "abi-version: $abi_name" "$abi_code"
  for w in "$@"; do
    if grep -qF -- "$w" "$WORK/err"; then ok; else ng "abi-version: $abi_name: \"$w\" on stderr"; fi
  done
}
abi_cddl() { printf "$1" >"$AV/modules/golem-doc/schema/golem-doc.cddl"; }
abi_validate() { printf -- "$1" >"$AV/modules/golem-doc/src/Golem/Doc/Validate.hs"; }
abi_set() { sed "s/^abiVersion = .*/abiVersion = $1/" "$AV/modules/golem-doc/src/Golem/Doc/IR.hs" >"$AV/ir" && mv "$AV/ir" "$AV/modules/golem-doc/src/Golem/Doc/IR.hs"; }
abi_repo
abi_change "nothing changed" 0
abi_repo
abi_cddl '; the IR, commented again\ndocument = {  version: uint }\n'
abi_change "a comment of the CDDL" 0
abi_repo
abi_cddl '; the IR\ndocument = { version: uint, title: tstr }\n'
abi_set 2
abi_change "a rule of the CDDL and one more version" 0
abi_repo
abi_cddl '; the IR\ndocument = { version: uint, title: tstr }\n'
abi_change "root ADR 0738 I6: a rule of the CDDL without a new version" 1 "1" "golem-doc.cddl"
abi_repo
abi_cddl '; the IR\ndocument = { version: uint, title: tstr }\n'
abi_set 3
abi_change "a rule of the CDDL and two more versions" 1 "3"
abi_repo
abi_set 2
abi_change "a new version without a change" 1 "2"
abi_repo
abi_validate '-- | The checks\nmodule Golem.Doc.Validate where\n\n{- | a block\ncomment -}\ncheck :: Int -> Bool\ncheck n = n >= 0 -- positive\n'
abi_change "root ADR 0738 I6: a check of Validate.hs without a new version" 1 "Validate.hs"
abi_repo
abi_validate '-- | The checks, again\nmodule Golem.Doc.Validate where\n\n{- | another\nblock {- nested -} comment -}\ncheck :: Int -> Bool\ncheck n = n > 0 -- strictly positive\n'
abi_change "a comment of Validate.hs" 0
abi_repo
abi_validate "-- | The checks\nmodule Golem.Doc.Validate where\n\n{- | a block\ncomment -}\ncheck :: Int -> Bool\ncheck n = n > 0 -- positive\nq = ('\"', \"a -- b\") -- one\n"
abi_git add -A
abi_git commit -q -m q
abi_git tag -f v0.0.1
abi_validate "-- | The checks\nmodule Golem.Doc.Validate where\n\n{- | a block\ncomment -}\ncheck :: Int -> Bool\ncheck n = n > 0 -- positive\nq = ('\"', \"a -- b\") -- two\n"
abi_change "a comment after a character and a string with dashes" 0
abi_validate "-- | The checks\nmodule Golem.Doc.Validate where\n\n{- | a block\ncomment -}\ncheck :: Int -> Bool\ncheck n = n > 0 -- positive\nq = ('\"', \"a -- c\") -- two\n"
abi_change "dashes in a string are not a comment" 1 "Validate.hs"
abi_repo
abi_cddl '; the IR\ndocument = { version: uint, title: tstr }\n'
abi_validate '-- | The checks\nmodule Golem.Doc.Validate where\n\ncheck :: Int -> Bool\ncheck n = n >= 0\n'
abi_set 2
abi_change "the CDDL and Validate.hs and one more version" 0
abi_repo
abi_git rm -q modules/golem-doc/src/Golem/Doc/Validate.hs
abi_git commit -q -m gone
abi_git tag -d v0.0.1
abi_git tag v0.0.1
abi_validate '-- | The checks\nmodule Golem.Doc.Validate where\n'
abi_change "Validate.hs missing from the release" 1 "Validate.hs"
abi_repo
abi_git tag -d v0.0.1
abi_change "no release tag" 0
if grep -q 'no release' "$WORK/out" "$WORK/err"; then ok; else ng "abi-version: no release tag: says the check is skipped"; fi

# From v1.0.0 on (docs/adr/0174-compatibility-promises-for-1-0.md): a
# minor version changes the ABI only after the last release announced it in
# docs/compatibility.md, a patch version never changes it, and a major
# version follows the rule of one more per release
# abi_v1 [HEADING...]: the repository tagged v1.0.0 with VERSION 1.0.0 and
# docs/compatibility.md that has the headings
abi_v1() {
  rm -rf "$AV"
  fixture "abi-version: the repository" git_repo "$AV"
  mkdir -p "$AV/modules/golem-doc/schema" "$AV/modules/golem-doc/src/Golem/Doc" "$AV/docs"
  printf '; the IR\ndocument = { version: uint }\n' >"$AV/modules/golem-doc/schema/golem-doc.cddl"
  printf -- 'module Golem.Doc.Validate where\n' >"$AV/modules/golem-doc/src/Golem/Doc/Validate.hs"
  printf 'module Golem.Doc.IR where\n\nabiVersion :: Int\nabiVersion = 8\n' >"$AV/modules/golem-doc/src/Golem/Doc/IR.hs"
  printf '1.0.0\n' >"$AV/VERSION"
  printf '# 互換性\n\n## 予告している ABI の変更\n\n' >"$AV/docs/compatibility.md"
  for h in "$@"; do printf '%s\n\n本文\n\n' "$h" >>"$AV/docs/compatibility.md"; done
  abi_git add .
  abi_git commit -q -m release
  abi_git tag v1.0.0
}
abi_version() { printf '%s\n' "$1" >"$AV/VERSION"; }
abi_new_abi() {
  abi_cddl '; the IR\ndocument = { version: uint, title: tstr }\n'
  abi_set 9
}
abi_v1
abi_version 1.1.0
abi_new_abi
abi_change "1.1.0: a new ABI that v1.0.0 did not announce" 1 "9" "docs/compatibility.md"
abi_v1 '### ABI のバージョン 10'
abi_version 1.1.0
abi_new_abi
abi_change "1.1.0: a new ABI that v1.0.0 announced under another number" 1 "9"
abi_v1 '### ABI のバージョン 9'
abi_version 1.1.0
abi_new_abi
abi_change "1.1.0: a new ABI that v1.0.0 announced" 0
abi_v1
abi_version 1.1.0
abi_change "1.1.0: the same ABI" 0
abi_v1 '### ABI のバージョン 9'
abi_version 1.0.1
abi_new_abi
abi_change "1.0.1: a new ABI, announced" 1 "patch"
abi_v1
abi_version 1.0.1
abi_change "1.0.1: the same ABI" 0
abi_v1
abi_version 2.0.0
abi_new_abi
abi_change "2.0.0: a new ABI, not announced" 0
abi_v1
abi_version 2.0.0
abi_cddl '; the IR\ndocument = { version: uint, title: tstr }\n'
abi_change "2.0.0: a new ABI without a new version" 1 "9"
# a prerelease of 1.0.0 comes before 1.0.0: the rule of one more per release
abi_v1
abi_git tag -d v1.0.0
abi_git tag v1.0.0-rc1
abi_version 1.0.0
abi_new_abi
abi_change "after v1.0.0-rc1: a new ABI, not announced" 0
# the patch rule of docs/adr/0212: X.Y.Z is a patch when X and Z are 1 or
# more, and its base is the latest release of X.Y that is not a prerelease
abi_v1 '### ABI のバージョン 9'
abi_git tag -d v1.0.0
abi_git tag v1.1.0-rc1
abi_version 1.1.0
abi_new_abi
abi_change "after v1.1.0-rc1: 1.1.0 with a new ABI that v1.1.0-rc1 announced" 0
abi_v1
abi_git tag -d v1.0.0
abi_git tag v1.1.0-rc1
abi_version 1.1.0
abi_new_abi
abi_change "after v1.1.0-rc1: 1.1.0 with a new ABI that v1.1.0-rc1 did not announce" 1 "docs/compatibility.md"
abi_v1
abi_git tag v1.0.1-rc1
abi_version 1.0.1
abi_change "after v1.0.0 and v1.0.1-rc1: 1.0.1 with the same ABI" 0
abi_v1
abi_git tag -d v1.0.0
abi_git tag v1.0.1-rc1
abi_version 1.0.1
abi_change "after v1.0.1-rc1 only: the patch 1.0.1 has no base" 1 "1.0.1"
abi_v1
abi_version 1.0.1-rc1
abi_new_abi
abi_change "1.0.1-rc1: a prerelease of a patch keeps the ABI" 1 "patch"

# ---------------------------------------------------------------- abi-version-agree.sh
# (root ADR 0738 I1)

AA=$WORK/abi-agree
# aa_repo IR PLUGIN CDDL: the three places with these ABI versions
aa_repo() {
  rm -rf "$AA"
  mkdir -p "$AA/modules/golem-doc/schema" "$AA/modules/golem-doc/src/Golem/Doc" "$AA/modules/golem-plugin/src/Golem"
  printf 'module Golem.Doc.IR where\n\nabiVersion :: Int\nabiVersion = %s\n' "$1" >"$AA/modules/golem-doc/src/Golem/Doc/IR.hs"
  printf 'module Golem.Plugin where\n\n-- | the version, as abiVersion = 99 in a comment\nabiVersion :: Word32\nabiVersion = %s\n' "$2" >"$AA/modules/golem-plugin/src/Golem/Plugin.hs"
  printf '; the IR\ndocument = [abi-version: %s, file: uint64, blocks: [* block]]\n' "$3" >"$AA/modules/golem-doc/schema/golem-doc.cddl"
}
# aa_check NAME CODE [STDERR-WORD...]
aa_check() {
  aa_name=$1 aa_code=$2
  shift 2
  : >"$WORK/in"
  run env GOLEM_ROOT="$AA" sh "$HERE/abi-version-agree.sh"
  expect "abi-version-agree: $aa_name" "$aa_code"
  for w in "$@"; do
    if grep -qF -- "$w" "$WORK/err"; then ok; else ng "abi-version-agree: $aa_name: \"$w\" on stderr"; fi
  done
}
aa_repo 9 9 9
aa_check "root ADR 0738 I1: the three places agree" 0
aa_repo 9 8 9
aa_check "root ADR 0738 I1: Plugin.hs differs" 1 "9 in modules/golem-doc/src/Golem/Doc/IR.hs, 8 in modules/golem-plugin/src/Golem/Plugin.hs, 9 in"
aa_repo 9 9 10
aa_check "root ADR 0738 I1: golem-doc.cddl differs" 1 "10 in modules/golem-doc/schema/golem-doc.cddl"
aa_repo 10 9 9
aa_check "root ADR 0738 I1: IR.hs differs" 1 "10 in modules/golem-doc/src/Golem/Doc/IR.hs"
aa_repo 9 9 9
printf 'document = { version: uint }\n' >"$AA/modules/golem-doc/schema/golem-doc.cddl"
aa_check "root ADR 0738 I1: golem-doc.cddl without the literal" 1 "golem-doc.cddl has no one rule"
aa_repo 9 9 9
rm "$AA/modules/golem-plugin/src/Golem/Plugin.hs"
aa_check "root ADR 0738 I1: Plugin.hs missing" 1 "Plugin.hs has no one line"

# ---------------------------------------------------------------- diagnostic-codes.sh
# (docs/adr/0174-compatibility-promises-for-1-0.md)

DC=$WORK/codes
dc_git() { fixture "diagnostic-codes: git $*" git -C "$DC" "$@"; }
# dc_section CODE SEVERITY STATE: one section of a document of docs/diagnostics/
dc_section() {
  printf '## %s\n\n題。\n\n- 重大度: %s\n- 状態: %s\n\n### 意味\n\n意味。\n\n' "$1" "$2" "$3"
}
# dc_file CODE: the document of docs/diagnostics/ of CODE
dc_file() {
  case $1 in
    E*) printf '%s/docs/diagnostics/e%s.md' "$DC" "$(printf '%s' "$1" | cut -c2-3)" ;;
    *) printf '%s/docs/diagnostics/%s.md' "$DC" "$(printf '%s' "$1" | cut -c2-3)" ;;
  esac
}
# dc_add CODE SEVERITY STATE: adds the section of CODE to its document,
# which starts with its title
dc_add() {
  f=$(dc_file "$1")
  [ -f "$f" ] || printf '# %s\n\n[diagnostic のコード](diagnostics.md)\n\n' "$(printf '%s' "$1" | cut -c1-3)" >"$f"
  dc_section "$@" >>"$f"
}
# dc_doc: docs/diagnostics/ of the release
dc_doc() {
  mkdir -p "$DC/docs/diagnostics"
  printf '# diagnostic のコード\n\n## 節の形\n\n- **重大度**：`- 重大度:` の行。\n' >"$DC/docs/diagnostics/diagnostics.md"
  dc_add E01100 エラー 使用中
  dc_add E02109 お知らせ 使用中
  dc_add G01001 エラー 使用中
  dc_add G02065 お知らせ 使用中
  dc_add G02070 警告 使用中
  dc_add G02071 警告 使用中
  dc_add G02072 情報 使用中
  dc_add G03010 'dev では警告、prod ではエラー' 使用中
  dc_add G04001 エラー 廃止
  dc_add G09002 'プリフライトの設定による（print の既定は警告、3mm）' 使用中
  dc_add G09003 'プリフライトの設定による（print の既定は off）' 使用中
}
# dc_repo TAG VERSION: the repository tagged TAG, with VERSION
dc_repo() {
  rm -rf "$DC"
  fixture "diagnostic-codes: the repository" git_repo "$DC"
  dc_doc
  printf '%s\n' "$2" >"$DC/VERSION"
  dc_git add .
  dc_git commit -q -m release
  dc_git tag "$1"
}
# dc_set CODE SEVERITY STATE: rewrites the lines of the section of CODE
dc_set() {
  f=$(dc_file "$1")
  awk -v code="$1" -v sev="$2" -v state="$3" '
    /^## / { cur = substr($0, 4) }
    cur == code && /^- 重大度: / { print "- 重大度: " sev; next }
    cur == code && /^- 状態: / { print "- 状態: " state; next }
    { print }
  ' "$f" >"$DC/d" && mv "$DC/d" "$f"
}
dc_version() { printf '%s\n' "$1" >"$DC/VERSION"; }
# dc_check NAME CODE [STDERR-WORD...]: commits the changes made in $DC, then runs the script
dc_check() {
  dc_name=$1 dc_code=$2
  shift 2
  dc_git add -A
  dc_git commit -q --allow-empty -m change
  : >"$WORK/in"
  run env GOLEM_ROOT="$DC" sh "$HERE/diagnostic-codes.sh"
  expect "diagnostic-codes: $dc_name" "$dc_code"
  for w in "$@"; do
    if grep -qF -- "$w" "$WORK/err"; then ok; else ng "diagnostic-codes: $dc_name: \"$w\" on stderr"; fi
  done
}
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_check "nothing changed" 0
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G02065 お知らせ 廃止
dc_check "a G code in use made obsolete" 1 G02065
dc_repo v1.0.0 1.0.0
dc_version 1.0.1
awk '/^## G02070$/ { skip = 1 } /^## G02071$/ { skip = 0 } !skip' "$DC/docs/diagnostics/02.md" >"$DC/d" && mv "$DC/d" "$DC/docs/diagnostics/02.md"
dc_check "a G code in use removed" 1 G02070
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G02065 警告 使用中
dc_check "a notice made a warning" 1 G02065
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G02070 エラー 使用中
dc_check "a warning made an error" 1 G02070
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G02070 'dev では警告、prod ではエラー' 使用中
dc_check "a warning made an error in prod" 1 G02070
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G02072 お知らせ 使用中
dc_check "an info made a notice" 1 G02072
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G03010 エラー 使用中
dc_check "an error in prod made an error" 1 G03010
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G09002 'プリフライトの設定による（print の既定はエラー、3mm）' 使用中
dc_check "a preflight code whose print default is made an error" 1 G09002
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G09003 'プリフライトの設定による（print の既定は警告）' 使用中
dc_check "a preflight code whose print default off is made a warning" 1 G09003
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G09002 'プリフライトの設定による（print の既定は警告、5mm）' 使用中
dc_check "a preflight code with another value of print" 0
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G01001 警告 使用中
dc_set G02070 お知らせ 使用中
dc_set G03010 警告 使用中
dc_check "severities lowered" 0
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set E01100 エラー 廃止
dc_set E02109 エラー 使用中
dc_check "E codes made obsolete and raised" 0
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_add G02200 エラー 使用中
dc_check "a code added" 0
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G04001 エラー 使用中
dc_check "an obsolete code of the release" 0
dc_repo v1.0.0 1.0.0
dc_version 2.0.0
dc_set G02065 お知らせ 廃止
dc_set G02070 エラー 使用中
dc_check "a major version" 0
dc_repo v1.1.0 1.1.0
dc_version 1.2.0-rc1
dc_set G02070 エラー 使用中
dc_check "after the release v1.1.0" 1 G02070
dc_repo v0.1.0-rc3 0.1.0-rc3
dc_version 0.1.0-rc4
dc_set G02065 お知らせ 廃止
dc_set G02070 エラー 使用中
dc_check "before v1.0.0" 0
dc_repo v1.0.0-rc1 1.0.0-rc1
dc_version 1.0.0
dc_set G02070 エラー 使用中
dc_check "after a prerelease of 1.0.0" 0
dc_repo v1.0.0 1.0.0
dc_git tag -d v1.0.0
dc_version 1.1.0
dc_set G02070 エラー 使用中
dc_check "no release" 0
dc_repo v1.0.0 1.0.0
dc_version 1.1.0
dc_set G02070 致命的 使用中
dc_check "a severity it does not know" 1 G02070
# a release before the split, with docs/diagnostics.md, against the
# documents of docs/diagnostics/
dc_repo v1.0.0 1.0.0
cat "$DC/docs/diagnostics/"*.md >"$WORK/dc-whole.md"
dc_git rm -q -r docs/diagnostics
mkdir -p "$DC/docs"
mv "$WORK/dc-whole.md" "$DC/docs/diagnostics.md"
dc_git add -A
dc_git commit -q -m "before the split"
dc_git tag -f v1.0.0
dc_git rm -q docs/diagnostics.md
dc_doc
dc_version 1.1.0
dc_check "a release with docs/diagnostics.md, nothing changed" 0
dc_set G02070 エラー 使用中
dc_check "a release with docs/diagnostics.md, a warning made an error" 1 G02070
run env GOLEM_ROOT="$HERE/../.." sh "$HERE/diagnostic-codes.sh"
expect "diagnostic-codes: the repository" 0

# ---------------------------------------------------------------- diagnostic-split-ledger.sh
# (root ADR 0744): copies of the ledger, the audit and the catalog

DSL=$WORK/split-ledger
DSL_REPO=$(cd "$HERE/../.." && pwd)
DSL_LEDGER=$DSL/docs/diagnostics/migrations/root-adr-0547.md
# dsl_copy: the ledger, the audit and the catalog of the repository
dsl_copy() {
  rm -rf "$DSL"
  mkdir -p "$DSL/docs/audits" "$DSL/docs/diagnostics/migrations"
  cp "$DSL_REPO"/docs/diagnostics/*.md "$DSL/docs/diagnostics/"
  cp "$DSL_REPO/docs/diagnostics/migrations/root-adr-0547.md" "$DSL_LEDGER"
  cp "$DSL_REPO/docs/audits/2026-11-17-diagnostic-cause-audit.md" "$DSL/docs/audits/"
}
# dsl_edit FILE SED-SCRIPT: edits a file of the copy
dsl_edit() { sed "$2" "$DSL/$1" >"$DSL/x" && mv "$DSL/x" "$DSL/$1"; }
# dsl_check NAME CODE [STDERR-LINE...]: runs the script on the copy
dsl_check() {
  dsl_name=$1 dsl_code=$2
  shift 2
  : >"$WORK/in"
  run env GOLEM_ROOT="$DSL" sh "$HERE/diagnostic-split-ledger.sh"
  expect "diagnostic-split-ledger: $dsl_name" "$dsl_code"
  for l in "$@"; do
    if grep -qxF -- "$l" "$WORK/err"; then ok; else ng "diagnostic-split-ledger: $dsl_name: \"$l\" on stderr"; fi
  done
}
dsl_copy
dsl_check "root ADR 0744 I1, I4, I6: the ledger of the repository" 0
dsl_copy
dsl_edit docs/diagnostics/migrations/root-adr-0547.md '/^| G02078 | /d'
dsl_check "root ADR 0744 I1: a candidate left out of the ledger" 1 \
  "diagnostic-split-ledger: the candidate G02078 of the audit is not in the ledger"
dsl_copy
dsl_edit docs/diagnostics/migrations/root-adr-0547.md 's/^| G06005 | 統合を維持 |/| G06005 | 保留 |/'
dsl_check "root ADR 0744 I1: a way that is none of the four" 1 \
  "diagnostic-split-ledger: the candidate G06005 has a way that is none of the four: 保留"
dsl_copy
dsl_edit docs/diagnostics/03.md '/^## G03147$/,/^## G03148$/{/^## G03148$/!d;}'
dsl_check "root ADR 0744 I4: the section of the code a cause moved to is not in the catalog" 1 \
  "diagnostic-split-ledger: G03013 -> G03147: G03147 has no section in the catalog"
dsl_copy
dsl_edit docs/diagnostics/03.md '/^## G03147$/,/^- 状態: /s/^- 状態: 使用中$/- 状態: 廃止/'
dsl_check "root ADR 0744 I4: the ledger and the catalog have different states" 1 \
  "diagnostic-split-ledger: G03013 -> G03147: the ledger has 使用中, the catalog 廃止"
dsl_copy
dsl_edit docs/diagnostics/03.md '/^## G03006$/,/^## G03007$/s/G03165/G0316x/g'
dsl_check "root ADR 0744 I4: the section of an old code in use does not write the code in use a cause moved to" 1 \
  "diagnostic-split-ledger: G03006 -> G03165: the section of G03006 does not write G03165"
dsl_copy
printf '## G03013\n\n重ねた節。\n\n- 重大度: エラー\n- 状態: 使用中\n' >>"$DSL/docs/diagnostics/03.md"
dsl_check "root ADR 0744 I4: two sections of a code" 1 \
  "diagnostic-split-ledger: G03013 has two or more sections in the catalog"
dsl_copy
dsl_edit docs/diagnostics/03.md '/^## G03013$/,/^- 重大度: /s/^- 重大度: エラー$/- 重大度: お知らせ/'
dsl_check "root ADR 0744 I6: an old code that is a notice, of a pair not in the table notice の組" 1 \
  "diagnostic-split-ledger: G03013 -> G03147: G03013 is a notice, but the pair is not in the table notice の組"
dsl_copy
printf '| G03013 | G03147 |\n' >>"$DSL_LEDGER"
dsl_check "root ADR 0744 I6: a pair in the table notice の組 whose old code is not a notice" 1 \
  "diagnostic-split-ledger: G03013 -> G03147: the pair is in the table notice の組, but G03013 is not a notice of a pair"

# ---------------------------------------------------------------- docs-refs.sh

docs_refs() { sh "$HERE/docs-refs.sh" "$@"; }
run docs_refs "$HERE/../.."
expect "docs-refs: the repository" 0
R=$WORK/refs
mkdir -p "$R/modules/x/test" "$R/scripts"
printf 'main = readFile "../../docs/new.md"\n' >"$R/modules/x/test/Main.hs"
run docs_refs "$R"
expect "docs-refs: a document that is not in the list" 1
if grep -q 'docs/new.md' "$WORK/err"; then ok; else ng "docs-refs: the document is named"; fi
printf -- '-- docs/adr/0001-x.md\nmain = readFile "../../docs/diagnostics/01.md"\n' >"$R/modules/x/test/Main.hs"
run docs_refs "$R"
expect "docs-refs: an ADR and a listed document" 0
printf -- '-- Examples are transcribed in docs/research/bibliography-styles.md\nmain = readFile "test/fixtures/bibliography/ieee.toml"\n' >"$R/modules/x/test/Main.hs"
run docs_refs "$R"
expect "docs-refs: bibliography provenance is a citation, not a build input" 0
# a path built from "docs" needs the annotation (docs/adr/0069)
printf 'main = readFile ("../.." </> "docs" </> "new.md")\n' >"$R/modules/x/test/Main.hs"
run docs_refs "$R"
expect "docs-refs: a path built from \"docs\" without the annotation" 1
if grep -qF 'modules/x/test/Main.hs:1' "$WORK/err"; then ok; else ng "docs-refs: the line without the annotation is named"; fi
printf 'main = readFile ("../.." </> "docs" </> "new.md") -- docs-refs: docs/new.md\n' >"$R/modules/x/test/Main.hs"
run docs_refs "$R"
expect "docs-refs: the annotation names a document that is not in the list" 1
if grep -q 'docs/new.md' "$WORK/err"; then ok; else ng "docs-refs: the annotated document is named"; fi
printf 'main = readFile ("../.." </> "docs" </> "diagnostics" </> "01.md") -- docs-refs: docs/diagnostics/01.md\n' >"$R/modules/x/test/Main.hs"
run docs_refs "$R"
expect "docs-refs: the annotation names a listed document" 0
printf 'd="docs"\n' >"$R/scripts/a.sh"
run docs_refs "$R"
expect "docs-refs: \"docs\" in a script without the annotation" 1
rm "$R/scripts/a.sh"

# ---------------------------------------------------------------- emet-grammar-doc.sh

emet_grammar_doc() { env GOLEM_ROOT="$1" sh "$HERE/emet-grammar-doc.sh"; }
run emet_grammar_doc "$HERE/../.."
expect "emet-grammar-doc: the repository" 0
EG=$WORK/emet-grammar
mkdir -p "$EG/modules/golem-emet/grammar" "$EG/docs/golem-emet"
printf 'Expr(nl :: Bool) :: Expr\nExpr <- Atom(nl)\nItems<p :: a> :: [a]\nItems<p> <- p*\nAtom <- [0-9]\n' >"$EG/modules/golem-emet/grammar/Emet.hpeg"
printf '```text\nExpr(nl) ::= Atom(nl)\nItems<p> ::= p*\nAtom ::= [0-9]\n```\n' >"$EG/docs/golem-emet/grammar.md"
run emet_grammar_doc "$EG"
expect "emet-grammar-doc: the same rules" 0
printf '```text\nExpr(nl) ::= Atom(nl)\nAtom ::= [0-9]\n```\n' >"$EG/docs/golem-emet/grammar.md"
run emet_grammar_doc "$EG"
expect "emet-grammar-doc: a rule that the document does not define" 1
if grep -qx '  Items' "$WORK/err"; then ok; else ng "emet-grammar-doc: the undefined rule is named"; fi
printf '```text\nExpr(nl) ::= Atom(nl)\nItems<p> ::= p*\nAtom ::= [0-9]\nOld ::= Atom\n```\n' >"$EG/docs/golem-emet/grammar.md"
run emet_grammar_doc "$EG"
expect "emet-grammar-doc: a rule that the grammar does not have" 1
if grep -qx '  Old' "$WORK/err"; then ok; else ng "emet-grammar-doc: the unknown rule is named"; fi
printf '```text\nExpr(nl) ::= Atom(nl)\nItems<p> ::= p*\nAtom ::= [0-9]\nAtom ::= [a-z]\n```\n' >"$EG/docs/golem-emet/grammar.md"
run emet_grammar_doc "$EG"
expect "emet-grammar-doc: a rule defined twice" 1
if grep -qx '  Atom' "$WORK/err"; then ok; else ng "emet-grammar-doc: the rule defined twice is named"; fi
rm "$EG/docs/golem-emet/grammar.md"
run emet_grammar_doc "$EG"
expect "emet-grammar-doc: no document" 1

# ---------------------------------------------------------------- incomplete-patterns.sh

incomplete_patterns() { sh "$HERE/incomplete-patterns.sh" "$@"; }
: >"$WORK/in"
run incomplete_patterns "$HERE/../.."
expect "incomplete-patterns: the repository" 0
P=$WORK/patterns
mkdir -p "$P/modules/a" "$P/modules/b"
# cabal NAME TEXT: modules/NAME/NAME.cabal
cabal() { printf '%s' "$2" >"$P/modules/$1/$1.cabal"; }
COMMON_OK='common warnings
  ghc-options: -Wall -Werror=incomplete-patterns

library
  import:           warnings

test-suite a-test
  import:           warnings
  ghc-options: -threaded
'
cabal a "$COMMON_OK"
cabal b 'executable b
  ghc-options: -threaded -Wall -Werror=incomplete-patterns
'
run incomplete_patterns "$P"
expect "incomplete-patterns: through the common stanza or its own ghc-options" 0
cabal b 'common warnings
  ghc-options: -Wall

library
  import:           warnings
'
run incomplete_patterns "$P"
expect "incomplete-patterns: a common stanza without the flag" 1
if grep -qx 'modules/b/b.cabal: library' "$WORK/err"; then ok; else ng "incomplete-patterns: the component is named"; fi
cabal b 'common warnings
  ghc-options: -Wall -Werror=incomplete-patterns

library
  import:           warnings

executable b
  ghc-options: -Wall
'
run incomplete_patterns "$P"
expect "incomplete-patterns: a component that does not import the stanza" 1
if grep -qx 'modules/b/b.cabal: executable b' "$WORK/err" && ! grep -q 'library' "$WORK/err"; then ok; else ng "incomplete-patterns: only the component without the flag is named"; fi
# the forms that slipped past the check (docs/adr/0069)
# ip_case NAME CODE TEXT [LINE]: modules/b/b.cabal is TEXT; with LINE,
# stderr has it
ip_case() {
  cabal b "$3"
  run incomplete_patterns "$P"
  expect "incomplete-patterns: $1" "$2"
  if [ $# -ge 4 ]; then
    if grep -qxF "$4" "$WORK/err"; then ok; else ng "incomplete-patterns: $1: \"$4\" on stderr"; fi
  fi
}
for neg in -Wno-error=incomplete-patterns -Wno-incomplete-patterns -Wwarn=incomplete-patterns; do
  ip_case "the flag, then $neg" 1 "library
  ghc-options: -Werror=incomplete-patterns $neg
" "modules/b/b.cabal: library"
done
ip_case "the flag in the common stanza, a negation in the component" 1 'common warnings
  ghc-options: -Werror=incomplete-patterns

library
  import: warnings
  ghc-options: -Wno-error=incomplete-patterns
' "modules/b/b.cabal: library"
ip_case "the flag after a negation" 0 'library
  ghc-options: -Wno-incomplete-patterns -Werror=incomplete-patterns
'
ip_case "the flag on the line after ghc-options" 0 'Common warnings
  GHC-Options:
    -Wall
    -Werror=incomplete-patterns

Library
  Import: warnings

executable b
  ghc-options:
    -Werror=incomplete-patterns
    -threaded
'
ip_case "a negation on the line after ghc-options" 1 'library
  ghc-options: -Werror=incomplete-patterns
    -Wno-error=incomplete-patterns
' "modules/b/b.cabal: library"
ip_case "a section name in capitals" 1 'Executable b
  ghc-options: -Wall
' "modules/b/b.cabal: Executable b"
cabal b "$COMMON_OK"
mkdir -p "$P/modules/b/src"
printf '{-# OPTIONS_GHC -Wall -Wno-incomplete-patterns #-}\nmodule B where\n' >"$P/modules/b/src/B.hs"
run incomplete_patterns "$P"
expect "incomplete-patterns: OPTIONS_GHC with a negation in a source" 1
if grep -qxF 'modules/b/src/B.hs:1' "$WORK/err"; then ok; else ng "incomplete-patterns: the source is named by file and line"; fi
printf 'module B where\n\n{-# options_ghc\n      -Wwarn=incomplete-patterns #-}\n' >"$P/modules/b/src/B.hs"
run incomplete_patterns "$P"
expect "incomplete-patterns: a pragma over two lines in lower case" 1
printf -- '-- {-# OPTIONS_GHC -Wno-incomplete-patterns #-} is not written\n{-# OPTIONS_GHC -Wall #-}\nmodule B where\n' >"$P/modules/b/src/B.hs"
run incomplete_patterns "$P"
expect "incomplete-patterns: OPTIONS_GHC without a negation, and one in a comment" 0
rm -r "$P/modules/b/src"
printf 'packages: modules/*/*.cabal\n\npackage *\n  ghc-options: -Wno-error=incomplete-patterns\n' >"$P/cabal.project"
run incomplete_patterns "$P"
expect "incomplete-patterns: package * of cabal.project takes the flag back" 1
if grep -qxF 'cabal.project: package *' "$WORK/err"; then ok; else ng "incomplete-patterns: the section of cabal.project is named"; fi
printf 'packages: modules/*/*.cabal\n\npackage *\n  ghc-options: -Wall\n' >"$P/cabal.project"
printf 'Package golem-b\n  GHC-Options:\n    -Wno-incomplete-patterns\n' >"$P/cabal.project.local"
run incomplete_patterns "$P"
expect "incomplete-patterns: cabal.project.local takes the flag back" 1
if grep -qxF 'cabal.project.local: Package golem-b' "$WORK/err"; then ok; else ng "incomplete-patterns: the section of cabal.project.local is named"; fi
rm "$P/cabal.project" "$P/cabal.project.local"
rm "$P/modules/b/b.cabal"
run incomplete_patterns "$P"
expect "incomplete-patterns: a package without a .cabal file" 1

# ---------------------------------------------------------------- werror.sh
# (docs/adr/0245 section 2, W3): the .cabal files of testdata/werror, one
# at a time, as modules/a/a.cabal of a small tree

werror() { sh "$HERE/werror.sh" "$@"; }
: >"$WORK/in"
run werror "$HERE/../.."
expect "werror: the repository (W3)" 0
WE=$WORK/werror
WD=$HERE/testdata/werror
# we_case NAME CODE CABAL [LINE]: modules/a/a.cabal is testdata/werror/CABAL;
# with LINE, stderr has it
we_case() {
  rm -rf "$WE" && mkdir -p "$WE/modules/a"
  cp "$WD/$3" "$WE/modules/a/a.cabal"
  run werror "$WE"
  expect "werror: $1 (W3)" "$2"
  if [ $# -ge 4 ]; then
    if grep -qxF "$4" "$WORK/err"; then ok; else ng "werror: $1: \"$4\" on stderr (W3)"; fi
  fi
}
we_case "a package with -Werror in its common stanza" 0 ok.cabal
we_case "a component without -Werror" 1 missing.cabal "modules/a/a.cabal: executable a"
if ! grep -q 'library' "$WORK/err"; then ok; else ng "werror: only the component without -Werror is named (W3)"; fi
we_case "-Werror, then -Wwarn" 1 wwarn.cabal "modules/a/a.cabal: library"
we_case "-Werror in the common stanza, then -Wno-error=name-shadowing" 1 no-error.cabal "modules/a/a.cabal: library"
we_case "-Wno-error, then -Werror" 0 after-negation.cabal
# -w turns every warning off, so -Werror has nothing to fail on, before or
# after it, in the component or in a common stanza (docs/adr/0259, decision 7)
we_case "-Werror, then -w" 1 w-after.cabal "modules/a/a.cabal: library"
we_case "-w, then -Werror" 1 w-before.cabal "modules/a/a.cabal: library"
we_case "-w in the common stanza, -Werror in the component" 1 w-common.cabal "modules/a/a.cabal: library"
we_case "an option that only starts with -w" 0 w-like.cabal
# OPTIONS_GHC -Wno-name-shadowing in a Haskell file
we_case "the tree with a pragma" 0 ok.cabal
mkdir -p "$WE/modules/a/src"
cp "$WD/Pragma.hs" "$WE/modules/a/src/A.hs"
run werror "$WE"
expect "werror: OPTIONS_GHC -Wno-name-shadowing (W3)" 1
if grep -qxF "modules/a/src/A.hs:1" "$WORK/err"; then ok; else ng "werror: the file and the line of the pragma (W3)"; fi
cp "$WD/PragmaW.hs" "$WE/modules/a/src/A.hs"
run werror "$WE"
expect "werror: OPTIONS_GHC -w (docs/adr/0259, decision 7)" 1
if grep -qxF "modules/a/src/A.hs:1" "$WORK/err"; then ok; else ng "werror: the file and the line of the pragma -w (docs/adr/0259, decision 7)"; fi
# the files that peg-hs writes keep its pragmas
mkdir -p "$WE/modules/golem-parser/src/Golem/Parser"
cp "$WD/ok.cabal" "$WE/modules/golem-parser/golem-parser.cabal"
rm "$WE/modules/a/src/A.hs"
cp "$WD/Pragma.hs" "$WE/modules/golem-parser/src/Golem/Parser/Generated.hs"
run werror "$WE"
expect "werror: the pragma of a file peg-hs writes" 0
# -Wwarn in the ghc-options of cabal.project.wasm
rm -rf "$WE/modules/golem-parser"
cp "$WD/cabal.project.wasm" "$WE/cabal.project.wasm"
run werror "$WE"
expect "werror: -Wwarn in cabal.project.wasm (W3)" 1
if grep -qxF "cabal.project.wasm: package a" "$WORK/err"; then ok; else ng "werror: the section of cabal.project.wasm (W3)"; fi
cp "$WD/cabal.project.wasm" "$WE/cabal.project.local"
rm "$WE/cabal.project.wasm"
run werror "$WE"
expect "werror: -Wwarn in cabal.project.local (W3)" 1
cp "$WD/cabal.project.w" "$WE/cabal.project.local"
run werror "$WE"
expect "werror: -w in cabal.project.local (docs/adr/0259, decision 7)" 1
if grep -qxF "cabal.project.local: package a" "$WORK/err"; then ok; else ng "werror: the section of cabal.project.local with -w (docs/adr/0259, decision 7)"; fi

# Exercise the job-list query and warning scan together (Golem ADR 0349).
run sh "$HERE/test-warning-job-list.sh"
expect "ADR 0349 I1, I2, I3, I4: CI warning job list" 0

# ---------------------------------------------------------------- log-warnings.sh
# (docs/adr/0245 section 5, W4, W5, W6): lines of the logs of 40eb98ce with
# their times, in testdata/log-warnings: one.txt the warning of
# download-artifact; two.txt it, a G03010 of golem, the name of a test with
# "warnings", the warning of the ld of macOS, the hint of git and a warning
# of GHC

lw() { sh "$HERE/log-warnings.sh" "$@"; }
LW=$HERE/testdata/log-warnings
LT=$WORK/log-warnings
mkdir -p "$LT"
: >"$LT/empty.log"
: >"$LT/empty.tsv"
run lw "$LW/allow-dep.tsv" "$LT/empty.log"
expect "log-warnings: an empty log (W4)" 0 ""
run lw "$LT/empty.tsv" "$LW/one.txt"
expect "log-warnings: one warning, nothing allowed (W4)" 1
if [ "$(cat "$WORK/out")" = "$LW/one.txt:1: $(cut -d' ' -f2- "$LW/one.txt")" ]; then ok; else ng "log-warnings: the warning as LOG:LINE: TEXT, without the time (W4)"; fi
run lw "$LW/allow-dep.tsv" "$LW/one.txt"
expect "log-warnings: one warning that the list allows (W4)" 0 ""
run lw "$LW/allow-dep.tsv" "$LW/two.txt"
expect "log-warnings: warnings, the list allowing one (W4)" 1
cp "$WORK/out" "$LT/two.out"
if [ "$(cut -d: -f2 "$LT/two.out" | tr '\n' ' ')" = "4 6 " ]; then ok; else ng "log-warnings: the ld and the GHC warnings, not the one allowed, nor the hint (W4)"; fi
if ! grep -qF 'G03010' "$LT/two.out" && ! grep -qF 'G05004' "$LT/two.out"; then ok; else ng "log-warnings: a diagnostic of golem and the name of a test are not warnings (W6)"; fi
run lw "$LT/empty.tsv" "$LW/two.txt"
expect "log-warnings: an empty list allows nothing (W4)" 1
if [ "$(wc -l <"$WORK/out" | tr -d ' ')" = 3 ]; then ok; else ng "log-warnings: every warning of an empty list (W4)"; fi
# W5: the lines of the log and of the list in the other order
awk '{ a[NR] = $0 } END { for (i = NR; i >= 1; i--) print a[i] }' "$LW/two.txt" >"$LT/reversed.log"
{ cat "$LW/allow-dep.tsv"; printf '^hint: \tthe hint\thttps://github.com/actions/checkout/issues/427\n'; } >"$LT/allow.tsv"
awk '{ a[NR] = $0 } END { for (i = NR; i >= 1; i--) print a[i] }' "$LT/allow.tsv" >"$LT/allow-reversed.tsv"
run lw "$LT/allow.tsv" "$LW/two.txt"
c1=$CODE
sed 's/^[^:]*:[0-9]*: //' "$WORK/out" | LC_ALL=C sort >"$LT/a.txt"
run lw "$LT/allow-reversed.tsv" "$LT/reversed.log"
sed 's/^[^:]*:[0-9]*: //' "$WORK/out" | LC_ALL=C sort >"$LT/b.txt"
if [ "$c1" = 1 ] && [ "$CODE" = 1 ] && cmp -s "$LT/a.txt" "$LT/b.txt"; then ok; else ng "log-warnings: the same warnings and code in any order of the lines (W5)"; fi
run lw "$LW/two-fields.tsv" "$LW/one.txt"
expect "log-warnings: a line of the list of two fields" 2
run lw "$LW/bad-regex.tsv" "$LW/one.txt"
expect "log-warnings: a regular expression grep -E does not take" 2
run lw "$LW/allow-dep.tsv"
expect "log-warnings: no log is a usage error" 2
run lw "$HERE/warnings-allowed.tsv" "$LW/two.txt"
expect "log-warnings: the list of the repository allows the ld of macOS but not GHC (W4)" 1
if [ "$(cut -d: -f2 "$WORK/out")" = 6 ]; then ok; else ng "log-warnings: the list of the repository leaves the warning of GHC alone (W4)"; fi

# ---------------------------------------------------------------- job-logs.sh
# (docs/adr/0427-warning-gate-and-jobs-without-logs.md): the jobs whose logs
# the ci job reads, and the logs fetched by a curl that answers from
# $JLR/responses/ID (200) or 404 when there is no such file, writing the IDs
# it was asked for to $JLR/calls

JD=$HERE/testdata/job-logs
JLR=$WORK/job-logs
mkdir -p "$JLR/bin" "$JLR/responses"
cat >"$JLR/bin/curl" <<'MOCK'
#!/bin/sh
out= url=
while [ $# -gt 0 ]; do
  case $1 in
    -o) out=$2; shift 2 ;;
    -H) shift 2 ;;
    -*) shift ;;
    *) url=$1; shift ;;
  esac
done
id=${url%/logs}
id=${id##*/}
echo "$id" >>"$JLR/calls"
if [ -f "$JLR/responses/$id" ]; then cp "$JLR/responses/$id" "$out"; exit 0; fi
echo "curl: (22) The requested URL returned error: 404" >&2
exit 22
MOCK
chmod +x "$JLR/bin/curl"
# job_logs JOBS [ID=FILE ...]: job-logs.sh with the list of the repository,
# the jobs of JOBS, and the responses of the IDs given; the IDs fetched in
# $JLR/fetched, one a line joined by commas
job_logs() {
  jobs=$1
  shift
  rm -rf "$JLR/responses" "$JLR/logs" "$JLR/calls"
  mkdir -p "$JLR/responses" "$JLR/logs"
  : >"$JLR/calls"
  for r in "$@"; do cp "${r#*=}" "$JLR/responses/${r%%=*}"; done
  CODE=0
  JLR=$JLR PATH="$JLR/bin:$PATH" GH_TOKEN=test GITHUB_API_URL=https://api.github.invalid GITHUB_REPOSITORY=owner/repo \
    sh "$HERE/job-logs.sh" "$HERE/warnings-allowed.tsv" "$jobs" "$JLR/logs" <"$WORK/in" >"$WORK/out" 2>"$WORK/err" || CODE=$?
  FETCHED=$(paste -sd, "$JLR/calls")
}
: >"$WORK/in"
job_logs "$JD/mixed.json" 12="$LT/empty.log" 13="$LT/empty.log" 16="$LT/empty.log"
if [ "$CODE" = 0 ] && [ "$FETCHED" = 12,13,16 ]; then ok; else ng "root ADR 0427 I1: reads the cancelled job with a step and the failed one with none, not the skipped, the in-progress nor the cancelled one with no step (exit code $CODE, fetched $FETCHED)"; fi
if grep -q "11	scripts-macos" "$WORK/out"; then ok; else ng "root ADR 0427 I1: the cancelled job with no step is written with its ID and name"; fi
if ! grep -q "^1[45]	" "$WORK/out"; then ok; else ng "root ADR 0427 I1: the skipped and the in-progress jobs are not written as left out"; fi
job_logs "$JD/three.json" 21="$LT/empty.log" 23="$LT/empty.log"
if [ "$CODE" = 1 ] && [ "$FETCHED" = 21,22,23 ]; then ok; else ng "root ADR 0427 I2: the log after one that cannot be fetched is fetched, and the check fails (exit code $CODE, fetched $FETCHED)"; fi
if grep -q "22" "$WORK/err" && grep -qF "build (ubuntu-24.04, env)" "$WORK/err"; then ok; else ng "root ADR 0427 I2: the job whose log cannot be fetched is written with its ID and name"; fi
job_logs "$JD/three.json" 21="$LT/empty.log" 23="$JD/other.txt"
if [ "$CODE" = 1 ] && [ "$FETCHED" = 21,22,23 ] && grep -qF "23.log:1: ##[warning]Node.js 20 actions are deprecated." "$WORK/out"; then ok; else ng "root ADR 0427 I2, I5: the warning of the third log is reported though the second cannot be fetched (exit code $CODE, fetched $FETCHED)"; fi
: >"$JLR/none.json"
job_logs "$JLR/none.json"
if [ "$CODE" = 1 ] && [ -z "$FETCHED" ]; then ok; else ng "root ADR 0427 I3: no job to read fails (exit code $CODE, fetched $FETCHED)"; fi
job_logs "$JD/all-cancelled.json"
if [ "$CODE" = 1 ] && [ -z "$FETCHED" ]; then ok; else ng "root ADR 0427 I1, I3: every job cancelled with no step fails, as none is read (exit code $CODE, fetched $FETCHED)"; fi
if grep -q "31	scripts-macos" "$WORK/out" && grep -q "32	verapdf" "$WORK/out"; then ok; else ng "root ADR 0427 I1, I3: the jobs cancelled with no step are written"; fi
job_logs "$JD/three.json" 21="$LT/empty.log" 22="$LT/empty.log" 23="$LT/empty.log"
if [ "$CODE" = 0 ] && [ "$FETCHED" = 21,22,23 ]; then ok; else ng "root ADR 0427 I2: every log fetched and no warning passes (exit code $CODE, fetched $FETCHED)"; fi

# the rows of warnings-allowed.tsv that docs/adr/0427 adds (I4, I5, I7)
run lw "$HERE/warnings-allowed.tsv" "$JD/restore-blob.txt"
expect "root ADR 0427 I4: the restore of an empty cache is allowed" 0 ""
run lw "$HERE/warnings-allowed.tsv" "$JD/restore-eof.txt"
expect "root ADR 0427 I5: another failure to restore is not allowed" 1
run lw "$HERE/warnings-allowed.tsv" "$JD/save.txt"
expect "root ADR 0427 I5: a failure to save is not allowed" 1
run lw "$HERE/warnings-allowed.tsv" "$JD/other.txt"
expect "root ADR 0427 I5: another ##[warning] is not allowed" 1
run lw "$HERE/warnings-allowed.tsv" "$JD/download.txt"
expect "root ADR 0427 I7: the runner retrying the download of an action from codeload.github.com is allowed" 0 ""
run lw "$HERE/warnings-allowed.tsv" "$JD/back-off.txt"
expect "root ADR 0427 I7: the back-off of the runner before it retries is allowed" 0 ""
run lw "$HERE/warnings-allowed.tsv" "$JD/download-elsewhere.txt"
expect "root ADR 0427 I5: a failed download of an action from elsewhere is not allowed" 1

# ---------------------------------------------------------------- same-key-instances.sh

same_key() { sh "$HERE/same-key-instances.sh" "$@"; }
: >"$WORK/in"
run same_key "$HERE/../.."
expect "root ADR 0898 I5: same-key-instances: the repository" 0
K=$WORK/same-key
mkdir -p "$K/modules/x/src/X" "$K/scripts/ci"
printf '# the fonts\nmodules/x/src/X/A.hs:SameKey Kept # functions\n' >"$K/scripts/ci/same-key-instances.txt"
cat >"$K/modules/x/src/X/A.hs" <<'EOF'
module X.A where

import Golem.Syntax.SameKey (SameKey (..))

-- instance SameKey Comment where
{- instance SameKey Block where {- nested -}
instance SameKey Block where -}
data Derived = Derived Int
  deriving stock (Generic)
  deriving anyclass (NFData, SameKey)

deriving anyclass instance SameKey Other

instance SameKey Kept where
  sameValue a b = number a == number b

instance (SameKey a) => Shown (T a) where
  shown = id
EOF
run same_key "$K"
expect "root ADR 0898 I5: same-key-instances: the allowed one, derived ones, comments and contexts" 0
# same_key_case NAME HEAD TEXT: A.hs is the allowed one, then TEXT; the script fails and names HEAD
same_key_case() {
  cp "$K/modules/x/src/X/A.hs" "$WORK/same-key-kept"
  printf '%s\n' "$3" >>"$K/modules/x/src/X/A.hs"
  run same_key "$K"
  expect "root ADR 0898 I5: same-key-instances: $1" 1
  if grep -qxF "same-key-instances: not in scripts/ci/same-key-instances.txt: modules/x/src/X/A.hs:$2" "$WORK/err"; then ok; else ng "same-key-instances: $1: $2 is named"; fi
  cp "$WORK/same-key-kept" "$K/modules/x/src/X/A.hs"
}
same_key_case "one not in the list" 'SameKey Added' '
instance SameKey Added where sameValue _ _ = True'
same_key_case "a head of several lines, qualified, with a pragma" '(Eq a) => S.SameKey (Added a)' '
instance {-# OVERLAPPING #-}
  (Eq a) =>
  S.SameKey (Added a)
  where
  sameValue _ _ = True'
same_key_case "a deriving newtype" 'deriving newtype (Eq, SameKey)' '
newtype Added = Added Int
  deriving newtype (Eq, SameKey)'
same_key_case "a deriving via" 'deriving (SameKey) via Int' '
newtype Added = Added Int
  deriving (SameKey) via Int'
printf 'modules/x/src/X/A.hs:SameKey Kept # functions\nmodules/x/src/X/A.hs:SameKey Gone # removed\n' >"$K/scripts/ci/same-key-instances.txt"
run same_key "$K"
expect "root ADR 0898 I5: same-key-instances: a listed one that is gone" 1
if grep -q 'modules/x/src/X/A.hs:SameKey Gone' "$WORK/err"; then ok; else ng "same-key-instances: the gone one is named"; fi

# ---------------------------------------------------------------- unsafe-io.sh

unsafe_io() { sh "$HERE/unsafe-io.sh" "$@"; }
: >"$WORK/in"
run unsafe_io "$HERE/../.."
expect "unsafe-io: the repository" 0
U=$WORK/unsafe
mkdir -p "$U/modules/x/src/X" "$U/scripts/ci"
printf 'modules/x/src/X/A.hs:kept # a reason\n' >"$U/scripts/ci/unsafe-io-allowed.txt"
cat >"$U/modules/x/src/X/A.hs" <<'EOF'
module X.A (kept, pure') where

import System.IO.Unsafe (unsafePerformIO)

-- | unsafePerformIO in a comment is not counted
kept :: Int -> Int
kept n = unsafePerformIO $ do
  pure n

pure' :: Int
pure' = 1 -- unsafePerformIO here neither
EOF
run unsafe_io "$U"
expect "unsafe-io: the allowed use, an import and comments" 0
cat >>"$U/modules/x/src/X/A.hs" <<'EOF'

added :: Int -> Int
added n =
  let k = unsafeDupablePerformIO (pure n)
   in k
EOF
run unsafe_io "$U"
expect "unsafe-io: a use not in the list" 1
if grep -q 'modules/x/src/X/A.hs:added' "$WORK/err"; then ok; else ng "unsafe-io: the new use is named"; fi
printf 'modules/x/src/X/A.hs:kept # a reason\nmodules/x/src/X/A.hs:added # another\nmodules/x/src/X/A.hs:gone # removed\n' >"$U/scripts/ci/unsafe-io-allowed.txt"
run unsafe_io "$U"
expect "unsafe-io: a listed use that is gone" 1
if grep -q 'modules/x/src/X/A.hs:gone' "$WORK/err"; then ok; else ng "unsafe-io: the gone use is named"; fi
# unsafe_case NAME USE TEXT: A.hs is the allowed kept, then TEXT; the
# script fails and names USE (docs/adr/0069)
unsafe_case() {
  printf 'modules/x/src/X/A.hs:kept # a reason\n' >"$U/scripts/ci/unsafe-io-allowed.txt"
  printf 'module X.A (kept) where\n\nkept :: Int -> Int\nkept n = unsafePerformIO (pure n)\n%s\n' "$3" >"$U/modules/x/src/X/A.hs"
  run unsafe_io "$U"
  expect "unsafe-io: $1" 1
  if grep -qxF "unsafe-io: not in scripts/ci/unsafe-io-allowed.txt: modules/x/src/X/A.hs:$2" "$WORK/err"; then ok; else ng "unsafe-io: $1: $2 is named"; fi
}
for name in unsafeInterleaveIO unsafeInterleaveST unsafeIOToST inlinePerformIO accursedUnutterablePerformIO; do
  unsafe_case "$name" other "other :: Int
other = $name x"
done
unsafe_case "a use after dashes in a string" other 'other :: Int
other = let _ = "--" in unsafePerformIO x'
unsafe_case "a use after an opening of a block comment in a string" other 'other :: Int
other = let _ = "{-" in unsafePerformIO x'
unsafe_case "a use after an escaped quote in a string" other 'other = let _ = "\"--" in unsafePerformIO x'
unsafe_case "a use after a quote in a character" other "other = let _ = ('\"', '-') in unsafePerformIO x"
unsafe_case "a quoted name" other "other = \$(varE 'unsafePerformIO)"
unsafe_case "a use after an operator of dashes" other 'other = a --> unsafePerformIO x'
unsafe_case "a use in an instance right after the allowed function" "instance Show T" 'instance Show T where show _ = unsafePerformIO x'
unsafe_case "a use in the body of an instance" "instance Show T" 'instance Show T where
  show _ = unsafePerformIO x'
# the cases that are not uses: a string with the name, a character, a
# primed name, a block comment opened in a string and closed later
printf 'modules/x/src/X/A.hs:kept # a reason\n' >"$U/scripts/ci/unsafe-io-allowed.txt"
cat >"$U/modules/x/src/X/A.hs" <<'EOF'
module X.A (kept) where

kept :: Int -> Int
kept n = unsafePerformIO (pure n)

other :: String
other = "unsafePerformIO" ++ ['\'', '"'] ++ "a \"{- b" ++ unsafePerformIO' ++ x'unsafePerformIO -- "
{- "unsafePerformIO -}
EOF
run unsafe_io "$U"
expect "unsafe-io: the name in a string, characters, primed names" 0

# ---------------------------------------------------------------- rts-capabilities.sh

rts_capabilities() { sh "$HERE/rts-capabilities.sh" "$@"; }
: >"$WORK/in"
run rts_capabilities "$HERE/../.."
expect "rts-capabilities: the repository" 0
Q=$WORK/capabilities
mkdir -p "$Q/modules/a/test" "$Q/modules/b"
# qcabal NAME TEXT: modules/NAME/NAME.cabal
qcabal() { printf '%s' "$2" >"$Q/modules/$1/$1.cabal"; }
qcabal a 'common rts
  ghc-options: -threaded "-with-rtsopts=-N -A64m"

library

executable a
  ghc-options: -threaded "-with-rtsopts=-N"

test-suite a-test
  import:           rts

test-suite a-plain
  ghc-options: -Wall
'
qcabal b 'test-suite b-test
  ghc-options: -threaded -rtsopts -with-rtsopts=-N -Wall
'
printf 'main = getNumCapabilities >>= print\n' >"$Q/modules/a/test/Main.hs"
run rts_capabilities "$Q"
expect "rts-capabilities: -N in quotes, unquoted, through a common stanza; no -threaded" 0
qcabal b 'test-suite b-test
  ghc-options: -threaded "-with-rtsopts=-N8"

executable b
  ghc-options: -threaded
'
run rts_capabilities "$Q"
expect "rts-capabilities: -threaded without -N" 1
if grep -qx 'modules/b/b.cabal: test-suite b-test' "$WORK/err" && grep -qx 'modules/b/b.cabal: executable b' "$WORK/err" && ! grep -q 'modules/a' "$WORK/err"; then ok; else ng "rts-capabilities: the components without -N are named"; fi
qcabal b 'library
'
printf 'main = setNumCapabilities 8\n' >"$Q/modules/a/test/Main.hs"
run rts_capabilities "$Q"
expect "rts-capabilities: a call of setNumCapabilities" 1
if grep -qx 'modules/a/test/Main.hs:1' "$WORK/err"; then ok; else ng "rts-capabilities: the call is named by file and line"; fi
printf 'main = pure ()\n' >"$Q/modules/a/test/Main.hs"
printf 'void change_capabilities(void) { setNumCapabilities(2); }\n' >"$Q/modules/a/startup.c"
run rts_capabilities "$Q"
expect "root ADR 0590 I1: native startup cannot change capabilities after initialization" 1
if grep -qx 'modules/a/startup.c:1' "$WORK/err"; then ok; else ng "rts-capabilities: the C call is named by file and line"; fi
rm "$Q/modules/a/startup.c"
# the forms that slipped past the check (docs/adr/0069); cabal 3.18.1 reads
# a field on the lines after its name and the names of sections and fields
# in any case, and GHC 9.10.3 keeps the last -with-rtsopts only
printf 'main = pure ()\n' >"$Q/modules/a/test/Main.hs"
qcabal a 'library
'
# rts_case NAME CODE TEXT [COMPONENT]: modules/b/b.cabal is TEXT; with
# COMPONENT, stderr names it
rts_case() {
  qcabal b "$3"
  run rts_capabilities "$Q"
  expect "rts-capabilities: $1" "$2"
  if [ $# -ge 4 ]; then
    if grep -qxF "modules/b/b.cabal: $4" "$WORK/err"; then ok; else ng "rts-capabilities: $1: $4 is named"; fi
  fi
}
rts_case "-threaded on the line after ghc-options" 1 'executable b
  ghc-options:
    -Wall
    -threaded
' "executable b"
rts_case "a section name in capitals" 1 'Executable b
  ghc-options: -threaded
' "Executable b"
rts_case "a field name in capitals" 1 'executable b
  GHC-Options: -threaded
' "executable b"
rts_case "-N in the first -with-rtsopts, not in the last" 1 'executable b
  ghc-options: -threaded "-with-rtsopts=-N" "-with-rtsopts=-A64m"
' "executable b"
rts_case "-N in the first ghc-options, not in the last" 1 'executable b
  ghc-options: -threaded "-with-rtsopts=-N"
  ghc-options: "-with-rtsopts=-A64m"
' "executable b"
# the value of the last -with-rtsopts starts with -N; other options of
# the RTS may follow it (docs/adr/0249)
rts_case "-with-rtsopts that starts with -N, followed by -A64m" 0 'executable b
  ghc-options: -threaded "-with-rtsopts=-N -A64m"
'
rts_case "-with-rtsopts with -N after another option" 1 'executable b
  ghc-options: -threaded "-with-rtsopts=-A64m -N"
' "executable b"
rts_case "-with-rtsopts without -N" 1 'executable b
  ghc-options: -threaded -with-rtsopts="-A64m -qg"
' "executable b"
rts_case "-N in the common stanza, replaced by the component" 1 'common rts
  ghc-options: -threaded "-with-rtsopts=-N"

executable b
  import: rts
  ghc-options: "-with-rtsopts=-A64m"
' "executable b"
rts_case "-threaded only in a common stanza" 1 'common rts
  ghc-options: -threaded

test-suite b-test
  import: rts
' "test-suite b-test"
rts_case "-threaded and -N on the lines after ghc-options" 0 'common rts
  ghc-options:
    -threaded
    "-with-rtsopts=-N"

executable b
  ghc-options:
    -threaded
    "-with-rtsopts=-A64m" "-with-rtsopts=-N -A64m"

Test-Suite b-test
  Import: rts
'

# ---------------------------------------------------------------- suite-timeout.sh

# GNU timeout is on the runners; macOS has none unless coreutils is installed
R748_ST_AVAIL=0
if command -v timeout >/dev/null 2>&1; then R748_ST_AVAIL=1; fi
case "$(script_scope_action linux-tool "$R748_ST_AVAIL")" in
run)
  # without the table of limits, as by hand (docs/adr ADR 0292)
  suite_timeout() { SUITE_TIMEOUT=1 SUITE_LIMITS= sh "$HERE/suite-timeout.sh" "$@"; }
  : >"$WORK/in"
  run suite_timeout true
  expect "suite-timeout: a suite that passes" 0
  # the seconds of each suite that finished, one line on stderr, to choose
  # the suites of each runner of the tests (docs/adr/0244)
  if [ "$(wc -l <"$WORK/err" | tr -d ' ')" = 1 ] && grep -Eqx 'true: finished in [0-9]+ seconds' "$WORK/err"; then ok; else ng "suite-timeout: the seconds of a suite that passed are one line"; fi
  run suite_timeout sh -c 'exit 3'
  expect "suite-timeout: a suite that fails keeps its exit code" 3
  if [ "$(wc -l <"$WORK/err" | tr -d ' ')" = 1 ] && grep -Eqx 'sh: finished in [0-9]+ seconds' "$WORK/err"; then ok; else ng "suite-timeout: the seconds of a suite that failed are one line"; fi
  run suite_timeout sleep 30
  expect "suite-timeout: a suite that does not finish is stopped" 124
  if grep -qx 'sleep: did not finish in 1 seconds' "$WORK/err" && ! grep -q 'finished in' "$WORK/err"; then ok; else ng "suite-timeout: the suite that did not finish is named, without seconds"; fi

  # the limits of scripts/ci/testdata/suite-limits/limits.tsv (docs/adr ADR
  # 0292, root ADR 0532): golem-x-test is a suite that exits with $ST_CODE
  # and says it ran; date gives the times of a list, one per call, so that
  # nothing sleeps
  ST=$WORK/suite-limits-wrapper
  mkdir -p "$ST/bin"
  printf '#!/bin/sh\necho ran >>"%s/ran"\nexit "${ST_CODE:-0}"\n' "$ST" >"$ST/golem-x-test"
  cp "$ST/golem-x-test" "$ST/golem-y-test"
  chmod +x "$ST/golem-x-test" "$ST/golem-y-test"
  printf '#!/bin/sh\nhead -n 1 "%s/times"\ntail -n +2 "%s/times" >"%s/times.next"\nmv "%s/times.next" "%s/times"\n' "$ST" "$ST" "$ST" "$ST" "$ST" >"$ST/bin/date"
  chmod +x "$ST/bin/date"
  # st_run CODE START END PROGRAM...: the suite exits with CODE, and runs
  # from START to END, on the runner of the cloud ST_CLOUD (aws unless given)
  # with the table ST_LIMITS (limits.tsv unless given)
  st_run() {
    printf '%s\n%s\n' "$2" "$3" >"$ST/times"
    rm -f "$ST/ran"
    code=$1
    shift 3
    run env PATH="$ST/bin:$PATH" ST_CODE="$code" RUNNER_CLOUD="${ST_CLOUD:-aws}" SUITE_LIMITS="${ST_LIMITS:-$HERE/testdata/suite-limits/limits.tsv}" sh "$HERE/suite-timeout.sh" "$@"
  }
  st_run 0 100 110 "$ST/golem-x-test"
  expect "suite-timeout: L1 a suite of exactly its limit keeps its exit code" 0
  if [ "$(cat "$WORK/err")" = "golem-x-test: finished in 10 seconds" ]; then ok; else ng "suite-timeout: L1 a suite within its limit says its seconds alone"; fi
  st_run 3 100 110 "$ST/golem-x-test"
  expect "suite-timeout: L1 a failing suite within its limit keeps its exit code" 3
  st_run 0 100 111 "$ST/golem-x-test"
  expect "suite-timeout: L2 a passing suite one second over its limit fails" 1
  if [ "$(cat "$WORK/err")" = "golem-x-test: finished in 11 seconds, over its limit of 10 seconds (scripts/ci/suite-limits.tsv)" ]; then ok; else ng "suite-timeout: L2 the line of the limit"; fi
  st_run 1 100 111 "$ST/golem-x-test"
  if [ "$CODE" = 1 ] && grep -qxF "golem-x-test: finished in 11 seconds, over its limit of 10 seconds (scripts/ci/suite-limits.tsv)" "$WORK/err"; then ok; else ng "suite-timeout: L2 a failing suite over its limit keeps its exit code 1, with the line of the limit"; fi
  st_run 3 100 111 "$ST/golem-x-test"
  if [ "$CODE" = 3 ] && grep -qF "over its limit of 10 seconds" "$WORK/err"; then ok; else ng "suite-timeout: L2 a failing suite over its limit keeps its exit code 3"; fi
  printf '100\n200\n' >"$ST/times"
  rm -f "$ST/ran"
  run env PATH="$ST/bin:$PATH" SUITE_LIMITS= sh "$HERE/suite-timeout.sh" "$ST/golem-y-test"
  if [ "$CODE" = 0 ] && [ -e "$ST/ran" ] && [ "$(cat "$WORK/err")" = "golem-y-test: finished in 100 seconds" ]; then ok; else ng "suite-timeout: an empty SUITE_LIMITS puts no limit"; fi
  run env SUITE_TIMEOUT=1 RUNNER_CLOUD=aws SUITE_LIMITS="$HERE/testdata/suite-limits/limits.tsv" sh "$HERE/suite-timeout.sh" sleep 30
  if [ "$CODE" = 124 ] && grep -qx 'sleep: did not finish in 1 seconds' "$WORK/err" && ! grep -q 'over its limit' "$WORK/err"; then ok; else ng "suite-timeout: L6 SUITE_TIMEOUT stops a suite whatever its limit"; fi

  # root ADR 0532 I1: the limit is the row of the architecture, the cloud and
  # the suite; without it, the largest row of the architecture and the
  # suite; without any, the suite does not run, and fails. The table has a
  # larger row on another architecture, which never counts.
  A=$(uname -m)
  printf '# a comment\n%s\taws\tgolem-x-test\t176\n%s\tazure\tgolem-x-test\t280\nnot-%s\tazure\tgolem-x-test\t999\nnot-%s\taws\tgolem-y-test\t50\n' "$A" "$A" "$A" "$A" >"$ST/i1.tsv"
  printf '%s\taws\tgolem-x-test\t176\n' "$A" >"$ST/i1-aws.tsv"
  # i1 CLOUD TABLE LIMIT: the suite of 1000 seconds is over the limit LIMIT
  i1() {
    ST_CLOUD=$1 ST_LIMITS=$2 st_run 0 0 1000 "$ST/golem-x-test"
    if [ "$CODE" = 1 ] && [ -e "$ST/ran" ] && [ "$(cat "$WORK/err")" = "golem-x-test: finished in 1000 seconds, over its limit of $3 seconds (scripts/ci/suite-limits.tsv)" ]; then ok; else ng "suite-timeout: root ADR 0532 I1 on $1 with $(basename "$2") the limit is $3"; fi
  }
  i1 aws "$ST/i1.tsv" 176
  i1 azure "$ST/i1.tsv" 280
  i1 other "$ST/i1.tsv" 280
  i1 gcp "$ST/i1.tsv" 280
  i1 azure "$ST/i1-aws.tsv" 176
  i1 other "$ST/i1-aws.tsv" 176
  ST_CLOUD=aws ST_LIMITS=$ST/i1.tsv st_run 0 100 101 "$ST/golem-y-test"
  if [ "$CODE" = 1 ] && [ ! -e "$ST/ran" ] && [ "$(cat "$WORK/err")" = "golem-y-test: no limit in scripts/ci/suite-limits.tsv" ]; then ok; else ng "suite-timeout: root ADR 0532 I1 a suite without a row of its architecture does not run, and fails"; fi
  ST_CLOUD=aws st_run 0 100 101 "$ST/golem-y-test"
  if [ "$CODE" = 1 ] && [ ! -e "$ST/ran" ] && [ "$(cat "$WORK/err")" = "golem-y-test: no limit in scripts/ci/suite-limits.tsv" ]; then ok; else ng "suite-timeout: root ADR 0532 I1 a suite without any row does not run, and fails"; fi
  ;;
skip)
  skip 23 "suite-timeout (no timeout command)"
  ;;
fail)
  ng "suite-timeout (no timeout command)"
  ;;
omit) ;;
esac

# ---------------------------------------------------------------- runner-cloud.sh
# root ADR 0532 I2: one line, aws, azure or other

# rc VENDOR RUNNER_CLOUD: runner-cloud.sh with the sys_vendor VENDOR (none
# when VENDOR is -) and RUNNER_CLOUD (unset when -)
RC=$WORK/runner-cloud
mkdir -p "$RC"
rc() {
  rm -f "$RC/sys_vendor"
  [ "$1" = - ] || printf '%s\n' "$1" >"$RC/sys_vendor"
  if [ "$2" = - ]; then
    run env -u RUNNER_CLOUD RUNNER_CLOUD_SYS_VENDOR="$RC/sys_vendor" sh "$HERE/runner-cloud.sh"
  else
    run env RUNNER_CLOUD="$2" RUNNER_CLOUD_SYS_VENDOR="$RC/sys_vendor" sh "$HERE/runner-cloud.sh"
  fi
}
: >"$WORK/in"
for case in "Amazon EC2|-|aws" "Microsoft Corporation|-|azure" "QEMU|-|other" "|-|other" "-|-|other" \
  "Amazon EC2||aws" "Amazon EC2|aws|aws" "Amazon EC2|azure|azure" "Microsoft Corporation|aws|aws" \
  "Amazon EC2|other|other" "Amazon EC2|gcp|other" "-|AWS|other" "-|azure azure|other"; do
  vendor=${case%%|*}
  rest=${case#*|}
  cloud=${rest%%|*}
  want=${rest#*|}
  rc "$vendor" "$cloud"
  expect "runner-cloud: root ADR 0532 I2 sys_vendor '$vendor' and RUNNER_CLOUD '$cloud' give $want" 0 "$want"
done

# ---------------------------------------------------------------- suite-limits.sh
# (docs/adr ADR 0292, root ADR 0532)

suite_limits() { sh "$HERE/suite-limits.sh" "$@"; }
SL=$WORK/suite-limits
mkdir -p "$SL"
# sl_lines ARCH CLOUD SECONDS...: lines of suite-timeout.sh of golem-a-test,
# with the architecture and the cloud before them
sl_lines() {
  a=$1 c=$2
  shift 2
  for s in "$@"; do printf '%s\t%s\t2026-11-10T00:00:00.0000000Z golem-a-test: finished in %s seconds\n' "$a" "$c" "$s"; done
}
# L5 the limit is max(10, ceil(2 m)): m = 0, 4.9, 5 and 5.1 give 10, 10, 10 and 11
for case in "0 10" "4.9 10" "5 10" "5.1 11" "7 14"; do
  set -- $case
  sl_lines x86_64 aws "$1" "$1" "$1" "$1" "$1" >"$WORK/in"
  run suite_limits
  if [ "$CODE" = 0 ] && grep -qxF "x86_64	aws	golem-a-test	$2" "$WORK/out"; then ok; else ng "suite-limits: L5 a median of $1 seconds gives a limit of $2"; fi
done
# L5 an even number of seconds: the mean of the two in the middle; an odd
# number: the middle; the order of the lines does not matter
sl_lines aarch64 azure 6 9 6 9 6 9 >"$WORK/in"
run suite_limits
if [ "$CODE" = 0 ] && grep -qxF "aarch64	azure	golem-a-test	15" "$WORK/out"; then ok; else ng "suite-limits: L5 the median of six is the mean of the two in the middle (7.5, a limit of 15)"; fi
sl_lines x86_64 azure 40 6 9 6 9 >"$WORK/in"
run suite_limits
if [ "$CODE" = 0 ] && grep -qxF "x86_64	azure	golem-a-test	18" "$WORK/out"; then ok; else ng "suite-limits: L5 the median of five is the one in the middle"; fi
# root ADR 0532 I5 each architecture, cloud and suite apart; the line of a
# suite over its limit counts; other lines, and the lines of the cloud
# other, do not
{
  sl_lines x86_64 aws 30 30 30 30 30
  sl_lines x86_64 azure 50 50 50 50 50
  sl_lines aarch64 azure 8 8 8 8 8
  sl_lines x86_64 other 1000 1000 1000 1000 1000
  for i in 1 2 3 4 5; do printf 'x86_64\taws\tgolem-b-test: finished in 12 seconds, over its limit of 10 seconds (scripts/ci/suite-limits.tsv)\n'; done
  printf 'x86_64\taws\tgolem-c-test: did not finish in 600 seconds\n'
  printf 'x86_64\taws\tsomething else\n'
} >"$WORK/in"
run suite_limits
if [ "$CODE" = 0 ] && [ "$(grep -v '^#' "$WORK/out")" = "aarch64	azure	golem-a-test	16
x86_64	aws	golem-a-test	60
x86_64	aws	golem-b-test	24
x86_64	azure	golem-a-test	100" ]; then ok; else ng "suite-limits: root ADR 0532 I5 one row for each architecture, cloud and suite, in order, without the cloud other"; fi
: >"$WORK/in"
run suite_limits
expect "suite-limits: no line, no table" 1

# root ADR 0532 I5 a row of fewer than 5 seconds is the largest of the row of
# --previous and the rows of the other clouds of the same architecture and
# suite that have 5 or more; without any, the table is not written
printf '# previous\nx86_64\taws\tgolem-a-test\t70\nx86_64\tazure\tgolem-a-test\t90\naarch64\tazure\tgolem-a-test\t40\nx86_64\taws\tgolem-gone-test\t10\n' >"$SL/previous.tsv"
# i5 NAME WANT ARGS...: the table of the lines of $WORK/in has the rows WANT
i5() {
  name=$1 want=$2
  shift 2
  run suite_limits "$@"
  if [ "$CODE" = 0 ] && [ "$(grep -v '^#' "$WORK/out")" = "$want" ]; then ok; else ng "suite-limits: root ADR 0532 I5 $name"; fi
}
{ sl_lines x86_64 aws 30 30 30 30 30; sl_lines x86_64 azure 50 50 50 50 50; sl_lines aarch64 azure 8 8 8 8 8; } >"$WORK/in"
i5 "5 seconds of each row: the medians, whatever --previous has" "aarch64	azure	golem-a-test	16
x86_64	aws	golem-a-test	60
x86_64	azure	golem-a-test	100" --previous "$SL/previous.tsv"
{ sl_lines x86_64 aws 30 30 30 30 30; sl_lines x86_64 azure 50 50 50 50; sl_lines aarch64 azure 8 8 8 8 8; } >"$WORK/in"
i5 "4 seconds of x86_64 azure: the row of --previous, larger than aws" "aarch64	azure	golem-a-test	16
x86_64	aws	golem-a-test	60
x86_64	azure	golem-a-test	90" --previous "$SL/previous.tsv"
{ sl_lines x86_64 aws 60 60 60 60 60; sl_lines x86_64 azure 50 50 50 50; sl_lines aarch64 azure 8 8 8 8 8; } >"$WORK/in"
i5 "4 seconds of x86_64 azure: the row of aws, larger than --previous" "aarch64	azure	golem-a-test	16
x86_64	aws	golem-a-test	120
x86_64	azure	golem-a-test	120" --previous "$SL/previous.tsv"
{ sl_lines x86_64 aws 30 30 30 30 30; sl_lines aarch64 azure 8 8 8 8 8; } >"$WORK/in"
i5 "no seconds of x86_64 azure: the row of --previous; a row of --previous of a suite not in the lines goes" "aarch64	azure	golem-a-test	16
x86_64	aws	golem-a-test	60
x86_64	azure	golem-a-test	90" --previous "$SL/previous.tsv"
{ sl_lines x86_64 aws 30 30 30 30 30; sl_lines x86_64 azure 50 50 50 50; sl_lines aarch64 azure 100 100 100 100 100; } >"$WORK/in"
i5 "4 seconds of x86_64 azure, without --previous: the row of aws, not of aarch64" "aarch64	azure	golem-a-test	200
x86_64	aws	golem-a-test	60
x86_64	azure	golem-a-test	60"
{ sl_lines x86_64 aws 30 30 30 30; sl_lines x86_64 azure 50 50 50 50; sl_lines aarch64 azure 8 8 8 8 8; } >"$WORK/in"
run suite_limits
if [ "$CODE" = 1 ] && [ ! -s "$WORK/out" ] && grep -qF 'golem-a-test on x86_64 aws' "$WORK/err" && grep -qF 'golem-a-test on x86_64 azure' "$WORK/err"; then ok; else ng "suite-limits: root ADR 0532 I5 rows of 4 seconds without --previous nor another row of 5 fail, and name the rows"; fi
run suite_limits --previous "$SL/no-such.tsv"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng "suite-limits: root ADR 0532 I5 a --previous that is not a file fails"; fi

# root ADR 0532 I4 --fetch writes the lines of the logs with the
# architecture of the runner and the cloud of the line Cloud: of each log;
# gh and curl are fakes that give one run of four jobs
FK=$WORK/fetch
mkdir -p "$FK/bin" "$FK/logs"
cat >"$FK/bin/gh" <<'FAKE'
#!/bin/sh
case "$1 $2" in
  "auth token") echo token ;;
  "run list") echo 1001 ;;
  "api repos/tett23/golem/actions/runs/1001/jobs?per_page=100")
    printf '11\tbuild (ubuntu-24.04, tests-driver-a)\n12\tbuild (ubuntu-24.04, tests-driver-b)\n13\tbuild (ubuntu-24.04-arm, tests-driver-a)\n14\tbuild (ubuntu-24.04-arm, tests-driver-b)\n' ;;
  *) echo "fake gh: $*" >&2; exit 1 ;;
esac
FAKE
cat >"$FK/bin/curl" <<FAKE
#!/bin/sh
out= url=
while [ \$# -gt 0 ]; do
  case "\$1" in -o) out=\$2; shift ;; https://*) url=\$1 ;; esac
  shift
done
id=\${url%/logs}
id=\${id##*/}
cp "$FK/logs/\$id.log" "\$out"
FAKE
chmod +x "$FK/bin/gh" "$FK/bin/curl"
# fk_log ID CLOUD SECONDS: the log of job ID, with the line Cloud: CLOUD unless CLOUD is -
fk_log() {
  {
    printf '\357\273\2772026-12-03T01:41:39.1700000Z Current runner version: 2.330.0\r\n'
    [ "$2" = - ] || printf '2026-12-03T01:41:39.1750187Z Cloud: %s\r\n' "$2"
    printf '2026-12-03T01:41:39.1749631Z Region: eastus\r\n'
    printf '2026-12-03T01:50:00.0000000Z golem-a-test: finished in %s seconds\r\n' "$3"
    printf '2026-12-03T01:50:01.0000000Z Cloud: AWS in a test\r\n'
  } >"$FK/logs/$1.log"
}
fk_log 11 Azure 50
fk_log 12 AWS 30
fk_log 13 - 8
fk_log 14 GCP 9
: >"$WORK/in"
run env PATH="$FK/bin:$PATH" GH_REPO=tett23/golem sh "$HERE/suite-limits.sh" --fetch 1
tr -d '\r' <"$WORK/out" | sed 's/	[^	]*golem-a-test: finished in \([0-9]*\) seconds$/	\1/' >"$FK/got"
if [ "$CODE" = 0 ] && [ "$(cat "$FK/got")" = "x86_64	azure	50
x86_64	aws	30
aarch64	other	8
aarch64	other	9" ]; then ok; else ng "suite-limits: root ADR 0532 I4 --fetch writes the cloud of the line Cloud: (AWS aws, Azure azure, another or none other)"; fi
# the lines of --fetch make the table, without the cloud other
cp "$WORK/out" "$WORK/in"
run suite_limits
if [ "$CODE" = 1 ] && [ ! -s "$WORK/out" ]; then ok; else ng "suite-limits: root ADR 0532 I4 the lines of --fetch of 1 run make no table"; fi

# root ADR 0532 I3 every suite of test-suites.sh has exactly one row on each
# of x86_64 aws, x86_64 azure and aarch64 azure, and the table no other row
mkdir -p "$SL/modules/golem-p" "$SL/modules/golem-driver"
printf 'cabal-version: 3.0\nname: golem-p\n\ntest-suite golem-p-test\n  type: exitcode-stdio-1.0\n' >"$SL/modules/golem-p/golem-p.cabal"
printf 'cabal-version: 3.0\nname: golem-driver\n\ntest-suite golem-driver-test\n  type: exitcode-stdio-1.0\n' >"$SL/modules/golem-driver/golem-driver.cabal"
printf '# a comment\nx86_64\taws\tgolem-p-test\t10\nx86_64\tazure\tgolem-p-test\t10\naarch64\tazure\tgolem-p-test\t10\nx86_64\taws\tgolem-driver-test\t20\nx86_64\tazure\tgolem-driver-test\t30\naarch64\tazure\tgolem-driver-test\t20\n' >"$SL/good.tsv"
: >"$WORK/in"
run suite_limits --check "$SL/good.tsv" "$SL/modules"
expect "suite-limits: root ADR 0532 I3 a table with one row for each suite and each of the three" 0
# i3 NAME SUITE TABLE: --check of TABLE fails and names SUITE
i3() {
  run suite_limits --check "$3" "$SL/modules"
  if [ "$CODE" = 1 ] && grep -qF "$2" "$WORK/err"; then ok; else ng "suite-limits: root ADR 0532 I3 $1"; fi
}
for row in "x86_64	aws" "x86_64	azure" "aarch64	azure"; do
  grep -vF "$row	golem-p-test" "$SL/good.tsv" >"$SL/missing.tsv"
  i3 "a suite without its row on $row fails" golem-p-test "$SL/missing.tsv"
done
{ cat "$SL/good.tsv"; printf 'x86_64\tazure\tgolem-p-test\t30\n'; } >"$SL/twice.tsv"
i3 "two rows of the same suite, architecture and cloud fail" golem-p-test "$SL/twice.tsv"
{ cat "$SL/good.tsv"; printf 'aarch64\taws\tgolem-p-test\t30\n'; } >"$SL/arm-aws.tsv"
i3 "a row of aarch64 aws fails" golem-p-test "$SL/arm-aws.tsv"
{ cat "$SL/good.tsv"; printf 'x86_64\tother\tgolem-p-test\t30\n'; } >"$SL/other.tsv"
i3 "a row of the cloud other fails" golem-p-test "$SL/other.tsv"
{ cat "$SL/good.tsv"; printf 'x86_64\taws\tgolem-gone-test\t30\n'; } >"$SL/extra.tsv"
i3 "a row without its suite fails" golem-gone-test "$SL/extra.tsv"
printf 'x86_64\tgolem-p-test\t10\naarch64\tgolem-p-test\t10\nx86_64\tgolem-driver-test\t20\naarch64\tgolem-driver-test\t20\n' >"$SL/three.tsv"
i3 "a table of three columns fails" golem-p-test "$SL/three.tsv"
run suite_limits --check
expect "suite-limits: root ADR 0532 I3 the table of the repository has every suite of test-suites.sh, once on each of the three" 0

# root ADR 0532 I6 --set ARCH CLOUD SUITE SECONDS TABLE: the row is
# max(10, ceil(2 t)); the rows of the other clouds of the same architecture
# and suite are max(their value, ceil(2 t r)), r their value over the old
# value of the row; no other row changes
printf '# a comment\nx86_64\taws\tgolem-a-test\t176\nx86_64\tazure\tgolem-a-test\t280\naarch64\tazure\tgolem-a-test\t300\nx86_64\taws\tgolem-b-test\t50\n' >"$SL/set.tsv"
# i6 ARCH CLOUD SECONDS AWS AZURE ARM: the rows of golem-a-test after --set
i6() {
  cp "$SL/set.tsv" "$SL/t.tsv"
  : >"$WORK/in"
  run suite_limits --set "$1" "$2" golem-a-test "$3" "$SL/t.tsv"
  printf '# a comment\nx86_64\taws\tgolem-a-test\t%s\nx86_64\tazure\tgolem-a-test\t%s\naarch64\tazure\tgolem-a-test\t%s\nx86_64\taws\tgolem-b-test\t50\n' "$4" "$5" "$6" >"$SL/want.tsv"
  if [ "$CODE" = 0 ] && cmp -s "$SL/t.tsv" "$SL/want.tsv"; then ok; else ng "suite-limits: root ADR 0532 I6 --set $1 $2 golem-a-test $3 gives $4, $5 and $6"; fi
}
i6 x86_64 aws 100 200 319 300
i6 x86_64 aws 50 100 280 300
i6 x86_64 azure 200 252 400 300
i6 x86_64 azure 100 176 200 300
i6 aarch64 azure 200 176 280 400
# t = 0, 4.9, 5 and 5.1 give 10, 10, 10 and 11, alone in its architecture
# and suite
for case in "0 10" "4.9 10" "5 10" "5.1 11" "71 142"; do
  set -- $case
  cp "$SL/set.tsv" "$SL/t.tsv"
  run suite_limits --set x86_64 aws golem-b-test "$1" "$SL/t.tsv"
  printf '# a comment\nx86_64\taws\tgolem-a-test\t176\nx86_64\tazure\tgolem-a-test\t280\naarch64\tazure\tgolem-a-test\t300\nx86_64\taws\tgolem-b-test\t%s\n' "$2" >"$SL/want.tsv"
  if [ "$CODE" = 0 ] && cmp -s "$SL/t.tsv" "$SL/want.tsv"; then ok; else ng "suite-limits: root ADR 0532 I6 --set of $1 seconds gives that row alone a limit of $2"; fi
done
# a row the table does not have changes nothing, and fails
for row in "x86_64 azure golem-b-test" "aarch64 aws golem-a-test" "x86_64 aws golem-c-test"; do
  set -- $row
  cp "$SL/set.tsv" "$SL/t.tsv"
  run suite_limits --set "$1" "$2" "$3" 20 "$SL/t.tsv"
  if [ "$CODE" != 0 ] && [ "$CODE" != 2 ] && cmp -s "$SL/t.tsv" "$SL/set.tsv" && grep -qF "$3" "$WORK/err"; then ok; else ng "suite-limits: root ADR 0532 I6 --set of $3 on $1 $2, not in the table, fails and changes nothing"; fi
done
# the old arguments without the cloud are a usage error
cp "$SL/set.tsv" "$SL/t.tsv"
run suite_limits --set x86_64 golem-a-test 20 "$SL/t.tsv"
if [ "$CODE" != 0 ] && cmp -s "$SL/t.tsv" "$SL/set.tsv"; then ok; else ng "suite-limits: root ADR 0532 I6 --set without the cloud fails and changes nothing"; fi

# ---------------------------------------------------------------- bg.sh
# (docs/adr/0037-ci-build-job-speedup.md)

export BG_DIR="$WORK/bg"
bg() { sh "$HERE/bg.sh" "$@"; }
: >"$WORK/in"
run bg start ok sh -c 'echo out; echo err >&2'
expect "bg: start" 0 ""
run bg wait ok
expect "bg: wait prints the output of the command" 0 "out
err"
run bg start three sh -c 'exit 3'
run bg wait three
expect "bg: wait exits with the code of the command" 3
run bg start slow sh -c 'sleep 1; echo done'
if [ "$CODE" = 0 ] && [ ! -f "$BG_DIR/slow.code" ]; then ok; else ng "bg: start returns while the command runs"; fi
run bg wait slow
expect "bg: wait waits for the command" 0 "done"
run bg start stdin cat
run bg wait stdin
expect "bg: the command reads no standard input" 0 ""
run bg wait never
expect "bg: wait for a name that was not started" 2
run bg start nothing
expect "bg: start without a command" 2
run bg start a/b true
expect "bg: a name with a slash" 2
run bg stop ok
expect "bg: an unknown subcommand" 2
run bg start .hidden true
expect "bg: a name that starts with a dot" 2
run bg start "" true
expect "bg: an empty name" 2
run bg wait ok extra
expect "bg: wait with more than a name" 2
# a name started again: wait waits for the new command, not the code of the old one
run bg start again sh -c 'exit 3'
run bg wait again
run bg start again sh -c 'sleep 1; echo second'
run bg wait again
expect "bg: a name started again is waited for anew" 0 "second"
unset BG_DIR

# ---------------------------------------------------------------- apt-install.sh

apt_install() { sh "$HERE/apt-install.sh" "$@"; }
: >"$WORK/in"
run apt_install
expect "apt-install: no package" 2
# each attempt is cut by timeout (root ADR 0522); GNU timeout is on the
# runners, macOS has none unless coreutils is installed
R748_APT_AVAIL=0
if command -v timeout >/dev/null 2>&1; then R748_APT_AVAIL=1; fi
case "$(script_scope_action linux-tool "$R748_APT_AVAIL")" in
run)
# a fake sudo on PATH records each command and what it read; FAIL_ON makes that command fail
mkdir -p "$WORK/fakebin"
cat >"$WORK/fakebin/sudo" <<'FAKE'
#!/bin/sh
case "$1" in debconf-set-selections) printf '%s: %s\n' "$*" "$(cat)" ;; *) printf '%s\n' "$*" ;; esac >>"$SUDO_LOG"
[ "$*" != "${FAIL_ON-}" ]
FAKE
chmod +x "$WORK/fakebin/sudo"
export SUDO_LOG="$WORK/sudo.log"
: >"$SUDO_LOG"
run env PATH="$WORK/fakebin:$PATH" sh "$HERE/apt-install.sh" qpdf epubcheck
expect "apt-install: installs the packages" 0
if [ "$(cat "$SUDO_LOG")" = "debconf-set-selections: man-db man-db/auto-update boolean false
apt-get -o Acquire::http::Timeout=30 -o Acquire::Retries=3 update
apt-get -o Acquire::http::Timeout=30 -o Acquire::Retries=3 install -y --no-install-recommends qpdf epubcheck" ]; then ok; else
  ng "apt-install: man-db is not updated, then update, then install without recommends, each with a timeout of 30 seconds and 3 retries"
  sed 's/^/  sudo: /' "$SUDO_LOG"
fi
: >"$SUDO_LOG"
run env PATH="$WORK/fakebin:$PATH" FAIL_ON="apt-get -o Acquire::http::Timeout=30 -o Acquire::Retries=3 update" sh "$HERE/apt-install.sh" qpdf
expect "apt-install: a failed update fails" 1
if ! grep -q 'apt-get install' "$SUDO_LOG"; then ok; else ng "apt-install: nothing is installed after a failed update"; fi
unset SUDO_LOG

# root ADR 0522: the pair of update and install is cut by timeout and tried
# up to 3 times, with dpkg --configure -a before the 2nd and the 3rd. This
# fake sudo makes the Nth update hang (sleep past the attempt), fail or
# pass, by the Nth word of APT_PLAN; APT_INSTALL_ATTEMPT_SECONDS cuts the
# attempt in 1 second instead of 80
mkdir -p "$WORK/aptbin"
cat >"$WORK/aptbin/sudo" <<'FAKE'
#!/bin/sh
case "$1" in debconf-set-selections) cat >/dev/null ;; esac
printf '%s\n' "$*" >>"$SUDO_LOG"
case "$*" in
  *" update")
    n=$(($(cat "$APT_COUNT") + 1))
    echo "$n" >"$APT_COUNT"
    set -- $APT_PLAN
    shift $((n - 1))
    case "$1" in hang) sleep 5; exit 1 ;; fail) exit 100 ;; esac ;;
esac
exit 0
FAKE
chmod +x "$WORK/aptbin/sudo"
# apt_plan PLAN: runs apt-install.sh qpdf with the fake sudo and the plan
apt_plan() {
  : >"$WORK/sudo.log"
  echo 0 >"$WORK/apt.count"
  run env PATH="$WORK/aptbin:$PATH" SUDO_LOG="$WORK/sudo.log" APT_COUNT="$WORK/apt.count" APT_PLAN="$1" \
    APT_INSTALL_ATTEMPT_SECONDS=1 sh "$HERE/apt-install.sh" qpdf
}
# apt_attempts NAME COUNT DPKG ERR: the number of updates, of the runs of
# dpkg --configure -a, and the stderr of the last run
apt_attempts() {
  if [ "$(cat "$WORK/apt.count")" = "$2" ] &&
    [ "$(grep -c -x 'dpkg --configure -a' "$WORK/sudo.log")" = "$3" ] &&
    [ "$(cat "$WORK/err")" = "$4" ]; then ok; else
    ng "$1 (attempts $(cat "$WORK/apt.count"), expected $2)"
    sed 's/^/  sudo: /' "$WORK/sudo.log"
  fi
}
apt_plan "ok"
expect "root ADR 0522 I3: the first attempt passes" 0
apt_attempts "root ADR 0522 I3: one attempt and no line on stderr" 1 0 ""
apt_plan "hang ok"
expect "root ADR 0522 I1: the first attempt hangs" 0
apt_attempts "root ADR 0522 I1: the second attempt passes after dpkg --configure -a" 2 1 "apt-install.sh: attempt 2 of 3 succeeded"
apt_plan "hang hang ok"
expect "root ADR 0522 I1: the first two attempts hang" 0
apt_attempts "root ADR 0522 I1: the third attempt passes" 3 2 "apt-install.sh: attempt 3 of 3 succeeded"
apt_plan "fail ok"
expect "root ADR 0522 I1: the first attempt fails without hanging" 0
apt_attempts "root ADR 0522 I1: the second attempt passes after a failure" 2 1 "apt-install.sh: attempt 2 of 3 succeeded"
apt_plan "hang fail hang"
if [ "$CODE" != 0 ]; then ok; else ng "root ADR 0522 I2: three failed attempts fail"; fi
apt_attempts "root ADR 0522 I2: no fourth attempt" 3 2 "apt-install.sh: all 3 attempts failed"
if ! grep -q ' install ' "$WORK/sudo.log"; then ok; else ng "root ADR 0522 I2: nothing is installed after three failed updates"; fi
apt_plan "fail fail fail"
expect "root ADR 0522 I2: three failures keep the exit code of apt-get" 100
  ;;
skip)
  skip 16 "apt-install (no timeout command)"
  ;;
fail)
  ng "apt-install (no timeout command)"
  ;;
omit) ;;
esac

# ---------------------------------------------------------------- fetch-url.sh
# (docs/adr/0243): a fake curl on PATH records its arguments, fails
# FAKE_FAILS times with the exit code FAKE_CODE, then writes FAKE_FILE to
# the file of -o; a fake sleep records its seconds and does not sleep

FU=$WORK/fetch-url
mkdir -p "$FU/bin"
cat >"$FU/bin/curl" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$FU_LOG"
n=$(($(cat "$FU_COUNT" 2>/dev/null || echo 0) + 1))
echo "$n" >"$FU_COUNT"
out=
while [ $# -gt 0 ]; do
  case "$1" in -o) out=$2; shift ;; esac
  shift
done
# a failed transfer may leave a partial file
if [ "$n" -le "${FAKE_FAILS:-0}" ]; then printf 'partial' >"$out"; exit "${FAKE_CODE:-22}"; fi
cp "$FAKE_FILE" "$out"
FAKE
cat >"$FU/bin/sleep" <<'FAKE'
#!/bin/sh
printf '%s\n' "$1" >>"$FU_SLEEPS"
FAKE
chmod +x "$FU/bin/curl" "$FU/bin/sleep"
printf 'the archive\n' >"$FU/good"
: >"$FU/empty"
fu_sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
FU_SHA=$(fu_sha "$FU/good")
FU_EMPTY_SHA=$(fu_sha "$FU/empty")
export FU_LOG="$FU/curl.log" FU_COUNT="$FU/count" FU_SLEEPS="$FU/sleeps"
# fetch_url ENV... -- ARG...: runs fetch-url.sh with the fakes, after
# clearing the records of the fakes and the downloads
fu_reset() { rm -rf "$FU/d"; : >"$FU_LOG"; : >"$FU_SLEEPS"; rm -f "$FU_COUNT"; }
fetch_url() { env PATH="$FU/bin:$PATH" FAKE_FILE="${FAKE_FILE:-$FU/good}" "$@"; }
fu_calls() { wc -l <"$FU_LOG" | tr -d ' '; }
fu_sleeps() { tr '\n' ' ' <"$FU_SLEEPS" | sed 's/ $//'; }
fu_none() { [ ! -e "$FU/d/a.tar.gz" ] && [ ! -e "$FU/d/a.tar.gz.part" ]; }
URL1=https://example.org/1/a.tar.gz
URL2=https://example.org/2/a.tar.gz
: >"$WORK/in"

run sh "$HERE/fetch-url.sh"
expect "fetch-url: no argument is a usage error" 2
run sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA"
expect "fetch-url: no URL is a usage error" 2
if grep -qF 'usage: fetch-url.sh FILE SHA256 URL [URL...]' "$WORK/err"; then ok; else ng "fetch-url: the usage is written"; fi

# I1, I2: a FILE of the SHA-256 is used, and curl is not called
fu_reset
mkdir -p "$FU/d"
cp "$FU/good" "$FU/d/a.tar.gz"
run fetch_url sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 0 ] && [ "$(fu_sha "$FU/d/a.tar.gz")" = "$FU_SHA" ]; then ok; else ng "fetch-url: a FILE of the SHA-256 is not fetched (I1, I2)"; fi
# a FILE of another SHA-256 is fetched again
fu_reset
mkdir -p "$FU/d"
printf 'old\n' >"$FU/d/a.tar.gz"
run fetch_url sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 1 ] && [ "$(fu_sha "$FU/d/a.tar.gz")" = "$FU_SHA" ]; then ok; else ng "fetch-url: a FILE of another SHA-256 is fetched again (I1)"; fi
# a FILE.part alone is fetched again and overwritten
fu_reset
mkdir -p "$FU/d"
printf 'half' >"$FU/d/a.tar.gz.part"
run fetch_url sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_sha "$FU/d/a.tar.gz")" = "$FU_SHA" ] && [ ! -e "$FU/d/a.tar.gz.part" ]; then ok; else ng "fetch-url: a FILE.part left is fetched again"; fi
# the directory of FILE is made
fu_reset
run fetch_url sh "$HERE/fetch-url.sh" "$FU/d/x/y/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_sha "$FU/d/x/y/a.tar.gz")" = "$FU_SHA" ]; then ok; else ng "fetch-url: the directory of FILE is made"; fi
# the arguments of curl
if grep -qF -- "--proto =https --tlsv1.2 -fsSL --connect-timeout 30 --max-time 120 -o $FU/d/x/y/a.tar.gz.part $URL1" "$FU_LOG"; then ok; else ng "fetch-url: curl has --proto =https, --tlsv1.2, --connect-timeout 30 and --max-time 120"; fi
run fetch_url FETCH_MAX_TIME=7 sh "$HERE/fetch-url.sh" "$FU/d/z/a.tar.gz" "$FU_SHA" "$URL1"
if grep -qF -- "--max-time 7 " "$FU_LOG"; then ok; else ng "fetch-url: FETCH_MAX_TIME sets --max-time"; fi

# I3: the attempts and the waits
fu_reset
run fetch_url FETCH_ATTEMPTS=3 FETCH_WAITS="1 2" FAKE_FAILS=2 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 3 ] && [ "$(fu_sleeps)" = "1 2" ] && [ "$(fu_sha "$FU/d/a.tar.gz")" = "$FU_SHA" ]; then ok; else ng "fetch-url: two failures and a success in three attempts, after waits of 1 and 2 (I1, I3)"; fi
if [ "$(grep -c "^fetch-url: $URL1: curl exited with 22" "$WORK/err")" = 2 ] && grep -qF 'next in 2 seconds' "$WORK/err"; then ok; else ng "fetch-url: each failed attempt says the URL, the exit code of curl and the next wait (I3)"; fi
fu_reset
run fetch_url FETCH_ATTEMPTS=3 FETCH_WAITS="1 2" FAKE_FAILS=3 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 1 ] && [ "$(fu_calls)" = 3 ] && [ "$(fu_sleeps)" = "1 2" ] && fu_none; then ok; else ng "fetch-url: three failures in three attempts fail, and leave no FILE nor FILE.part (I3)"; fi
fu_reset
mkdir -p "$FU/d"
printf 'old\n' >"$FU/d/a.tar.gz"
run fetch_url FETCH_WAITS=0 FAKE_FAILS=3 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 1 ] && [ "$(fu_calls)" = 3 ] && fu_none; then ok; else ng "fetch-url: a FILE of another SHA-256 is gone when every attempt fails (I3)"; fi
fu_reset
run fetch_url FETCH_WAITS=5 FAKE_FAILS=2 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 3 ] && [ "$(fu_sleeps)" = "5 5" ]; then ok; else ng "fetch-url: three attempts by default, and the last wait is used again (I3)"; fi
fu_reset
run fetch_url FETCH_WAITS="1 2 3" FAKE_FAILS=2 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_sleeps)" = "1 2" ]; then ok; else ng "fetch-url: the waits in their order, as many as needed (I3)"; fi
fu_reset
run fetch_url FETCH_WAITS="" FAKE_FAILS=1 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_sleeps)" = 0 ]; then ok; else ng "fetch-url: no wait is a wait of 0 seconds (I3)"; fi
fu_reset
run fetch_url FAKE_FAILS=2 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_sleeps)" = "10 30" ]; then ok; else ng "fetch-url: the waits are 10 and 30 seconds by default (I3)"; fi
fu_reset
run fetch_url FETCH_ATTEMPTS=1 FAKE_FAILS=1 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 1 ] && [ "$(fu_calls)" = 1 ] && [ ! -s "$FU_SLEEPS" ] && fu_none; then ok; else ng "fetch-url: one attempt that fails does not wait (I3)"; fi
fu_reset
run fetch_url FETCH_ATTEMPTS=2 FETCH_WAITS=1 FAKE_FAILS=1 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 2 ] && [ "$(fu_sleeps)" = 1 ]; then ok; else ng "fetch-url: one failure in two attempts (I3)"; fi
for c in 22 56 28 6; do
  fu_reset
  run fetch_url FETCH_WAITS=0 FAKE_FAILS=1 FAKE_CODE=$c sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
  if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 2 ] && grep -qF "curl exited with $c " "$WORK/err"; then ok; else ng "fetch-url: the exit code $c of curl is retried (I3)"; fi
done
for v in 0 x; do
  run fetch_url FETCH_ATTEMPTS=$v sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
  expect "fetch-url: FETCH_ATTEMPTS=$v is a usage error" 2
done
run fetch_url FETCH_WAITS="1 x" sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
expect "fetch-url: a wait that is not an integer is a usage error" 2

# I4: a file of another SHA-256 is not retried
fu_reset
run fetch_url FAKE_FILE="$FU/empty" sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1" "$URL2"
if [ "$CODE" = 1 ] && [ "$(fu_calls)" = 1 ] && [ ! -s "$FU_SLEEPS" ] && fu_none; then ok; else ng "fetch-url: an empty file of another SHA-256 fails at once, and leaves no FILE nor FILE.part (I4)"; fi
if grep -qF "$FU_EMPTY_SHA" "$WORK/err" && grep -qF "expected $FU_SHA" "$WORK/err"; then ok; else ng "fetch-url: the actual and the expected SHA-256 are written (I4)"; fi
printf 'replaced\n' >"$FU/replaced"
fu_reset
run fetch_url FAKE_FILE="$FU/replaced" sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 1 ] && [ "$(fu_calls)" = 1 ] && fu_none && grep -qF "$(fu_sha "$FU/replaced")" "$WORK/err"; then ok; else ng "fetch-url: a replaced file fails at once (I4)"; fi
fu_reset
mkdir -p "$FU/d"
printf 'old\n' >"$FU/d/a.tar.gz"
run fetch_url FAKE_FILE="$FU/replaced" sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1"
if [ "$CODE" = 1 ] && [ "$(fu_calls)" = 1 ] && fu_none; then ok; else ng "fetch-url: a FILE of another SHA-256 is gone when the fetched file does not match (I4)"; fi

# I5: the URLs in their order, until one answers
fu_reset
run fetch_url FAKE_FAILS=1 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1" "$URL2"
if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 2 ] && sed -n 1p "$FU_LOG" | grep -qF "$URL1" && sed -n 2p "$FU_LOG" | grep -qF "$URL2" && [ ! -s "$FU_SLEEPS" ]; then ok; else ng "fetch-url: the second URL is tried in the same attempt when the first fails (I5)"; fi
fu_reset
run fetch_url sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1" "$URL2"
if [ "$CODE" = 0 ] && [ "$(fu_calls)" = 1 ] && ! grep -qF "$URL2" "$FU_LOG"; then ok; else ng "fetch-url: the URLs after the one that answered are not tried (I5)"; fi
fu_reset
run fetch_url FETCH_ATTEMPTS=3 FETCH_WAITS=0 FAKE_FAILS=6 sh "$HERE/fetch-url.sh" "$FU/d/a.tar.gz" "$FU_SHA" "$URL1" "$URL2"
if [ "$CODE" = 1 ] && [ "$(fu_calls)" = 6 ] && [ "$(fu_sleeps)" = "0 0" ] && fu_none; then ok; else ng "fetch-url: both URLs fail in each of the attempts (I3, I5)"; fi
unset FU_LOG FU_COUNT FU_SLEEPS

# ---------------------------------------------------------------- fetch-hlint.sh, fetch-nvim.sh, helix/test.sh
# (docs/adr/0009, docs/adr/0231, docs/adr/0243): the archive is fetched by
# scripts/ci/fetch-url.sh into third_party/downloads, and one there of the
# SHA-256 is unpacked without curl. A copy of each script in a fake root
# pins the SHA-256 of a small archive of the layout of the release; a fake
# uname answers x86-64 Linux, and a fake curl writes the archive. The fake
# hx of the archive of Helix answers --version, --grammar build (it writes
# the two .so) and --health, so that helix/test.sh runs to its end
FN=$WORK/fetch-nh
HV=$(sed -n 's/^VERSION=//p' "$HERE/../../tools/editors/helix/test.sh")
HX=helix-$HV-x86_64-linux
mkdir -p "$FN/bin" "$FN/src/hlint-3.10/data" "$FN/src/nvim-linux-x86_64/bin" "$FN/src/$HX/runtime"
printf '#!/bin/sh\necho "HLint v3.10"\n' >"$FN/src/hlint-3.10/hlint"
: >"$FN/src/hlint-3.10/data/hlint.yaml"
printf '#!/bin/sh\necho "NVIM v%s"\n' "$(sed -n 's/^VERSION=//p' "$HERE/../../tools/editors/fetch-nvim.sh")" >"$FN/src/nvim-linux-x86_64/bin/nvim"
cat >"$FN/src/$HX/hx" <<FAKE
#!/bin/sh
case "\$1" in
  --version) echo "helix $HV (fake)" ;;
  --grammar) mkdir -p "\$HOME/.config/helix/runtime/grammars" && : >"\$HOME/.config/helix/runtime/grammars/golem.so" && : >"\$HOME/.config/helix/runtime/grammars/emet.so" ;;
  --health) printf 'Tree-sitter parser: \342\234\223\nHighlight queries: \342\234\223\n' ;;
  *) exit 1 ;;
esac
FAKE
chmod +x "$FN/src/hlint-3.10/hlint" "$FN/src/nvim-linux-x86_64/bin/nvim" "$FN/src/$HX/hx"
(cd "$FN/src" && tar -czf "$FN/hlint-3.10-x86_64-linux.tar.gz" hlint-3.10 && tar -czf "$FN/nvim-linux-x86_64.tar.gz" nvim-linux-x86_64 && tar -cJf "$FN/$HX.tar.xz" "$HX")
printf '#!/bin/sh\ncase "$1" in -s) echo Linux ;; -m) echo x86_64 ;; *) exit 1 ;; esac\n' >"$FN/bin/uname"
cat >"$FN/bin/curl" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$FN_LOG"
url=
for a in "$@"; do url=$a; done
while [ $# -gt 0 ]; do
  case "$1" in -o) cp "$FN_ARCHIVES/${url##*/}" "$2" || exit 22; shift ;; esac
  shift
done
FAKE
chmod +x "$FN/bin/uname" "$FN/bin/curl"
mkdir -p "$FN/root/scripts/ci" "$FN/root/tools/editors/helix" "$FN/root/tools/editors/tree-sitter-golem/queries" "$FN/root/tools/editors/tree-sitter-emet/queries"
cp "$HERE/fetch-url.sh" "$FN/root/scripts/ci/"
# the README and the queries its sh block of Helix copies
cp "$HERE/../../tools/editors/README.md" "$FN/root/tools/editors/"
: >"$FN/root/tools/editors/tree-sitter-golem/queries/highlights.scm"
: >"$FN/root/tools/editors/tree-sitter-emet/queries/highlights.scm"
sed "s/^SHA=.*/SHA=$(fu_sha "$FN/hlint-3.10-x86_64-linux.tar.gz")/" "$HERE/fetch-hlint.sh" >"$FN/root/scripts/ci/fetch-hlint.sh"
sed "s/\(Linux-x86_64) NAME=nvim-linux-x86_64; SHA=\)[0-9a-f]*/\1$(fu_sha "$FN/nvim-linux-x86_64.tar.gz")/" "$HERE/../../tools/editors/fetch-nvim.sh" >"$FN/root/tools/editors/fetch-nvim.sh"
sed "s/\(Linux-x86_64) NAME=helix-\$VERSION-x86_64-linux; SHA=\)[0-9a-f]*/\1$(fu_sha "$FN/$HX.tar.xz")/" "$HERE/../../tools/editors/helix/test.sh" >"$FN/root/tools/editors/helix/test.sh"
if ! cmp -s "$HERE/fetch-hlint.sh" "$FN/root/scripts/ci/fetch-hlint.sh" && ! cmp -s "$HERE/../../tools/editors/fetch-nvim.sh" "$FN/root/tools/editors/fetch-nvim.sh" && ! cmp -s "$HERE/../../tools/editors/helix/test.sh" "$FN/root/tools/editors/helix/test.sh"; then ok; else ng "fetch-hlint, fetch-nvim, helix/test.sh: the copies pin the fixtures"; fi
fn_run() { env PATH="$FN/bin:$PATH" HOME="$FN/home" FN_LOG="$FN/curl.log" FN_ARCHIVES="$FN" sh "$FN/root/$1"; }
for sa in "scripts/ci/fetch-hlint.sh hlint-3.10-x86_64-linux.tar.gz home/.local/lib/hlint-3.10" \
  "tools/editors/fetch-nvim.sh nvim-linux-x86_64.tar.gz root/third_party/nvim" \
  "tools/editors/helix/test.sh $HX.tar.xz root/third_party/helix"; do
  set -- $sa
  f=$1 a=$2 tree=$FN/$3 n=${1##*/}
  : >"$FN/curl.log"
  run fn_run "$f"
  if [ "$CODE" = 0 ] && [ -d "$tree" ] && cmp -s "$FN/$a" "$FN/root/third_party/downloads/$a"; then ok; else ng "$n: the archive is unpacked and kept in third_party/downloads (docs/adr/0243)"; fi
  if grep -qF -- "--proto =https --tlsv1.2 -fsSL --connect-timeout 30 --max-time 120 -o $FN/root/third_party/downloads/$a.part https://github.com/" "$FN/curl.log"; then ok; else ng "$n: scripts/ci/fetch-url.sh fetches the archive from its release (docs/adr/0243)"; fi
  rm -rf "$tree"
  : >"$FN/curl.log"
  run fn_run "$f"
  if [ "$CODE" = 0 ] && [ -d "$tree" ] && [ ! -s "$FN/curl.log" ]; then ok; else ng "$n: an archive of the SHA-256 in third_party/downloads is unpacked without curl (docs/adr/0243)"; fi
  rm -rf "$tree"
  printf 'other\n' >"$FN/root/third_party/downloads/$a"
  run fn_run "$f"
  if [ "$CODE" = 0 ] && [ -s "$FN/curl.log" ] && cmp -s "$FN/$a" "$FN/root/third_party/downloads/$a"; then ok; else ng "$n: an archive of another SHA-256 in third_party/downloads is fetched again (docs/adr/0243)"; fi
done
if [ "$("$FN/home/.local/bin/hlint" --version 2>/dev/null)" = "HLint v3.10" ]; then ok; else ng "fetch-hlint: hlint is installed in ~/.local/bin"; fi

# ---------------------------------------------------------------- epubcheck-install.sh
# (docs/adr/0062-epubcheck-from-release-with-cache.md)

# a fake release zip with the layout of epubcheck-VERSION.zip; a fake curl
# on PATH records its arguments and writes the zip to the file of -o; a fake
# Java prints its arguments
EC=$WORK/epubcheck
mkdir -p "$EC/src/epubcheck-9.9.9/lib" "$EC/fakebin" "$EC/java/bin"
printf 'jar\n' >"$EC/src/epubcheck-9.9.9/epubcheck.jar"
(cd "$EC/src" && zip -qr "$EC/release.zip" epubcheck-9.9.9)
if command -v sha256sum >/dev/null 2>&1; then
  EC_SHA=$(sha256sum "$EC/release.zip" | cut -d' ' -f1)
else
  EC_SHA=$(shasum -a 256 "$EC/release.zip" | cut -d' ' -f1)
fi
EC_BAD=0000000000000000000000000000000000000000000000000000000000000000
cat >"$EC/fakebin/curl" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$CURL_LOG"
while [ $# -gt 0 ]; do
  case "$1" in -o) cp "$CURL_ZIP" "$2" || exit 22; shift ;; esac
  shift
done
FAKE
cat >"$EC/java/bin/java" <<'FAKE'
#!/bin/sh
printf 'java %s\n' "$*"
FAKE
chmod +x "$EC/fakebin/curl" "$EC/java/bin/java"
export CURL_LOG="$EC/curl.log" CURL_ZIP="$EC/release.zip"
# epubcheck_install HOME VERSION SHA: runs the script with the fakes
# (fetch-url.sh tries once, without waits)
epubcheck_install() {
  env PATH="$EC/fakebin:$PATH" FETCH_ATTEMPTS=1 EPUBCHECK_HOME="$1" JAVA_HOME_17_X64="$EC/java" sh "$HERE/epubcheck-install.sh" "$2" "$3"
}
: >"$WORK/in"
run sh "$HERE/epubcheck-install.sh"
expect "epubcheck-install: no argument" 2
run sh "$HERE/epubcheck-install.sh" 9.9.9
expect "epubcheck-install: no SHA-256" 2
# no cache: the zip is fetched from the release of w3c/epubcheck
: >"$CURL_LOG"
run epubcheck_install "$EC/h1" 9.9.9 "$EC_SHA"
expect "epubcheck-install: a zip of the right SHA-256 is installed" 0
if grep -qF "https://github.com/w3c/epubcheck/releases/download/v9.9.9/epubcheck-9.9.9.zip" "$CURL_LOG"; then ok; else ng "epubcheck-install: the zip is fetched from the release of w3c/epubcheck"; fi
if [ -f "$EC/h1/zip/epubcheck-9.9.9.zip" ]; then ok; else ng "epubcheck-install: the zip is kept for the cache"; fi
CODE=0
"$EC/h1/bin/epubcheck" book.epub >"$WORK/out" 2>"$WORK/err" || CODE=$?
expect "epubcheck-install: epubcheck runs the jar with the Java of JAVA_HOME_17_X64" 0 "java -jar $EC/h1/epubcheck-9.9.9/epubcheck.jar book.epub"
# a wrong SHA-256 fails, and nothing is installed nor cached
: >"$CURL_LOG"
run epubcheck_install "$EC/h2" 9.9.9 "$EC_BAD"
expect "epubcheck-install: a zip of a wrong SHA-256 fails" 1
if [ ! -e "$EC/h2/bin/epubcheck" ] && [ ! -e "$EC/h2/zip/epubcheck-9.9.9.zip" ]; then ok; else ng "epubcheck-install: nothing is installed nor cached from a zip of a wrong SHA-256"; fi
# a cached zip: curl is not called
mkdir -p "$EC/h3/zip"
cp "$EC/release.zip" "$EC/h3/zip/epubcheck-9.9.9.zip"
: >"$CURL_LOG"
run epubcheck_install "$EC/h3" 9.9.9 "$EC_SHA"
expect "epubcheck-install: a cached zip is installed" 0
if [ ! -s "$CURL_LOG" ]; then ok; else ng "epubcheck-install: a cached zip is not fetched again"; fi
if [ -x "$EC/h3/bin/epubcheck" ]; then ok; else ng "epubcheck-install: epubcheck is installed from the cached zip"; fi
# a cached zip of a wrong SHA-256 is fetched again with fetch-url.sh
# (docs/adr/0243)
mkdir -p "$EC/h4/zip"
printf 'not a zip\n' >"$EC/h4/zip/epubcheck-9.9.9.zip"
: >"$CURL_LOG"
run epubcheck_install "$EC/h4" 9.9.9 "$EC_SHA"
expect "epubcheck-install: a cached zip of a wrong SHA-256 is fetched again" 0
if [ -s "$CURL_LOG" ] && cmp -s "$EC/release.zip" "$EC/h4/zip/epubcheck-9.9.9.zip" && [ -x "$EC/h4/bin/epubcheck" ]; then ok; else ng "epubcheck-install: the zip fetched again replaces the cached zip of a wrong SHA-256 (docs/adr/0243)"; fi
if grep -qF -- "--proto =https --tlsv1.2 -fsSL --connect-timeout 30 --max-time 120 -o $EC/h4/zip/epubcheck-9.9.9.zip.part" "$CURL_LOG"; then ok; else ng "epubcheck-install: the zip is fetched with fetch-url.sh (docs/adr/0243)"; fi
# a failed download fails
run env PATH="$EC/fakebin:$PATH" FETCH_ATTEMPTS=1 CURL_ZIP="$EC/no-such.zip" EPUBCHECK_HOME="$EC/h5" JAVA_HOME_17_X64="$EC/java" sh "$HERE/epubcheck-install.sh" 9.9.9 "$EC_SHA"
if [ "$CODE" != 0 ] && [ ! -e "$EC/h5/bin/epubcheck" ]; then ok; else ng "epubcheck-install: a failed download fails"; fi
# no Java at JAVA_HOME_17_X64
run env PATH="$EC/fakebin:$PATH" EPUBCHECK_HOME="$EC/h6" JAVA_HOME_17_X64="$EC/no-java" sh "$HERE/epubcheck-install.sh" 9.9.9 "$EC_SHA"
if [ "$CODE" != 0 ] && [ ! -e "$EC/h6/bin/epubcheck" ]; then ok; else ng "epubcheck-install: no Java fails"; fi
unset CURL_LOG CURL_ZIP

# ---------------------------------------------------------------- pdf-fonts.sh
# (docs/adr/0232): the typefaces of a PDF, and none but the fonts given
# fonts_pdf FILE FACE...: a PDF of one page with a font dictionary of each FACE
fonts_pdf() {
  out=$1
  shift
  {
    printf '%%PDF-1.6\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'
    printf '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 10 10] /Resources << /Font <<'
    n=4
    for face in "$@"; do printf ' /F%s %s 0 R' "$n" "$n"; n=$((n + 1)); done
    printf ' >> >> >>\nendobj\n'
    n=4
    for face in "$@"; do printf '%s 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /%s >>\nendobj\n' "$n" "$face"; n=$((n + 1)); done
    printf 'trailer\n<< /Root 1 0 R >>\n%%%%EOF\n'
  } >"$out"
}
: >"$WORK/in"
R748_PF_AVAIL=0
if command -v qpdf >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then R748_PF_AVAIL=1; fi
case "$(script_scope_action linux-tool "$R748_PF_AVAIL")" in
run)
  fonts_pdf "$WORK/listed.pdf" ABCDEF+NotoSerifJP-Regular GHIJKL+SourceCodePro-Regular ABCDEF+NotoSerifJP-Regular
  run sh "$HERE/pdf-fonts.sh" "$WORK/listed.pdf"
  expect "pdf-fonts.sh: the BaseFonts without the tags of the subsets, sorted, each once" 0 "NotoSerifJP-Regular
SourceCodePro-Regular"
  run sh "$HERE/pdf-fonts.sh" "$WORK/listed.pdf" NotoSerifJP-Regular SourceCodePro-Regular SourceSerif4-Regular
  expect "pdf-fonts.sh: a PDF of the fonts listed alone passes" 0
  fonts_pdf "$WORK/other.pdf" ABCDEF+NotoSerifJP-Regular Helvetica
  run sh "$HERE/pdf-fonts.sh" "$WORK/other.pdf" NotoSerifJP-Regular SourceCodePro-Regular
  expect "pdf-fonts.sh: a typeface not listed fails" 1
  if grep -qF 'has Helvetica, which is not a font of the list' "$WORK/err"; then ok; else ng "pdf-fonts.sh: the typeface not listed is named"; fi
  ;;
skip)
  skip 4 "pdf-fonts.sh: qpdf or jq is not installed"
  ;;
fail)
  ng "pdf-fonts.sh: qpdf or jq is not installed"
  ;;
omit) ;;
esac
run sh "$HERE/pdf-fonts.sh"
expect "pdf-fonts.sh: no PDF is a usage error" 2
run sh "$HERE/pdf-fonts.sh" "$WORK/no-such.pdf"
if command -v qpdf >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then expect "pdf-fonts.sh: a missing PDF exits with 2" 2; else expect "pdf-fonts.sh: without qpdf or jq it exits with 2" 2; fi

# ---------------------------------------------------------------- new-print-project.sh
# (root ADR 0829 A1, A2): a fake golem that writes its arguments to calls;
# FAKE_FAIL is the command and the marks at which it does what FAKE_HOW says

NP=$WORK/new-print
mkdir -p "$NP/fonts"
for f in Ja.otf LICENSE-Ja.txt En.otf LICENSE-En.md; do echo "$f" >"$NP/fonts/$f"; done
cat >"$NP/golem" <<'EOF'
#!/bin/sh
printf '%s %s\n' "$(basename "$PWD")" "$*" >>"$FAKE_CALLS"
bad=
marks=
command=$1
case " $* " in *" --marks japanese "*) marks=japanese ;; *" --marks western "*) marks=western ;; *" --marks none "*) marks=none ;; esac
if [ "${FAKE_FAIL-}" = "$command $marks" ]; then bad=${FAKE_HOW-}; fi
case $command in
  new)
    for a in "$@"; do last=$a; done
    mkdir -p "$last"
    echo "place these files" >&2
    if [ "$bad" = no-fonts ]; then exit 0; fi
    case $last in
      ja) printf '  ja/fonts/%s (https://example.com/%s)\n' Ja.otf Ja.otf LICENSE-Ja.txt LICENSE-Ja.txt >&2 ;;
      en) printf '  en/fonts/%s (https://example.com/%s)\n' En.otf En.otf LICENSE-En.md LICENSE-En.md >&2 ;;
    esac ;;
  build | preflight)
    # both files of the font are in place
    [ "$(ls fonts | wc -l | tr -d ' ')" = 2 ] || exit 9
    if [ "$command" = build ] && [ "$bad" != no-pdf ]; then mkdir -p build/pdf && echo pdf >build/pdf/a.pdf; fi
    if [ "$bad" = diagnostic ]; then echo '[{"code":"G09014"}]' >&2; else echo "[]" >&2; fi ;;
esac
if [ "$bad" = exit ]; then exit 1; fi
exit 0
EOF
chmod +x "$NP/golem"
FAKE_CALLS=$NP/calls
export FAKE_CALLS
new_print() { : >"$FAKE_CALLS"; sh "$HERE/new-print-project.sh" "$NP/golem" "$NP/fonts"; }
run new_print
expect "root ADR 0829 A1, A2: new-print-project: both languages with each value of --marks" 0
for l in ja en; do
  for m in japanese western none; do
    if grep -qxF "$l build --profile prod --marks $m --format json" "$FAKE_CALLS"; then ok; else ng "root ADR 0829 A1: new-print-project: the build of $l with --marks $m"; fi
    if grep -qxF "$l preflight --marks $m --format json" "$FAKE_CALLS"; then ok; else ng "root ADR 0829 A2: new-print-project: the preflight of $l with --marks $m"; fi
  done
done
# new_print_fails COMMAND-AND-MARKS HOW NAME
new_print_fails() {
  FAKE_FAIL=$1 FAKE_HOW=$2
  export FAKE_FAIL FAKE_HOW
  run new_print
  expect "root ADR 0829 A1, A2: new-print-project: $3" 1
  unset FAKE_FAIL FAKE_HOW
}
new_print_fails "build none" exit "a build that fails"
new_print_fails "build western" diagnostic "a build that writes a diagnostic"
new_print_fails "build japanese" no-pdf "a build without a PDF"
new_print_fails "preflight none" exit "a preflight that fails"
new_print_fails "preflight japanese" diagnostic "a preflight that writes a diagnostic"
if grep -q G09014 "$WORK/err"; then ok; else ng "root ADR 0829 A2: new-print-project: the diagnostic is shown"; fi
new_print_fails "new " exit "a golem new that fails"
new_print_fails "new " no-fonts "a golem new that names no font to place"
mv "$NP/fonts/En.otf" "$NP/En.otf"
run new_print
expect "root ADR 0829 A1, A2: new-print-project: a font that is not there" 1
run sh "$HERE/new-print-project.sh" "$NP/golem"
expect "new-print-project: one argument is a usage error" 2
unset FAKE_CALLS

# ---------------------------------------------------------------- pdf-text.sh
# (docs/adr/0233): the text of a PDF by pdftotext, and the strings it has
# and lacks
# text_pdf FILE TEXT: a PDF of one page with TEXT in Helvetica, TEXT
# without parentheses and backslashes but \| for a backslash and a bar
text_pdf() {
  stream="BT /F1 12 Tf 10 20 Td ($2) Tj ET"
  {
    printf '%%PDF-1.4\n1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n'
    printf '3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 50] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>\nendobj\n'
    printf '4 0 obj\n<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>\nendobj\n'
    printf '5 0 obj\n<< /Length %s >>\nstream\n%s\nendstream\nendobj\n' "$(printf '%s' "$stream" | wc -c | tr -d ' ')" "$stream"
    printf 'trailer\n<< /Root 1 0 R >>\n%%%%EOF\n'
  } >"$1"
}
R748_PT_AVAIL=0
if command -v pdftotext >/dev/null 2>&1; then R748_PT_AVAIL=1; fi
case "$(script_scope_action linux-tool "$R748_PT_AVAIL")" in
run)
  text_pdf "$WORK/bar.pdf" 'the guard | and a || b'
  text_pdf "$WORK/escaped.pdf" 'the guard \\| and a \\|\\| b'
  run sh "$HERE/pdf-text.sh" "$WORK/bar.pdf"
  if [ "$CODE" = 0 ] && grep -qF 'the guard | and a || b' "$WORK/out"; then ok; else ng "pdf-text.sh: without a check it writes the text"; fi
  run sh "$HERE/pdf-text.sh" "$WORK/bar.pdf" --has 'guard |' --has 'a || b' --lacks '\|'
  expect "pdf-text.sh: a bar shown as a bar passes" 0
  run sh "$HERE/pdf-text.sh" "$WORK/escaped.pdf" --has 'guard |' --has 'a || b' --lacks '\|'
  expect "pdf-text.sh: a bar shown with its backslash fails" 1
  if grep -qF 'does not have: a || b' "$WORK/err" && grep -qF 'has: \|' "$WORK/err"; then ok; else ng "pdf-text.sh: the strings missing and the strings found are named"; fi
  run sh "$HERE/pdf-text.sh" "$WORK/no-such.pdf" --has x
  expect "pdf-text.sh: a missing PDF exits with 2" 2
  ;;
skip)
  skip 5 "pdf-text.sh: pdftotext is not installed"
  ;;
fail)
  ng "pdf-text.sh: pdftotext is not installed"
  ;;
omit) ;;
esac
run sh "$HERE/pdf-text.sh"
expect "pdf-text.sh: no PDF is a usage error" 2
run sh "$HERE/pdf-text.sh" "$WORK/bar.pdf" --has
expect "pdf-text.sh: a check without its text is a usage error" 2
run sh "$HERE/pdf-text.sh" "$WORK/bar.pdf" --contains x
expect "pdf-text.sh: an unknown check is a usage error" 2

# ---------------------------------------------------------------- ci.yml and cabal
# (docs/adr/0037-ci-build-job-speedup.md)

# Every cabal command of the build job reads the same configuration: the
# test wrapper is in cabal.project.local, not on the command line of one
# command. A flag that changes the configuration of the local packages on
# one command (cabal test --test-wrapper, say) makes the next command
# configure them again, and golem-font compile its C sources again.
CI_YML=$HERE/../../.github/workflows/ci.yml
if grep -nE '\bcabal +(build|test|run|install|list-bin)\b.*--(test-|benchmark-|enable-|disable-|ghc-options|constraint|flags|haddock-)' "$CI_YML" >"$WORK/out"; then
  ng "ci.yml: a cabal command sets the configuration on its command line"
else
  ok
fi
if grep -qE "test-wrapper: .*scripts/ci/suite-timeout\.sh.*cabal\.project\.local" "$CI_YML"; then ok; else ng "ci.yml: the test wrapper is written to cabal.project.local"; fi

# ---------------------------------------------------------------- ci.yml and the environment check
# (docs/adr/0038-env-determinism-quick-on-pull-requests.md)

# pull requests check the small inputs (--quick); pushes to main and the
# calls from release.yml check every input
if grep -qE 'scripts/env-determinism/check\.sh +\$QUICK *$' "$CI_YML"; then ok; else ng "ci.yml: check.sh takes the argument of the event"; fi
if grep -qF "QUICK: \${{ github.event_name == 'pull_request' && '--quick' || '' }}" "$CI_YML"; then ok; else ng "ci.yml: --quick on pull requests only"; fi

# ---------------------------------------------------------------- ci.yml and the parts of build
# (docs/adr/0045-split-x86-build-and-pull-request-cache.md)

# build has seven runners of the tests on each architecture (the suites of
# golem-driver in three, and the rest in four) and one of the environment
# check on x86-64; the runners of the outputs are the job build-outputs
# (root ADR 0814 I1, below). No runner saves dist-newstyle: cache-dist does
# (docs/adr/0045, docs/adr/0097, docs/adr/0140, root ADR 0416, root ADR 0457)
# the runner, part, tests, outputs, artifacts, env, suites and build of
# each row of the matrix of the job $2 (build unless given); build is the
# last key of a row
matrix_rows() {
  awk -v j="  ${2:-build}:" '$0 == j { bjob = 1; next }
    bjob && /^  [a-z]/ { bjob = 0; on = 0 }
    bjob && /^        include:/ { on = 1; next }
    on && /^    [a-z]/ { on = 0 }
    on && /- runner:/ { r = $3; a = "-" } on && /part:/ { p = $2 } on && /tests:/ { t = $2 }
    on && /outputs:/ { o = $2 } on && /artifacts:/ { a = $2 } on && /env:/ { e = $2 } on && /suites:/ { u = $2 }
    on && /build:/ { print r, p, t, o, a, e, u, $2 }' "$1"
}
# the tests of golem-driver are split in three runners, and the other tests
# in four (root ADR 0416, root ADR 0536, root ADR 0749)
if [ "$(matrix_rows "$CI_YML")" = "ubuntu-24.04 tests-driver-a true false false false driver-a driver-a
ubuntu-24.04 tests-driver-b true false false false driver-b driver-b
ubuntu-24.04 tests-driver-c true false false false driver-c driver-c
ubuntu-24.04 tests-rest-a true false false false rest-a rest-a
ubuntu-24.04 tests-rest-b true false false false rest-b rest-b
ubuntu-24.04 tests-rest-c true false false false rest-c rest-c
ubuntu-24.04 tests-rest-d true false false false rest-d rest-d
ubuntu-24.04 env false false false true none golem
ubuntu-24.04-arm tests-driver-a true false false false driver-a driver-a
ubuntu-24.04-arm tests-driver-b true false false false driver-b driver-b
ubuntu-24.04-arm tests-driver-c true false false false driver-c driver-c
ubuntu-24.04-arm tests-rest-a true false false false rest-a rest-a
ubuntu-24.04-arm tests-rest-b true false false false rest-b rest-b
ubuntu-24.04-arm tests-rest-c true false false false rest-c rest-c
ubuntu-24.04-arm tests-rest-d true false false false rest-d rest-d" ]; then ok; else ng "ci.yml: the matrix of build has seven runners of the tests on each architecture, and the environment check of x86-64 (docs/adr/0155, docs/adr/0395, root ADR 0416, root ADR 0457, root ADR 0749, root ADR 0814)"; fi
# no runner of build has save (root ADR 0416)
if awk '$0 == "  build:" { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$CI_YML" | grep -q '^            save:'; then ng "ci.yml: no row of the matrix of build has save (root ADR 0416)"; else ok; fi
# the step that starts at a line that matches $1 has a line that matches $2
step_has() {
  awk -v s="$1" 'index($0, s) { on = 1; print; next } on && /^      - / { on = 0 } on' "$CI_YML" | grep -qF -- "$2"
}
# the step after a line that matches $1 has the condition $2
step_if() { awk -v s="$1" -v c="$2" 'index($0, s) { getline; if (index($0, c)) found = 1 } END { exit !found }' "$CI_YML"; }
TEST_STEP="name: The test suites of the runner"
if step_if "$TEST_STEP" "if: matrix.tests && (matrix.suites == 'driver-a' || matrix.suites == 'driver-b' || matrix.suites == 'driver-c')"; then ok; else ng "ci.yml: the driver tests run on the driver runners"; fi
if step_has "$TEST_STEP" 'cabal test --jobs="$JOBS" $(sh scripts/ci/test-suites.sh "$SUITES")' && step_has "$TEST_STEP" 'SUITES: ${{ matrix.suites }}'; then ok; else
  ng "ci.yml: each runner of the tests runs the suites that test-suites.sh gives for its part (docs/adr/0140)"
fi
if [ "$(grep -cE '^ +(- run: )?cabal test ' "$CI_YML")" = 1 ]; then ok; else ng "ci.yml: one step runs cabal test"; fi
# the generated parser is checked where the suites of golem-parser run
if step_if "name: Generated parser matches the grammar" "if: matrix.tests && matrix.suites == 'rest-a'"; then ok; else ng "ci.yml: the generated parser is checked on the runners of tests-rest-a, which build peg-hs (root ADR 0457)"; fi
if step_if "name: Outputs for the determinism check" "if: matrix.outputs"; then ok; else ng "ci.yml: the outputs are made on the runners of the outputs"; fi
# the lines of the job $1 of ci.yml
job_lines() { awk -v j="  $1:" '$0 == j { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$CI_YML"; }
# the generated modules of golem-driver are checked in the same way, right
# after the parser (docs/adr/0203)
EMBEDDED_STEP="name: Generated modules match VERSION and docs/diagnostics/"
if step_if "$EMBEDDED_STEP" "if: matrix.tests && matrix.suites == 'rest-a'" &&
  step_has "$EMBEDDED_STEP" "sh scripts/gen-embedded.sh" &&
  step_has "$EMBEDDED_STEP" "git diff --exit-code modules/golem-driver/src/Golem/Driver/Version/Embedded.hs modules/golem-driver/src-plugins/Golem/Driver/New/Embedded.hs modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/IEEE.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/Vancouver.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/Sist02.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/UnifiedLinguistics.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/APA.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/ChicagoNotesBibliography.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/ChicagoAuthorDate.hs" &&
  [ "$(awk '/^      - name: / { print }' "$CI_YML" | grep -A1 -F "name: Generated parser matches the grammar" | sed -n 2p)" = "      - $EMBEDDED_STEP" ]; then ok; else
  ng "ci.yml: the step after the generated parser runs gen-embedded.sh and checks that the generated modules of golem-driver have no diff (docs/adr/0203)"
fi
# the format job leaves the generated modules to the script, like the parser
for f in modules/golem-driver/src/Golem/Driver/Version/Embedded.hs modules/golem-driver/src-plugins/Golem/Driver/New/Embedded.hs modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/IEEE.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/Vancouver.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/Sist02.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/UnifiedLinguistics.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/APA.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/ChicagoNotesBibliography.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/ChicagoAuthorDate.hs; do
  if job_lines format | grep -qF -- "!$f" && job_lines format | grep -qF -- "--ignore-glob=\"$f\""; then ok; else
    ng "ci.yml: fourmolu and hlint skip $f (docs/adr/0203)"
  fi
done

# ---------------------------------------------------------------- the embedded hyphenation patterns
# (docs/adr/0779-embed-hyphenation-patterns-without-template-haskell.md)

HY_ROOT=$HERE/../..
HY_DATA=modules/golem-layout/data/hyphenation
HY_SRC=modules/golem-layout/src/Golem/Layout/Hyphenation
for l in De1996:de-1996: EnGb:en-gb:hyp EnUs:en-us:hyp Es:es: Fr:fr: It:it: Nl:nl:hyp Pt:pt:hyp; do
  module=$HY_SRC/${l%%:*}/Embedded.hs
  tag=${l#*:}
  tag=${tag%:*}
  if step_has "$EMBEDDED_STEP" " $module" &&
    job_lines format | grep -qF -- "!$module" && job_lines format | grep -qF -- "--ignore-glob=\"$module\""; then ok; else
    ng "root ADR 0779 I2: ci.yml checks that $module has no diff, and fourmolu and hlint skip it"
  fi
  # the comment at the head names the sources and the licence
  sed '/^-}/q' "$HY_ROOT/$module" >"$WORK/out" 2>"$WORK/err"
  files="hyph-$tag.pat.txt LICENSE-hyph-$tag.txt"
  if [ "${l##*:}" = hyp ]; then files="$files hyph-$tag.hyp.txt"; fi
  missing=
  for f in $files; do
    if grep -qF "$HY_DATA/$f" "$WORK/out" && [ -f "$HY_ROOT/$HY_DATA/$f" ]; then :; else missing="$missing $f"; fi
  done
  if [ -z "$missing" ]; then ok; else ng "root ADR 0779: the head of $module names$missing"; fi
done
: >"$WORK/out"
: >"$WORK/err"

# no package depends on template-haskell, and no module turns the extension on
if grep -nwi 'template-haskell' "$HY_ROOT"/modules/*/*.cabal >"$WORK/out"; then
  ng "root ADR 0779 I4: a cabal file depends on template-haskell"
else ok; fi
if find "$HY_ROOT/modules" \( -name '*.hs' -o -name '*.cabal' \) -exec grep -nE '(^|[ ,])TemplateHaskell(Quotes)?([ ,]|$)' /dev/null {} + >"$WORK/out"; then
  ng "root ADR 0779 I4: a module turns on Template Haskell"
else ok; fi

# the generator in a fake root, whose German patterns are the input
HY=$WORK/hyphenation
HY_DE=$HY/$HY_DATA/hyph-de-1996.pat.txt
HY_PT=$HY/$HY_DATA/hyph-pt.hyp.txt
HY_MOD=$HY/$HY_SRC/De1996/Embedded.hs
mkdir -p "$HY/scripts" "$HY/docs/diagnostics" "$HY/$HY_DATA" "$HY/modules/golem-project/data/bibliography"
cp "$HERE/../gen-embedded.sh" "$HY/scripts/gen-embedded.sh"
printf '0.1.0\n' >"$HY/VERSION"
printf '# a\n' >"$HY/docs/diagnostics/01.md"
mkdir -p "$HY/modules/golem-driver/data/icc"
printf 'a\n' >"$HY/modules/golem-driver/data/icc/LICENSE-JapanColor2011Coated.txt"
for style in ieee vancouver sist02 unified-linguistics apa chicago-notes-bibliography chicago-author-date; do
  printf 'a\n' >"$HY/modules/golem-project/data/bibliography/$style.toml"
done
for tag in de-1996 en-gb en-us es fr it nl pt; do
  printf '.a1b\n' >"$HY/$HY_DATA/hyph-$tag.pat.txt"
  printf 'ta-ble\n' >"$HY/$HY_DATA/hyph-$tag.hyp.txt"
done
# haskell_text NAME FILE: the value of the constant NAME of a generated
# module, read as Haskell 2010 reads a string literal (2.6): the escapes \n,
# \\ and \", and the gaps; anything else is an error
haskell_text() {
  LC_ALL=C awk -v name="$1" '
$0 == name " =" { on = 1; next }
on && $0 == "" { exit }
on { src = src $0 "\n" }
END {
  open = index(src, "\"")
  if (substr(src, 1, open - 1) !~ /^  T\.pack\n +$/) exit 1
  i = open + 1
  n = length(src)
  while (i <= n) {
    c = substr(src, i, 1)
    if (c == "\"") { closed = (substr(src, i + 1) == "\n"); break }
    if (c == "\n") exit 1
    if (c != "\\") { printf "%s", c; i++; continue }
    d = substr(src, i + 1, 1)
    if (d == "n") { printf "\n"; i += 2 }
    else if (d == "\\" || d == "\"") { printf "%s", d; i += 2 }
    else if (d == "\n" || d == " ") {
      for (i++; substr(src, i, 1) == "\n" || substr(src, i, 1) == " "; i++) ;
      if (substr(src, i, 1) != "\\") exit 1
      i++
    } else exit 1
  }
  exit !closed
}' "$2"
}
# embeds NAME FORMAT: the constant of a file with the content FORMAT is the file
embeds() {
  printf "$2" >"$HY_DE"
  run sh "$HY/scripts/gen-embedded.sh"
  expect "root ADR 0779 I1: $1: the generation" 0
  if haskell_text patternsText "$HY_MOD" >"$WORK/out" && cmp -s "$HY_DE" "$WORK/out"; then ok; else
    ng "root ADR 0779 I1: $1: the constant is the file byte for byte"
  fi
}
embeds "a last newline" '.a1b\n.c1d\n'
embeds "no last newline" '.a1b\n.c1d'
embeds "an empty file" ''
embeds "letters outside ASCII" 'zz2ö\n1ß\né1\n'
embeds "a backslash and double quotes" 'a\\b\n\\\n"\n"q"\\'
embeds "lines that start with a digit" '1ba\n2\n\\\n3c\n'
embeds "empty lines" '\n\na\n\n'
embeds "a line of spaces" '  \n a \n'
printf '.a1b\n' >"$HY_DE"
run sh "$HY/scripts/gen-embedded.sh"
expect "root ADR 0779 I1: the exceptions: the generation" 0
if haskell_text exceptionsText "$HY/$HY_SRC/Pt/Embedded.hs" >"$WORK/out" && cmp -s "$HY_PT" "$WORK/out"; then ok; else
  ng "root ADR 0779 I1: the constant of the exceptions is the file byte for byte"
fi
# hy_sums: the generated modules of the fake root and their digests, with
# any temporary file left there
hy_sums() { find "$HY/modules" -name '*.hs*' -exec cksum {} + | sort; }
hy_sums >"$HY/before"
if [ "$(wc -l <"$HY/before" | tr -d ' ')" = 18 ]; then ok; else ng "root ADR 0779: the generator writes eighteen modules"; fi
# hy_refuses NAME MESSAGE: the generation fails with MESSAGE and writes no
# module, though VERSION and the French patterns have changed
hy_refuses() {
  printf '0.2.0\n' >"$HY/VERSION"
  printf '.x1y\n' >"$HY/$HY_DATA/hyph-fr.pat.txt"
  run sh "$HY/scripts/gen-embedded.sh"
  expect "root ADR 0779 I5: $1 fails" 1
  if grep -qF "$2" "$WORK/err"; then ok; else ng "root ADR 0779 I5: $1 is named"; fi
  hy_sums >"$HY/after"
  if cmp -s "$HY/before" "$HY/after"; then ok; else ng "root ADR 0779 I5: $1 leaves every module as it was"; fi
}
printf '.a1b\n.c\t1d\n' >"$HY_DE"
hy_refuses "a tab" "$HY_DATA/hyph-de-1996.pat.txt:2: a tab or a control character"
rm "$HY_DE"
hy_refuses "a missing file" "$HY_DATA/hyph-de-1996.pat.txt: missing or unreadable input"
printf '.a1b\n' >"$HY_DE"
printf 'ta-ble\r\n' >"$HY_PT"
hy_refuses "a carriage return in the last file" "$HY_DATA/hyph-pt.hyp.txt:1: a tab or a control character"
rm "$HY_PT"
hy_refuses "a missing file of exceptions" "$HY_DATA/hyph-pt.hyp.txt: missing or unreadable input"
: >"$WORK/out"
: >"$WORK/err"

# the determinism job compares the list of x86-64 with the committed
# hashes.txt, beside the two architectures (docs/adr/0173)
if job_lines determinism | grep -qF 'run: sh scripts/ci/determinism-hashes.sh determinism-ubuntu-24.04.txt scripts/determinism/hashes.txt' &&
  job_lines determinism | grep -qF 'uses: actions/checkout@'; then ok; else
  ng "ci.yml: the determinism job compares the outputs with scripts/determinism/hashes.txt (docs/adr/0173)"
fi
# every checkout of every workflow leaves no token in .git/config (the
# security audit of 2026-11-08, CI-01): the lines of the step, those indented
# more than its "- uses:", have persist-credentials: false
checkouts_without() {
  awk '
    function flush() { if (on && !seen) print FILENAME ":" at; on = 0 }
    FNR == 1 { flush() }
    on && NF > 0 && match($0, /^ */) && RLENGTH <= indent { flush() }
    on && /^ *persist-credentials: false *$/ { seen = 1 }
    /^ *- uses: actions\/checkout@/ { flush(); on = 1; seen = 0; at = FNR; match($0, /^ */); indent = RLENGTH }
    END { flush() }
  ' "$@"
}
missing=$(checkouts_without "$HERE"/../../.github/workflows/*.yml)
if [ -z "$missing" ]; then ok; else
  ng "workflows: a checkout without persist-credentials: false: $(echo "$missing" | sed 's#.*/\.github/#.github/#' | tr '\n' ' ')"
fi
printf '      - uses: actions/checkout@v7\n        with:\n          fetch-depth: 0\n      - run: true\n      - uses: actions/checkout@v7\n        with:\n          persist-credentials: false\n' >"$WORK/checkouts.yml"
if [ "$(checkouts_without "$WORK/checkouts.yml")" = "$WORK/checkouts.yml:1" ]; then ok; else
  ng "test.sh: checkouts_without finds the checkout without persist-credentials: false, and only it"
fi
# the build job checks the direction of the packages split from golem-doc
# in the plan it built (docs/adr/0173)
if job_lines build | grep -qF 'run: sh scripts/ci/doc-deps.sh dist-newstyle/cache/plan.json'; then ok; else
  ng "ci.yml: the build job runs doc-deps.sh on the plan (docs/adr/0173)"
fi
# the lines of the build job of ci.yml
build_lines() { job_lines build; }
# the environment check has an x86-64 runner of its own (docs/adr/0097)
if step_if "name: Japanese locales for the environment check" "if: matrix.env"; then ok; else ng "ci.yml: the locales are generated on the runner of the environment check"; fi
if step_if "name: The outputs do not change with the environment" "if: matrix.env"; then ok; else ng "ci.yml: the environment check runs on its own runner"; fi
if step_if "name: Test shaping with Japanese locales" "if: matrix.env" &&
  step_has "name: Test shaping with Japanese locales" 'GOLEM_REQUIRE_LOCALES: "1"' &&
  step_has "name: Test shaping with Japanese locales" 'TASTY_PATTERN: "root ADR 0585"' &&
  step_has "name: Test shaping with Japanese locales" 'cabal test golem-font-test'; then ok; else
  ng "root ADR 0585 I1, I2: the environment runner tests shaping with the Japanese locales"
fi
if step_if "name: The fonts of the manuals for the environment check" "if: matrix.env" &&
  step_has "name: The fonts of the manuals for the environment check" "scripts/manual/fetch-fonts.sh manual/fonts" &&
  step_has "name: The fonts of the manuals for the environment check" "scripts/manual/fetch-fonts.sh manual-dev/fonts"; then ok; else
  ng "ci.yml: the runner of the environment check fetches the fonts of the manuals"
fi
# every runner of build configures the packages alike: a step before cabal
# build that adds a directory to PATH changes the configuration of every
# package on that runner alone, and cabal configures and builds them all
# again, golem-font and its C sources too (docs/adr/0097). The GHC
# directory is the same on every runner of an architecture
build_before_cabal() { awk '$0 == "  build:" { on = 1; next } on && /^  [a-z]/ { on = 0 } on && /- id: build$/ { on = 0 } on' "$CI_YML"; }
# (the first two are those of haskell-actions/setup, which a hit of the cache
# of GHC skips: root ADR 0816 I4)
if [ "$(build_before_cabal | sed -n '/GITHUB_PATH/s/^ *//p')" = 'echo "$HOME/.ghcup/bin" >> "$GITHUB_PATH"
echo "$HOME/.cabal/bin" >> "$GITHUB_PATH"
echo "$GHC_DIR/bin" >> "$GITHUB_PATH"' ]; then ok; else
  ng "ci.yml: no step of build but those of GHC adds to PATH before cabal build"
fi
if step_has "name: epubcheck is installed" 'echo "$RUNNER_TEMP/epubcheck/bin" >> "$GITHUB_PATH"'; then ok; else ng "ci.yml: epubcheck is put on PATH after cabal build"; fi
# the ten public-domain books are typeset to every target in CI (docs/adr/0058)
if step_has "$TEST_STEP" 'GOLEM_PD_BOOKS: "1"'; then ok; else ng "ci.yml: cabal test all has GOLEM_PD_BOOKS"; fi
# a missing golden file fails the tests in CI instead of being created
# (tasty-golden's --no-create, given by the environment: a suite without
# tasty-golden would reject the flag on its command line)
if step_has "$TEST_STEP" 'TASTY_NO_CREATE: "true"'; then ok; else ng "ci.yml: cabal test all has TASTY_NO_CREATE"; fi
# apt installs qpdf on the runners of the tests and the x86-64 runner of
# the outputs (docs/adr/0232); epubcheck comes from its release, cached by
# its version and SHA-256, on the x86-64 runner of the outputs (docs/adr/0062)
QPDF_IF="if: matrix.tests || matrix.artifacts || (matrix.runner == 'ubuntu-24.04' && matrix.outputs)"
if step_if "name: qpdf in the background" "$QPDF_IF" && step_has "name: qpdf in the background" "apt-install.sh qpdf poppler-utils"; then ok; else ng "ci.yml: apt installs qpdf and Poppler on the tests and on the x86-64 runners that write or check the outputs in one apt-get"; fi
if grep -n 'apt-install\.sh' "$CI_YML" | grep -q epubcheck || grep -q "'epubcheck'" "$CI_YML"; then ng "ci.yml: apt does not install epubcheck"; else ok; fi
if grep -Eq '^  EPUBCHECK_VERSION: "[0-9]+\.[0-9]+\.[0-9]+"$' "$CI_YML" && grep -Eq '^  EPUBCHECK_SHA256: "[0-9a-f]{64}"$' "$CI_YML"; then ok; else ng "ci.yml: the version and the SHA-256 of epubcheck are pinned"; fi
EPUBCHECK_IF="if: matrix.runner == 'ubuntu-24.04' && matrix.outputs"
if step_if "name: Cache the release of epubcheck" "$EPUBCHECK_IF" &&
  step_has "name: Cache the release of epubcheck" "uses: actions/cache@" &&
  step_has "name: Cache the release of epubcheck" 'key: epubcheck-${{ env.EPUBCHECK_VERSION }}-${{ env.EPUBCHECK_SHA256 }}'; then ok; else
  ng "ci.yml: the release of epubcheck is cached by its version and SHA-256 on the x86-64 runner of the outputs"
fi
if step_if "name: epubcheck in the background" "$EPUBCHECK_IF" &&
  step_has "name: epubcheck in the background" 'sh scripts/ci/bg.sh start epubcheck timeout -k 10 600 sh scripts/ci/epubcheck-install.sh "$EPUBCHECK_VERSION" "$EPUBCHECK_SHA256"'; then ok; else
  ng "ci.yml: epubcheck-install.sh runs in the background with the pinned version on the x86-64 runner of the outputs"
fi
if step_if "name: epubcheck is installed" "$EPUBCHECK_IF" && step_has "name: epubcheck is installed" "bg.sh wait epubcheck"; then ok; else ng "ci.yml: the x86-64 runner of the outputs waits for epubcheck"; fi
# the four EPUBs of the fixtures pass epubcheck; epub-forms takes glossary
# from extensions/ through a cache (docs/adr/0232)
if step_if "name: The EPUB of epub-forms passes epubcheck" "$EPUBCHECK_IF" && step_has "name: The EPUB of epub-forms passes epubcheck" 'XDG_CACHE_HOME="$cache"' && step_has "name: The EPUB of epub-forms passes epubcheck" "epubcheck build/epub/book.epub"; then ok; else ng "ci.yml: the EPUB of epub-forms passes epubcheck on the x86-64 runner of the outputs"; fi
# the EPUB whose fonts carry their license documents, built in prod, passes
# epubcheck (docs/adr/0433)
if step_if "name: The EPUB with the license documents of its fonts passes epubcheck" "$EPUBCHECK_IF" && step_has "name: The EPUB with the license documents of its fonts passes epubcheck" "build --profile prod --target epub" && step_has "name: The EPUB with the license documents of its fonts passes epubcheck" "epubcheck build/epub/book.epub"; then ok; else ng "ci.yml: the EPUB with the license documents of its fonts passes epubcheck on the x86-64 runner of the outputs"; fi
if step_if "name: qpdf is installed" "$QPDF_IF" && step_has "name: qpdf is installed" "bg.sh wait apt"; then ok; else ng "ci.yml: the tests and the x86-64 runners that write or check the outputs wait for qpdf"; fi
if step_if "name: Check the written print PDFs" "if: matrix.artifacts" &&
  step_has "name: Check the written print PDFs" "GOLEM_X4_CI_DIR=" &&
  step_has "name: Check the written print PDFs" "GOLEM_REQUIRE_EXTERNAL_TOOLS: \"1\""; then ok; else
  ng "golem-pdf ADR 0016 A2: CI reads the written conformance PDFs with qpdf required"
fi
# wat2wasm of WABT, pinned by its version and the SHA-256 of the tarball of
# each architecture, on the runners of the tests (root ADR 0495)
if grep -Eq '^  WABT_VERSION: "[0-9]+\.[0-9]+\.[0-9]+"$' "$CI_YML" && grep -Eq '^  WABT_SHA256_X64: "[0-9a-f]{64}"$' "$CI_YML" && grep -Eq '^  WABT_SHA256_ARM64: "[0-9a-f]{64}"$' "$CI_YML"; then ok; else ng "root ADR 0495: ci.yml pins the version and the SHA-256 of WABT"; fi
if step_if "name: wat2wasm in the background" "if: matrix.tests" &&
  step_has "name: wat2wasm in the background" 'sh scripts/ci/bg.sh start wabt timeout -k 10 600 sh scripts/ci/wabt-install.sh "$WABT_VERSION" "$WABT_SHA256_X64" "$WABT_SHA256_ARM64"' &&
  step_if "name: wat2wasm is installed" "if: matrix.tests" && step_has "name: wat2wasm is installed" "bg.sh wait wabt"; then ok; else
  ng "root ADR 0495: the runners of the tests install wat2wasm with the pinned version and wait for it"
fi
# the manuals pass golem preflight with the rules of CI, and their PDFs
# name no typeface but the fonts of their fonts/ (docs/adr/0232)
MANUAL_IF="if: matrix.runner == 'ubuntu-24.04' && matrix.outputs"
if step_if "name: The preflight of the manuals" "$MANUAL_IF" && step_has "name: The preflight of the manuals" 'preflight --rules ../scripts/ci/manual-preflight.toml'; then ok; else ng "ci.yml: the x86-64 runner of the outputs runs golem preflight on the manuals"; fi
if step_if "name: The typefaces of the manuals are their fonts" "$MANUAL_IF" && step_has "name: The typefaces of the manuals are their fonts" 'sh scripts/ci/pdf-fonts.sh'; then ok; else ng "ci.yml: the x86-64 runner of the outputs checks the typefaces of the manuals"; fi
# the code of the developer manual written \| shows | in its PDF, by
# pdftotext (docs/adr/0233)
if step_if "name: The bars of the code of the developer manual" "$MANUAL_IF" && step_has "name: The bars of the code of the developer manual" "sh scripts/ci/pdf-text.sh \"\$pdf\"" && step_has "name: The bars of the code of the developer manual" "--lacks '\\|'"; then ok; else ng "ci.yml: the x86-64 runner of the outputs checks the bars of the developer manual with pdftotext"; fi
# the reference builds after the manuals, its HTML is tested with the golem
# that wrote it, and then uploaded (root ADR 0832)
if step_if "name: The reference builds without diagnostics" "$MANUAL_IF" && step_has "name: The reference builds without diagnostics" 'sh scripts/reference/build.sh reference reference-dev' && step_has "name: The reference builds without diagnostics" 'sh scripts/reference/test.sh' &&
  step_if "name: The reference (root ADR 0832)" "$MANUAL_IF" && step_has "name: The reference (root ADR 0832)" '            reference/build/html' && step_has "name: The reference (root ADR 0832)" '            reference-dev/build/html'; then ok; else ng "ci.yml: the x86-64 runner of the outputs builds, tests and uploads the reference"; fi
# release-scripts installs the pinned Claude Code with mise before test.sh
# and requires it (docs/adr/0058)
RS=$WORK/release-scripts.yml
job_lines release-scripts >"$RS"
MISE_AT=$(grep -n 'uses: jdx/mise-action@' "$RS" | head -1 | cut -d: -f1)
TEST_AT=$(grep -n 'run: sh scripts/release/test.sh' "$RS" | head -1 | cut -d: -f1)
if [ -n "$MISE_AT" ] && [ -n "$TEST_AT" ] && [ "$MISE_AT" -lt "$TEST_AT" ]; then ok; else ng "ci.yml: release-scripts installs Claude Code with mise before test.sh"; fi
if grep -qF 'MISE_TRUSTED_CONFIG_PATHS: ${{ github.workspace }}' "$RS" && grep -qF 'cache: false' "$RS"; then ok; else ng "ci.yml: release-scripts runs mise as the notes job does"; fi
if grep -qF 'GOLEM_REQUIRE_CLAUDE: "1"' "$RS"; then ok; else ng "ci.yml: release-scripts runs test.sh with GOLEM_REQUIRE_CLAUDE"; fi
if grep -q 'ANTHROPIC_API_KEY' "$RS"; then ng "ci.yml: release-scripts has no API key"; else ok; fi
# scripts-macos runs the seven tests of the scripts on macOS with the BSD
# tools of the system only, when the change needs the build and the tests of
# the scripts (root ADR 0817); ci needs it (docs/adr/0079). The tests of the visual regression test run in changes
# too (docs/adr/0093, docs/adr/0095)
SM=$WORK/scripts-macos.yml
job_lines scripts-macos >"$SM"
if grep -qx '    runs-on: macos-15' "$SM"; then ok; else ng "ci.yml: scripts-macos runs on macos-15"; fi
if grep -qx '    needs: changes' "$SM" && grep -qxF "    if: needs.changes.outputs.build == 'true' && needs.changes.outputs.scripts == 'true'" "$SM"; then ok; else ng "ci.yml: scripts-macos is skipped as build is, and when no script changed (root ADR 0817)"; fi
if grep -qx '      PATH: /usr/bin:/bin:/usr/sbin:/sbin' "$SM" && ! grep -Eq 'brew|gnubin|coreutils|gawk|gnu-sed|findutils' "$SM"; then ok; else ng "ci.yml: scripts-macos has the tools of the system only on PATH"; fi
# the seven run at the same time on the cores of the runner, by run-all.sh,
# in one step
SM_RUN='        run: sh scripts/ci/run-all.sh -t 600 scripts/ci/test.sh scripts/manual/test.sh scripts/reference/test.sh scripts/env-determinism/test.sh scripts/release/test.sh scripts/test.sh scripts/visual/test.sh'
if grep -qxF "$SM_RUN" "$SM" && [ "$(grep -c 'run: ' "$SM")" = 1 ]; then ok; else ng "ci.yml: scripts-macos runs the seven tests with run-all.sh -t 600"; fi
# the deadline comes before the timeout of the job, so that the outputs are
# written (docs/adr/0154)
SM_MIN=$(sed -n 's/^    timeout-minutes: \([0-9]*\)$/\1/p' "$SM")
if [ -n "$SM_MIN" ] && [ 600 -lt $((SM_MIN * 60)) ]; then ok; else ng "ci.yml: the deadline of scripts-macos is shorter than the timeout of its job"; fi
# scripts-linux always checks the action pins after classification. Its tests
# are conditional, and the build does not depend on them (root ADR 0681).
SL=$WORK/scripts-linux.yml
job_lines scripts-linux >"$SL"
if grep -qx '    runs-on: ubuntu-24.04' "$SL" && grep -qx '    needs: changes' "$SL" && ! grep -q '^    if:' "$SL"; then ok; else ng "root_adr0681_i1_docs: scripts-linux runs on ubuntu-24.04 after changes without a job condition"; fi
for t in scripts/ci/test.sh scripts/manual/test.sh scripts/reference/test.sh scripts/env-determinism/test.sh scripts/test.sh scripts/visual/test.sh; do
  if grep -qx "        run: sh $t" "$SL"; then ok; else ng "ci.yml: scripts-linux runs $t"; fi
  if job_lines changes | grep -qx "        run: sh $t"; then ng "ci.yml: changes does not run $t"; else ok; fi
done
if job_lines ci | grep -Eq '^    needs: \[(.*[ ,])?scripts-linux([],].*)?$'; then ok; else ng "ci.yml: ci needs scripts-linux"; fi

# ---------------------------------------------------------------- ci.yml and the visual regression test
# (docs/adr/0093, docs/adr/0094, docs/adr/0095)

VJ=$WORK/visual.yml
job_lines visual >"$VJ"
if [ -s "$VJ" ]; then ok; else ng "ci.yml: there is a visual job"; fi
if grep -qxF "    if: needs.changes.outputs.build == 'true'" "$VJ"; then ok; else ng "ci.yml: visual is skipped as build is (docs/adr/0099)"; fi
if grep -qx '    runs-on: ubuntu-24.04' "$VJ"; then ok; else ng "ci.yml: visual runs on ubuntu-24.04"; fi
# visual_step NAME: the lines of the step of visual that starts at a line with NAME
visual_step() { awk -v s="$1" 'index($0, s) { on = 1; print; next } on && /^      - / { on = 0 } on' "$VJ"; }
# the archive of shem is cached by the hash of fetch-shem.sh (docs/adr/0243)
if visual_step "name: Restore the archives of the downloads" | grep -qF 'uses: actions/cache/restore@' &&
  visual_step "name: Restore the archives of the downloads" | grep -qxF '          path: third_party/downloads' &&
  visual_step "name: Restore the archives of the downloads" | grep -qxF "          key: downloads-visual-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('scripts/visual/fetch-shem.sh') }}"; then ok; else
  ng "ci.yml: visual restores the archive of shem by the hash of fetch-shem.sh (docs/adr/0243)"
fi
if grep -qxF '        run: sh scripts/visual/fetch-shem.sh' "$VJ" && visual_step "name: shem (docs/adr/0093)" | grep -qxF '        timeout-minutes: 10'; then ok; else ng "ci.yml: visual runs fetch-shem.sh with a timeout of 10 minutes (docs/adr/0243)"; fi
CACHE_AT=$(grep -n 'name: Restore the archives of the downloads' "$VJ" | head -1 | cut -d: -f1)
FETCH_AT=$(grep -n 'sh scripts/visual/fetch-shem.sh' "$VJ" | head -1 | cut -d: -f1)
CHECK_AT=$(grep -n 'sh scripts/visual/check.sh' "$VJ" | head -1 | cut -d: -f1)
if [ -n "$CACHE_AT" ] && [ -n "$FETCH_AT" ] && [ -n "$CHECK_AT" ] && [ "$CACHE_AT" -lt "$FETCH_AT" ] && [ "$FETCH_AT" -lt "$CHECK_AT" ]; then ok; else ng "ci.yml: visual restores the cache, fetches shem, then checks"; fi
if visual_step "name: Download visual-pdfs" | grep -qF 'uses: actions/download-artifact@' &&
  visual_step "name: Download visual-pdfs" | grep -qxF '          name: visual-pdfs' &&
  visual_step "name: Download visual-pdfs" | grep -qxF '          path: visual-pdfs' &&
  visual_step "name: Download visual-pdfs" | grep -qxF '        timeout-minutes: 5'; then ok; else
  ng "ci.yml: visual downloads visual-pdfs into visual-pdfs with a timeout of 5 minutes (root ADR 0814)"
fi
if grep -qF 'run: timeout -k 10 600 sh scripts/visual/check.sh --lists "$RUNNER_TEMP/visual-diff/pages" visual-pdfs' "$VJ" &&
  visual_step "name: The pages match the references" | grep -qxF '        shell: bash'; then ok; else
  ng "ci.yml: visual runs check.sh under timeout -k 10 600, with pipefail"
fi
if grep -q 'SHEM' "$VJ"; then ng "ci.yml: CI does not use SHEM"; else ok; fi
# the runner of the artifacts, the x86-64 outputs (docs/adr/0395)
VISUAL_IF="if: matrix.artifacts"
if step_if "name: The PDFs of the visual regression test" "$VISUAL_IF" &&
  step_has "name: The PDFs of the visual regression test" 'GOLEM="$(cabal list-bin -v0 golem)" sh scripts/visual/build.sh visual-pdfs'; then ok; else
  ng "ci.yml: the x86-64 runner of the outputs builds the PDFs of the visual regression test"
fi
if [ "$(grep -c 'sh scripts/visual/build.sh' "$CI_YML")" = 1 ]; then ok; else ng "ci.yml: only one step builds the PDFs of the visual regression test"; fi
if step_if "name: Upload the PDFs of the visual regression test" "$VISUAL_IF" &&
  step_has "name: Upload the PDFs of the visual regression test" 'name: visual-pdfs'; then ok; else
  ng "ci.yml: the x86-64 runner of the outputs uploads visual-pdfs"
fi
# visual-pdfs is built and uploaded before the EPUBs and the outputs of
# determinism.sh (docs/adr/0140)
DET_AT=$(grep -n 'name: Outputs for the determinism check' "$CI_YML" | cut -d: -f1)
EPUB_AT=$(grep -n 'name: The EPUB passes epubcheck' "$CI_YML" | cut -d: -f1)
VB_AT=$(grep -n 'name: The PDFs of the visual regression test' "$CI_YML" | cut -d: -f1)
VU_AT=$(grep -n 'name: Upload the PDFs of the visual regression test' "$CI_YML" | cut -d: -f1)
if [ -n "$DET_AT" ] && [ -n "$EPUB_AT" ] && [ -n "$VB_AT" ] && [ -n "$VU_AT" ] &&
  [ "$VB_AT" -lt "$VU_AT" ] && [ "$VU_AT" -lt "$EPUB_AT" ] && [ "$VU_AT" -lt "$DET_AT" ]; then ok; else
  ng "ci.yml: the PDFs of the visual regression test are built and uploaded before epubcheck and determinism.sh"
fi
if job_lines ci | grep -Eq '^    needs: \[(.*[ ,])?visual([],].*)?$'; then ok; else ng "ci.yml: ci needs visual"; fi
if job_lines ci | grep -Eq '^    needs: \[(.*[ ,])?scripts-macos([],].*)?$'; then ok; else ng "ci.yml: ci needs scripts-macos"; fi
# a push to main saves dist-newstyle only when GHC compiled a module
# (docs/adr/0228, I2); a pull request saves it in the same way, under a key
# of its own (docs/adr/0395, which replaced I1 of docs/adr/0228); cache-dist
# saves it (root ADR 0416)
if step_if "name: Save dist-newstyle (docs/adr/0009" "if: success() && steps.build.outputs.compiled == 'true' && (github.event_name == 'pull_request' || (github.event_name == 'push' && github.ref == 'refs/heads/main'))"; then ok; else ng "ci.yml: a push to main saves dist-newstyle from cache-dist, when GHC compiled (docs/adr/0140, docs/adr/0228, I2, root ADR 0416)"; fi
if grep -n 'Save dist-newstyle' -A 1 "$CI_YML" | grep -q 'matrix.tests'; then ng "ci.yml: the saves of dist-newstyle do not depend on matrix.tests"; else ok; fi

# ---------------------------------------------------------------- ci.yml and verapdf
# (docs/adr/0183, docs/adr/0244)

VPJ=$WORK/verapdf.yml
job_lines verapdf >"$VPJ"
if [ -s "$VPJ" ]; then ok; else ng "ci.yml: there is a verapdf job"; fi
# I3: verapdf does not need build, and ci needs verapdf
if grep -qxF "    if: needs.changes.outputs.build == 'true'" "$VPJ"; then ok; else ng "ci.yml: verapdf is skipped as build is (docs/adr/0244, I3)"; fi
if grep -Eq '^    needs: (.*[[ ,])?build([],].*)?$' "$VPJ"; then ng "ci.yml: verapdf does not need build (docs/adr/0244, I3)"; else ok; fi
if job_lines ci | grep -Eq '^    needs: \[(.*[ ,])?verapdf([],].*)?$'; then ok; else ng "ci.yml: ci needs verapdf (docs/adr/0244, I3)"; fi
# verapdf downloads conformance-pdfs, then checks it (root ADR 0814)
VP_DOWNLOAD_AT=$(grep -nx '          name: conformance-pdfs' "$VPJ" | head -1 | cut -d: -f1)
VP_CHECK_AT=$(grep -n 'sh scripts/ci/verapdf.sh' "$VPJ" | head -1 | cut -d: -f1)
if [ -n "$VP_DOWNLOAD_AT" ] && [ -n "$VP_CHECK_AT" ] && [ "$VP_DOWNLOAD_AT" -lt "$VP_CHECK_AT" ]; then ok; else
  ng "ci.yml: verapdf downloads conformance-pdfs, then checks it (root ADR 0814)"
fi

# ---------------------------------------------------------------- the workflows and the downloads
# (docs/adr/0243)

WORKFLOWS=$HERE/../../.github/workflows
# cache_paths FILE...: the paths of the steps of actions/cache,
# actions/cache/restore and actions/cache/save, one per line, as
# "FILE:LINE PATH"; a path: | block gives one line per path
cache_paths() {
  awk '
    function flush() { if (cache) for (i = 1; i <= n; i++) print FILENAME ":" at[i] " " p[i]; cache = 0; n = 0; block = 0 }
    FNR == 1 { flush() }
    /^ *- / && match($0, /^ */) && RLENGTH <= 6 { flush() }
    /^  [a-z]/ { flush() }
    /uses: actions\/cache(\/restore|\/save)?@/ { cache = 1 }
    block && /^ *[a-z-]+:/ { block = 0 }
    block && NF { v = $0; sub(/^ */, "", v); n++; p[n] = v; at[n] = FNR; next }
    /^ +path: *\|$/ { block = 1; next }
    /^ +path: / { v = $0; sub(/^ +path: */, "", v); n++; p[n] = v; at[n] = FNR }
    END { flush() }
  ' "$@"
}
# I6: under third_party/, the caches hold the archives, the toolchain of
# wasm and the host tools only
if cache_paths "$WORKFLOWS"/*.yml | awk '$2 ~ /^third_party\// && $2 != "third_party/downloads" && $2 != "third_party/ghc-wasm" && $2 != "third_party/hosttools"' | grep -q .; then
  cache_paths "$WORKFLOWS"/*.yml | awk '$2 ~ /^third_party\// && $2 != "third_party/downloads" && $2 != "third_party/ghc-wasm" && $2 != "third_party/hosttools"' | sed 's/^/  /'
  ng "workflows: no cache holds an unpacked tree of third_party/ (docs/adr/0243, I6)"
else ok; fi
printf '      - uses: actions/cache@v6\n        with:\n          path: |\n            third_party/downloads\n            third_party/shem\n          key: k\n      - uses: actions/cache/save@v6\n        with:\n          path: third_party/nvim\n' >"$WORK/paths.yml"
if [ "$(cache_paths "$WORK/paths.yml" | awk '{print $2}' | tr '\n' ' ')" = "third_party/downloads third_party/shem third_party/nvim " ]; then ok; else ng "test.sh: cache_paths reads a path and the lines of a path block"; fi
# saves_of_downloads FILE...: "FILE:LINE IF" of each step of
# actions/cache/save whose path is third_party/downloads
saves_of_downloads() {
  awk '
    function flush() { if (save && dl) print FILENAME ":" at " " cond; save = 0; dl = 0; cond = "" }
    FNR == 1 { flush() }
    /^ *- / && match($0, /^ */) && RLENGTH <= 6 { flush(); at = FNR }
    /^  [a-z]/ { flush() }
    /uses: actions\/cache\/save@/ { save = 1 }
    /third_party\/downloads/ { dl = 1 }
    /^ +if: / { cond = $0 }
  ' "$@"
}
# I7: only a push to main saves the archives
SAVES=$(saves_of_downloads "$WORKFLOWS"/*.yml)
if [ -n "$SAVES" ] && ! printf '%s\n' "$SAVES" | grep -vF "github.ref == 'refs/heads/main'" | grep -q .; then ok; else
  printf '%s\n' "$SAVES" | sed 's/^/  /'
  ng "workflows: each save of third_party/downloads is on main only (docs/adr/0243, I7)"
fi
# each job that fetches restores the archives of its own key, without
# restore-keys, and saves them on main
for jk in "ci.yml cache-dist downloads-build-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('scripts/fetch-wasmtime.sh') }}" \
  "ci.yml native-deps downloads-native-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('scripts/fetch-sofel.sh', 'scripts/fetch-emet.sh') }}" \
  "release.yml build downloads-release-build-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('scripts/fetch-wasmtime.sh', 'scripts/fetch-sofel.sh', 'scripts/fetch-emet.sh', 'scripts/release/fetch-gmp.sh') }}" \
  "ci.yml format downloads-format-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('scripts/ci/fetch-hlint.sh') }}" \
  "ci.yml visual downloads-visual-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('scripts/visual/fetch-shem.sh') }}" \
  "ci.yml editors downloads-editors-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('tools/editors/helix/test.sh') }}" \
  "ci.yml editors-lsp downloads-editors-lsp-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('tools/editors/fetch-nvim.sh') }}" \
  "models.yml models downloads-models-\${{ runner.os }}-\${{ runner.arch }}-\${{ hashFiles('scripts/models/check.sh') }}"; do
  set -- $jk
  wf=$1 job=$2
  shift 2
  key=$*
  JL=$(awk -v j="  $job:" '$0 == j { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$WORKFLOWS/$wf")
  if printf '%s\n' "$JL" | grep -A4 'uses: actions/cache/restore@' | grep -qxF "          key: $key" &&
    printf '%s\n' "$JL" | grep -A4 'uses: actions/cache/save@' | grep -qxF '          path: third_party/downloads'; then ok; else
    ng "$wf: $job restores third_party/downloads by $key and saves it (docs/adr/0243)"
  fi
done
# golem-emet links emet, and the jobs that build golem-font, which links sofel,
# build it too: a job that fetches sofel fetches emet, or its build finds no
# emet.h (root ADR 0659), and the keys of the caches of ci.yml name fetch-emet.sh with
# fetch-sofel.sh, or they never hit
NO_EMET=$(for wf in "$WORKFLOWS"/*.yml; do
  awk -v f="$(basename "$wf")" '
    function report() { if (sofel && !emet) print f ": " job }
    /^  [a-z][a-z0-9-]*:$/ { report(); job = $1; sofel = emet = 0 }
    /^ *#/ || /hashFiles/ { next }
    /scripts\/fetch-sofel\.sh/ { sofel = 1 }
    /scripts\/fetch-emet\.sh/ { emet = 1 }
    END { report() }' "$wf"
done)
if [ -z "$NO_EMET" ]; then ok; else
  printf '%s\n' "$NO_EMET" | sed 's/^/  /'
  ng "workflows: a job that runs fetch-sofel.sh runs fetch-emet.sh (root ADR 0659)"
fi
OLD_KEYS=$(grep -nE "^ +(key|restore-keys): (dist|dist-wasm|downloads-native)-.*'scripts/fetch-sofel\.sh'\)" "$WORKFLOWS"/*.yml)
if [ -z "$OLD_KEYS" ]; then ok; else
  printf '%s\n' "$OLD_KEYS" | sed 's/^/  /'
  ng "workflows: the keys of dist-newstyle, dist-wasm and the archives name fetch-emet.sh (root ADR 0659)"
fi
if grep -q 'restore-keys: downloads-' "$WORKFLOWS"/*.yml; then ng "workflows: the archives have no restore-keys (docs/adr/0243)"; else ok; fi
# the archives of build are restored before the wasmtime C API; cache-dist,
# which restores them by the same key, saves them on a push to main, and no
# runner of build saves them (root ADR 0416)
BJ=$(job_lines build)
DL_AT=$(printf '%s\n' "$BJ" | grep -n 'key: downloads-build-' | head -1 | cut -d: -f1)
WT_AT=$(printf '%s\n' "$BJ" | grep -n 'name: wasmtime C API' | head -1 | cut -d: -f1)
if [ -n "$DL_AT" ] && [ -n "$WT_AT" ] && [ "$DL_AT" -lt "$WT_AT" ]; then ok; else ng "ci.yml: build restores the archives before the wasmtime C API (docs/adr/0243)"; fi
if printf '%s\n' "$BJ" | grep -qF 'uses: actions/cache/save@'; then ng "ci.yml: no runner of build saves a cache (root ADR 0416)"; else ok; fi
# the steps that fetch have a timeout-minutes, and no timeout of 300
# seconds around them
for f in scripts/fetch-wasmtime.sh scripts/ci/fetch-hlint.sh scripts/visual/fetch-shem.sh tools/editors/fetch-nvim.sh tools/editors/helix/test.sh; do
  STEP=$(awk -v s="$f" '/^      - /{ if (found) exit; s0 = "" } { s0 = s0 $0 "\n" } index($0, s) && /run: / { found = 1 } END { if (found) printf "%s", s0 }' "$CI_YML")
  if printf '%s\n' "$STEP" | grep -Eq '^        timeout-minutes: [0-9]+$' && ! printf '%s\n' "$STEP" | grep -q 'timeout -k 10 300'; then ok; else
    ng "ci.yml: the step that runs $f has a timeout-minutes, and no timeout -k 10 300 (docs/adr/0243)"
  fi
done
# so do the steps of browser.yml and release.yml; the fetch that runs in
# the background, epubcheck, is wrapped in 600 seconds, more than the worst
# time of the retries of fetch-url.sh (docs/adr/0259, decision 4)
for wf_f in "browser.yml scripts/browser/fetch-chromium.sh" "browser.yml scripts/wasm/fetch-deno.sh" "browser.yml scripts/fetch-wasmtime.sh"; do
  set -- $wf_f
  STEP=$(awk -v s="$2" '/^      - /{ if (found) exit; s0 = "" } { s0 = s0 $0 "\n" } index($0, s) && /(run: |^ +timeout |^ +sh )/ { found = 1 } END { if (found) printf "%s", s0 }' "$WORKFLOWS/$1")
  if printf '%s\n' "$STEP" | grep -Eq '^        timeout-minutes: [0-9]+$' && ! printf '%s\n' "$STEP" | grep -q 'timeout -k 10 300' &&
    [ "$(printf '%s\n' "$STEP" | grep -c 'scripts/')" -eq 1 ]; then ok; else
    ng "$1: the step that runs $2 runs it alone, has a timeout-minutes, and no timeout -k 10 300 (docs/adr/0259, decision 4)"
  fi
done
if grep -n 'timeout -k 10 300' "$WORKFLOWS"/*.yml | grep -Eq 'fetch-|epubcheck-install'; then
  ng "workflows: no fetch is wrapped in timeout -k 10 300 (docs/adr/0259, decision 4)"
else ok; fi
# the nix of verapdf fetches nixpkgs with the token of the job
VB=$(job_lines verapdf | awk '/^      - /{ if (found) exit; s = "" } { s = s $0 "\n" } /nix build / { found = 1 } END { if (found) printf "%s", s }')
if printf '%s\n' "$VB" | grep -qxF '          NIX_CONFIG: access-tokens = github.com=${{ github.token }}'; then ok; else ng "ci.yml: the nix build of verapdf has NIX_CONFIG with access-tokens = github.com= (docs/adr/0243)"; fi

# the native alex and happy read their templates from data files, which
# the cabal store of the runner that built them had: the cache of the host
# tools keeps them too, and the wasm jobs point alex_datadir and
# happy_lib_datadir at them, so that a hit of the host tools builds the
# wasm store without that cabal store (docs/adr/0243, after the run
# 42537562660 that missed the toolchain)
for wf in ci.yml release.yml; do
  WJ=$(awk '$0 == "  wasm:" { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$WORKFLOWS/$wf")
  if printf '%s\n' "$WJ" | grep -qxF '      alex_datadir: ${{ github.workspace }}/third_party/hosttools/alex-data' &&
    printf '%s\n' "$WJ" | grep -qxF '      happy_lib_datadir: ${{ github.workspace }}/third_party/hosttools/happy-lib-data' &&
    printf '%s\n' "$WJ" | grep -qF 'key: hosttools-alex-3.5.4.2-happy-2.2-data-' &&
    printf '%s\n' "$WJ" | grep -qF 'AlexTemplate.hs' && printf '%s\n' "$WJ" | grep -qF 'HappyTemplate.hs'; then ok; else
    ng "$wf: the cache of the native alex and happy has their data files, and the wasm job points them there"
  fi
done

# ---------------------------------------------------------------- ci.yml and the caches of GHC and the index
# (docs/adr/0141-smaller-ghc-and-hackage-index-caches.md)

# the Hackage index is cached as one directory, and the step of cabal
# update removes 01-index.tar.gz before the cache is saved at the end of
# the job: a line with ! in the path of actions/cache took nothing out
# (docs/adr/0152)
INDEX_STEP="name: Cache the Hackage index"
if step_has "$INDEX_STEP" '          path: ~/.cabal/packages/hackage.haskell.org' &&
  ! step_has "$INDEX_STEP" '!~/.cabal' &&
  step_has "$INDEX_STEP" "key: hackage-index-no-gz-cabal-\${{ env.CABAL_VERSION }}-\${{ hashFiles('cabal.project.freeze') }}"; then ok; else
  ng "ci.yml: the Hackage index is cached as one directory under hackage-index-no-gz-"
fi
UPDATE_STEP="- if: steps.index.outputs.cache-hit != 'true'"
UPD_AT=$(build_lines | grep -nF -- "$UPDATE_STEP" | head -1 | cut -d: -f1)
if [ -n "$UPD_AT" ] && build_lines | sed -n "$UPD_AT,\$p" | awk 'NR > 1 && /^      - / { done = 1 } !done { print }' >"$WORK/update-step" &&
  grep -n 'cabal update' "$WORK/update-step" >/dev/null &&
  [ "$(grep -n '^ *cabal update$' "$WORK/update-step" | cut -d: -f1)" -lt "$(grep -n '^ *rm ~/.cabal/packages/hackage.haskell.org/01-index.tar.gz$' "$WORK/update-step" | cut -d: -f1)" ]; then ok; else
  ng "ci.yml: the step of cabal update removes 01-index.tar.gz after cabal update"
fi
# a ! line works in actions/cache only with patterns of single files, which
# no check of the path catches: no step of actions/cache has one
if grep -n -A6 'uses: actions/cache' "$CI_YML" | grep -Eq '^[0-9]+-\s+!'; then ng "ci.yml: no path of actions/cache has a line with !"; else ok; fi
# GHC is cached without its documentation and its libraries for profiling
if step_has "name: Cache GHC" 'key: ghc-${{ env.GHC_VERSION }}-${{ runner.os }}-${{ runner.arch }}-${{ env.ImageOS }}-slim-cabal-${{ env.CABAL_VERSION }}'; then ok; else
  ng "ci.yml: the key of the cache of GHC ends in -slim-cabal- and the version of cabal (root ADR 0816)"
fi
SLIM_STEP="name: The files of GHC that CI does not read"
if step_if "$SLIM_STEP" "if: steps.ghc.outputs.cache-hit != 'true'" &&
  build_lines | grep -B1 -F 'name: Cache GHC' | grep -qx '      - id: ghc'; then ok; else
  ng "ci.yml: the files of GHC are removed only when the cache of GHC missed"
fi
if step_has "$SLIM_STEP" 'rm -rf "$GHC_DIR/share/doc"' &&
  step_has "$SLIM_STEP" "find \"\$GHC_DIR\" -type f \\( -name '*_p.a' -o -name '*.p_hi' \\) -delete"; then ok; else
  ng "ci.yml: the documentation and the libraries for profiling are removed from GHC"
fi
SETUP_AT=$(build_lines | grep -n 'uses: haskell-actions/setup@' | head -1 | cut -d: -f1)
SLIM_AT=$(build_lines | grep -nF "$SLIM_STEP" | head -1 | cut -d: -f1)
CBUILD_AT=$(build_lines | grep -n -- '- id: build$' | head -1 | cut -d: -f1)
if [ -n "$SETUP_AT" ] && [ -n "$SLIM_AT" ] && [ -n "$CBUILD_AT" ] && [ "$SETUP_AT" -lt "$SLIM_AT" ] && [ "$SLIM_AT" -lt "$CBUILD_AT" ]; then ok; else
  ng "ci.yml: the files of GHC are removed after haskell-actions/setup and before cabal build"
fi

# ---------------------------------------------------------------- ci.yml and the times of setup-config
# (docs/adr/0147-touch-setup-config-after-restoring-dist.md)

# the setup-config of the restored dist-newstyle are made newer than the
# .cabal files of the checkout, after the restore and before cabal build,
# so that Setup does not configure every test suite again
TOUCH_STEP="name: The setup-config of dist-newstyle newer than the .cabal files"
if step_has "$TOUCH_STEP" 'find dist-newstyle -name setup-config -exec touch {} +'; then ok; else
  ng "ci.yml: a step touches the setup-config of dist-newstyle"
fi
RESTORE_AT=$(build_lines | grep -n 'name: Restore dist-newstyle' | head -1 | cut -d: -f1)
TOUCH_AT=$(build_lines | grep -nF "$TOUCH_STEP" | head -1 | cut -d: -f1)
CB_AT=$(build_lines | grep -n -- '- id: build$' | head -1 | cut -d: -f1)
if [ -n "$RESTORE_AT" ] && [ -n "$TOUCH_AT" ] && [ -n "$CB_AT" ] && [ "$RESTORE_AT" -lt "$TOUCH_AT" ] && [ "$TOUCH_AT" -lt "$CB_AT" ]; then ok; else
  ng "ci.yml: the setup-config are touched after Restore dist-newstyle and before cabal build"
fi

# ---------------------------------------------------------------- release.yml and mise.toml
# (docs/adr/0044-release-workflow-hardening.md)

# Claude Code is pinned to an exact version in mise.toml
MISE_TOML=$HERE/../../mise.toml
if grep -Eq '^"npm:@anthropic-ai/claude-code" = \{ *version = "[0-9]+\.[0-9]+\.[0-9]+"' "$MISE_TOML"; then ok; else ng "mise.toml: Claude Code at an exact version"; fi
RELEASE_YML=$HERE/../../.github/workflows/release.yml
job_of() { # job_of WORKFLOW JOB: the lines of the job
  awk -v job="  $2:" '/^jobs:/ { on = 1; next } on && /^[^ #]/ { on = 0 } on && /^  [a-z][a-z0-9-]*:$/ { inj = ($0 == job) } on && inj' "$1"
}
perms_of() { # perms_of WORKFLOW JOB: the permissions of the job, one per line
  job_of "$1" "$2" | awk '/^    permissions:/ { on = 1; next } on && /^    [^ ]/ { on = 0 } on { sub(/^ +/, ""); print }'
}
if [ "$(perms_of "$RELEASE_YML" notes)" = "contents: read" ]; then ok; else ng "release.yml: the notes job has contents: read only"; fi
if job_of "$RELEASE_YML" notes | grep -q 'jdx/mise-action@'; then ok; else ng "release.yml: the notes job installs Claude Code with mise"; fi
if job_of "$RELEASE_YML" release | grep -Eiq 'npm|mise|claude'; then ng "release.yml: the release job has no npm, mise nor Claude Code"; else ok; fi
if job_of "$RELEASE_YML" release | grep -q '^      - release$\|needs:.*notes'; then ok; else ng "release.yml: the release job needs the notes job"; fi
if grep -q 'npm install' "$RELEASE_YML"; then ng "release.yml: no npm install"; else ok; fi
# a patch is checked on the inputs of its base, and the release waits for it (docs/adr/0212)
if job_of "$RELEASE_YML" release | grep -q 'needs:.*patch'; then ok; else ng "release.yml: the release job needs the patch job"; fi
if job_of "$RELEASE_YML" patch | grep -q 'scripts/release/check-patch-output.sh'; then ok; else ng "release.yml: the patch job runs check-patch-output.sh"; fi
if job_of "$RELEASE_YML" version | grep -q 'patch-base='; then ok; else ng "release.yml: the version job writes patch-base"; fi

# every job that runs haskell-actions/setup gives cabal CABAL_DIR=$HOME/.cabal
# before it and checks the directories cabal uses after it, before the cache
# of the Hackage index, under the same if: (docs/adr/0201), and also when
# the cache of GHC skips haskell-actions/setup (root ADR 0816)
CABAL_DIR_RUN='run: echo "CABAL_DIR=$HOME/.cabal" >> "$GITHUB_ENV"'
step_line() { # step_line WORKFLOW JOB TEXT: the line in the job of the first step that has TEXT
  job_of "$1" "$2" | awk -v t="$3" '/^      - / { s = NR } index($0, t) { print s; exit }'
}
step_cond() { # step_cond WORKFLOW JOB TEXT: the if: of the first step that has TEXT
  job_of "$1" "$2" | awk -v t="$3" '
    /^      - / { if (found) exit; c = "" }
    { u = $0; sub(/^      - /, "        ", u) }
    u ~ /^        if: / { c = u; sub(/^        if: /, "", c) }
    index($0, t) { found = 1 }
    END { if (found) print c }'
}
cabal_dir_case() { # cabal_dir_case WORKFLOW JOB NAME
  if [ "$(grep -cF 'uses: haskell-actions/setup@' "$1")" = "$(grep -cF "$CABAL_DIR_RUN" "$1")" ]; then ok; else
    ng "$3: as many steps give CABAL_DIR as run haskell-actions/setup (docs/adr/0201)"
  fi
  setup=$(step_line "$1" "$2" 'uses: haskell-actions/setup@')
  give=$(step_line "$1" "$2" "$CABAL_DIR_RUN")
  check=""
  for key in config-file:config remote-repo-cache:packages store-dir:store; do
    l=$(step_line "$1" "$2" "test \"\$(cabal path -z --${key%%:*})\" = \"\$HOME/.cabal/${key#*:}\"")
    if [ -n "$l" ] && { [ -z "$check" ] || [ "$l" = "$check" ]; }; then check=$l; else check=none; fi
  done
  if [ -n "$setup" ] && [ -n "$give" ] && [ "$give" -lt "$setup" ]; then ok; else
    ng "$3: CABAL_DIR is given before haskell-actions/setup (docs/adr/0201)"
  fi
  if [ -n "$setup" ] && [ "$check" != none ] && [ "$check" -gt "$setup" ]; then ok; else
    ng "$3: a step after haskell-actions/setup checks that cabal uses ~/.cabal (docs/adr/0201)"
  fi
  cond=$(step_cond "$1" "$2" 'uses: haskell-actions/setup@' | sed -e "s/^steps\.ghc\.outputs\.cache-hit != 'true'\$//" -e "s/ && steps\.ghc\.outputs\.cache-hit != 'true'\$//")
  if [ -n "$setup" ] && [ "$(step_cond "$1" "$2" "$CABAL_DIR_RUN")" = "$cond" ] &&
    [ "$(step_cond "$1" "$2" 'cabal path -z --config-file')" = "$cond" ]; then ok; else
    ng "$3: the steps of CABAL_DIR have the if: of haskell-actions/setup but the cache of GHC (docs/adr/0201, root ADR 0816)"
  fi
}
cabal_dir_case "$CI_YML" build "ci.yml: build"
cabal_dir_case "$HERE/../../.github/workflows/race.yml" race "race.yml: race"
cabal_dir_case "$RELEASE_YML" build "release.yml: build"
cabal_dir_case "$HERE/../../.github/workflows/parser-fmt-proofs.yml" prove "parser-fmt-proofs.yml: prove"
cabal_dir_case "$HERE/../../.github/workflows/parser-fmt-proofs.yml" nightly-cli "parser-fmt-proofs.yml: nightly-cli"
cabal_dir_case "$HERE/../../.github/workflows/pagination-proof.yml" check "pagination-proof.yml: check"
for w in "$CI_YML:build" "$HERE/../../.github/workflows/race.yml:race"; do
  index=$(step_line "${w%:*}" "${w##*:}" 'path: ~/.cabal/packages/hackage.haskell.org')
  check=$(step_line "${w%:*}" "${w##*:}" 'cabal path -z --config-file')
  if [ -n "$index" ] && [ -n "$check" ] && [ "$check" -lt "$index" ]; then ok; else
    ng "$(basename "${w%:*}"): ${w##*:}: cabal's directory is checked before the cache of the Hackage index (docs/adr/0201)"
  fi
done

# the grammar model of the proofs runs only at night, by hand, or with the
# input grammar: true; ci.yml calls the workflow without it (docs/adr/0484)
PFP_YML=$HERE/../../.github/workflows/parser-fmt-proofs.yml
pfp_on() { awk '/^on:/ { on = 1; next } on && /^[^ #]/ { on = 0 } on' "$PFP_YML"; }
pfp_input() { pfp_on | awk '/^      grammar:$/ { on = 1; next } on && !/^        / { on = 0 } on && !/^ *description:/ { sub(/^ +/, ""); print }'; }
if [ "$(pfp_input)" = "$(printf 'type: boolean\ndefault: false')" ]; then ok; else ng "parser-fmt-proofs.yml: workflow_call has the boolean input grammar, false by default (docs/adr/0484)"; fi
if [ "$(pfp_on | grep -c '^  [a-z_]*:')" = 3 ] && pfp_on | grep -q '^  workflow_call:$' && pfp_on | grep -q '^  schedule:$' && pfp_on | grep -q '^  workflow_dispatch:$'; then ok; else ng "parser-fmt-proofs.yml: started by workflow_call, schedule and workflow_dispatch only (docs/adr/0484)"; fi
PFP_ALL='["arguments/Arguments", "tables/Table", "grammar"]'
PFP_PR='["arguments/Arguments", "tables/Table"]'
PFP_MODEL="        model: \${{ fromJSON((github.event_name == 'schedule' || github.event_name == 'workflow_dispatch' || inputs.grammar) && '$PFP_ALL' || '$PFP_PR') }}"
if [ "$(job_of "$PFP_YML" prove | grep '^        model:')" = "$PFP_MODEL" ]; then ok; else ng "parser-fmt-proofs.yml: prove checks grammar only on schedule, workflow_dispatch or grammar: true (docs/adr/0484)"; fi
if job_of "$PFP_YML" prove | grep -q '^ *include:\|^ *exclude:'; then ng "parser-fmt-proofs.yml: prove has no include: nor exclude: besides the model list (docs/adr/0484)"; else ok; fi
if [ "$(job_lines parser-fmt-proofs | grep -v '^ *#' | grep -v '^$')" = "$(printf '    needs: [changes]\n    if: needs.changes.outputs.build == '"'"'true'"'"'\n    uses: ./.github/workflows/parser-fmt-proofs.yml\n')" ]; then ok; else ng "ci.yml: parser-fmt-proofs calls the proofs without the input grammar (docs/adr/0484)"; fi
if [ "$(job_of "$PFP_YML" nightly-cli | grep '^    if:')" = "    if: github.event_name == 'schedule'" ]; then ok; else ng "parser-fmt-proofs.yml: nightly-cli runs on schedule only (docs/adr/0484)"; fi

# the shape of the grammar model is checked once on every pull request that
# builds, on the x86-64 runner of tests-rest-a (root ADR 0795)
SHAPE_IF="        if: matrix.tests && matrix.suites == 'rest-a' && matrix.runner == 'ubuntu-24.04'"
# the steps of the job $2 of the workflow $1 that run check-deferred.mjs
shape_steps() {
  job_of "$1" "$2" | awk '
    function flush() { if (step ~ /check-deferred\.mjs/) printf "%s", step; step = "" }
    /^ *#/ { next }
    /^      - / { flush() }
    { step = step $0 "\n" }
    END { flush() }'
}
# the grammar and the list that the job $2 of the workflow $1 gives it
shape_paths() { shape_steps "$1" "$2" | sed -n 's/.*check-deferred\.mjs" \([^ ]*\) \([^ ]*\) .*/\1 \2/p'; }
shape_dir() { shape_steps "$1" "$2" | sed -n 's/^ *grammar=//p'; }
shape_i1() { [ "$(shape_steps "$1" build | grep -c 'check-deferred\.mjs')" = 1 ] && [ "$(shape_steps "$1" build | grep '^        if:')" = "$SHAPE_IF" ]; }
shape_i2() {
  ! shape_steps "$1" build | grep -q 'continue-on-error' &&
    [ "$(shape_steps "$1" build | sed -n '/if ! node .*check-deferred\.mjs/,/^ *fi$/p' | grep -c '^ *exit 1$')" = 1 ]
}
shape_i3() {
  [ -n "$(shape_paths "$1" build)" ] && [ "$(shape_paths "$1" build)" = "$(shape_paths "$PFP_YML" prove)" ] &&
    [ -n "$(shape_dir "$1" build)" ] && [ "$(shape_dir "$1" build)" = "$(shape_dir "$PFP_YML" prove)" ]
}
for i in 1 2 3; do
  if "shape_i$i" "$CI_YML"; then ok; else ng "root ADR 0795 I$i: ci.yml as it is"; fi
done
shape_broken() { # shape_broken INVARIANT NAME AWK: the copy that AWK makes breaks the invariant
  awk "$3" "$CI_YML" >"$WORK/shape.yml"
  if cmp -s "$CI_YML" "$WORK/shape.yml"; then ng "root ADR 0795 I$1: $2: the copy is not changed"; fi
  if "shape_i$1" "$WORK/shape.yml"; then ng "root ADR 0795 I$1: $2"; else ok; fi
}
SHAPE_AT='/^      - / { on = /name: The grammar has the shape of its Lean model/ }'
shape_broken 1 "no step" "$SHAPE_AT"' !on'
shape_broken 1 "two steps" "$SHAPE_AT"' on { copy = copy $0 "\n" } copy && !on { printf "%s", copy; copy = "" } 1'
shape_broken 1 "on the runner of rest-b" "$SHAPE_AT"' on { sub(/rest-a/, "rest-b") } 1'
shape_broken 2 "continue-on-error" "$SHAPE_AT"' 1; on && /name:/ { print "        continue-on-error: true" }'
shape_broken 2 "no exit 1" "$SHAPE_AT"' !(on && /exit 1/)'
shape_broken 3 "another list" "$SHAPE_AT"' on { sub(/deferred-choices\.txt/, "other.txt") } 1'

# the pagination proof runs at night and by hand only, building every package
# and running check.sh, never from ci.yml (docs/adr/0485)
PPF_YML=$HERE/../../.github/workflows/pagination-proof.yml
ppf_on() { awk '/^on:/ { on = 1; next } on && /^[^ #]/ { on = 0 } on' "$PPF_YML" 2>/dev/null; }
if [ "$(ppf_on | grep '^  [a-z_]*:')" = "$(printf '  schedule:\n  workflow_dispatch:')" ] && ppf_on | grep -qx '    - cron: "47 18 \* \* \*"'; then ok; else ng "pagination-proof.yml: started by schedule (47 18 * * *) and workflow_dispatch only (docs/adr/0485)"; fi
if job_of "$PPF_YML" check 2>/dev/null | grep -qx '        run: sh experiments/pagination-proof/check.sh'; then ok; else ng "pagination-proof.yml: check runs experiments/pagination-proof/check.sh (docs/adr/0485)"; fi
if job_of "$PPF_YML" check 2>/dev/null | grep -qx '        run: sh experiments/interval-reuse-proof/check.sh'; then ok; else ng "pagination-proof.yml: check runs experiments/interval-reuse-proof/check.sh (root ADR 0893)"; fi
if job_of "$PPF_YML" check 2>/dev/null | grep -qx "        run: cabal test golem-layout-test --test-options='-p 0893'"; then ok; else ng "pagination-proof.yml: check reads many books for root ADR 0893"; fi
if [ "$(step_line "$PPF_YML" check 'run: cabal build all' 2>/dev/null)" != "" ] && [ "$(step_line "$PPF_YML" check 'run: cabal build all' 2>/dev/null)" -lt "$(step_line "$PPF_YML" check 'run: sh experiments/pagination-proof/check.sh' 2>/dev/null || echo 0)" ]; then ok; else ng "pagination-proof.yml: check builds all packages before check.sh (docs/adr/0485)"; fi
if job_of "$PPF_YML" check 2>/dev/null | grep -qx '    timeout-minutes: 120'; then ok; else ng "pagination-proof.yml: check has timeout-minutes: 120 (docs/adr/0485)"; fi
if grep -q 'pagination-proof' "$CI_YML"; then ng "ci.yml: does not call the pagination proof (docs/adr/0485)"; else ok; fi

# mise itself is pinned to an exact version and the SHA-256 of its linux-x64
# binary, with the same values in ci.yml and release.yml, and every step of
# jdx/mise-action passes both (docs/adr/0085)
top_env() { # top_env WORKFLOW: the lines of the top-level env
  awk '/^env:$/ { on = 1; next } on && /^[^ #]/ { on = 0 } on' "$1"
}
env_value() { # env_value WORKFLOW NAME: the quoted value of NAME in the top-level env
  top_env "$1" | awk -v name="  $2: " 'index($0, name) == 1 { v = substr($0, length(name) + 1); gsub(/"/, "", v); print v }'
}
mise_steps() { # mise_steps WORKFLOW: the number of steps of jdx/mise-action
  grep -c 'uses: jdx/mise-action@' "$1"
}
mise_pinned_steps() { # mise_pinned_steps WORKFLOW: the steps of jdx/mise-action whose with: has the pinned version and SHA-256
  awk '
    function indent(s) { match(s, /^ */); return RLENGTH }
    function close_step() { if (instep && v && h) n++; instep = 0; inwith = 0 }
    {
      t = $0
      sub(/^ +/, "", t)
      if (instep && t != "" && indent($0) <= dash) close_step()
      if (instep) {
        if (inwith && t != "" && indent($0) <= wi) inwith = 0
        if (t == "with:") { inwith = 1; wi = indent($0) }
        else if (inwith && t == "version: ${{ env.MISE_VERSION }}") v = 1
        else if (inwith && t == "sha256: ${{ env.MISE_SHA256 }}") h = 1
      }
      if (index($0, "uses: jdx/mise-action@") > 0) {
        close_step()
        instep = 1; v = 0; h = 0
        dash = indent($0)
        if (substr(t, 1, 2) != "- ") dash -= 2
      }
    }
    END { close_step(); print n + 0 }' "$1"
}
# the patterns are in variables: written inside "$(...)", they matched
# nothing under bash 3.2, the sh of macOS
MISE_VERSION_RE='^  MISE_VERSION: "[0-9]{4}\.[0-9]{1,2}\.[0-9]+"$'
MISE_SHA256_RE='^  MISE_SHA256: "[0-9a-f]{64}"$'
for wf in "$CI_YML" "$RELEASE_YML"; do
  name=${wf##*/}
  if [ "$(top_env "$wf" | grep -Ec "$MISE_VERSION_RE")" -eq 1 ] &&
    [ "$(top_env "$wf" | grep -c 'MISE_VERSION')" -eq 1 ]; then ok; else
    ng "$name: one MISE_VERSION at an exact version in the top-level env"
  fi
  if [ "$(top_env "$wf" | grep -Ec "$MISE_SHA256_RE")" -eq 1 ] &&
    [ "$(top_env "$wf" | grep -c 'MISE_SHA256')" -eq 1 ]; then ok; else
    ng "$name: one MISE_SHA256 of 64 lowercase hex digits in the top-level env"
  fi
  MS=$(mise_steps "$wf")
  if [ "$MS" -gt 0 ] && [ "$(mise_pinned_steps "$wf")" -eq "$MS" ]; then ok; else
    ng "$name: every step of jdx/mise-action passes version and sha256 from the env"
  fi
done
if [ -n "$(env_value "$CI_YML" MISE_VERSION)" ] &&
  [ "$(env_value "$CI_YML" MISE_VERSION)" = "$(env_value "$RELEASE_YML" MISE_VERSION)" ]; then ok; else
  ng "ci.yml and release.yml: the same MISE_VERSION"
fi
if [ -n "$(env_value "$CI_YML" MISE_SHA256)" ] &&
  [ "$(env_value "$CI_YML" MISE_SHA256)" = "$(env_value "$RELEASE_YML" MISE_SHA256)" ]; then ok; else
  ng "ci.yml and release.yml: the same MISE_SHA256"
fi
# the SHA-256 is of the linux-x64 binary
if [ "$(job_of "$RELEASE_YML" notes | grep -cx '    runs-on: ubuntu-24.04')" -eq 1 ]; then ok; else ng "release.yml: the notes job runs on ubuntu-24.04"; fi
if [ "$(job_of "$CI_YML" release-scripts | grep -cx '    runs-on: ubuntu-24.04')" -eq 1 ]; then ok; else ng "ci.yml: release-scripts runs on ubuntu-24.04"; fi

# the checks of the release (docs/adr/0230): the wasm archive is checked
# right after package-wasm.sh makes it, and the attestations after the draft
# release is made, with the SHA256SUMS of the release against dist/
wasm_pack=$(step_line "$RELEASE_YML" wasm 'sh scripts/release/package-wasm.sh')
wasm_check=$(step_line "$RELEASE_YML" wasm 'sh scripts/release/check-wasm-archive.sh')
if [ -n "$wasm_pack" ] && [ -n "$wasm_check" ] && [ "$wasm_check" -gt "$wasm_pack" ]; then ok; else ng "release.yml: the wasm job runs check-wasm-archive.sh after package-wasm.sh (docs/adr/0230)"; fi
rel_create=$(step_line "$RELEASE_YML" release 'gh release create')
rel_verify=$(step_line "$RELEASE_YML" release 'gh attestation verify')
if [ -n "$rel_create" ] && [ -n "$rel_verify" ] && [ "$rel_verify" -gt "$rel_create" ]; then ok; else ng "release.yml: the release job runs gh attestation verify after gh release create (docs/adr/0230, I3)"; fi
if job_of "$RELEASE_YML" release | awk -v s="$rel_verify" 'NR >= s' | grep -q 'gh attestation verify "$f" -R tett23/golem' &&
  job_of "$RELEASE_YML" release | awk -v s="$rel_verify" 'NR >= s' | grep -q 'gh release download "$TAG" -p SHA256SUMS' &&
  job_of "$RELEASE_YML" release | awk -v s="$rel_verify" 'NR >= s' | grep -q 'sha256sum -c'; then ok; else
  ng "release.yml: the step of gh attestation verify checks dist/ against the SHA256SUMS of the release (docs/adr/0230, I3)"
fi
# the source of GMP is in SHA256SUMS: it is fetched before the sums are
# written and checked (docs/adr/0259, decision 1)
SUMS=$(job_of "$RELEASE_YML" release | awk '/^      - /{ if (found) exit; s = "" } { s = s $0 "\n" } /cat golem-\*\.tar\.gz\.sha256 > SHA256SUMS/ { found = 1 } END { if (found) printf "%s", s }')
gmp_fetch=$(printf '%s\n' "$SUMS" | grep -n 'scripts/release/fetch-gmp.sh' | head -1 | cut -d: -f1)
gmp_sum=$(printf '%s\n' "$SUMS" | grep -nxF '          sha256sum gmp-*.tar.xz >> SHA256SUMS' | head -1 | cut -d: -f1)
sums_check=$(printf '%s\n' "$SUMS" | grep -nxF '          sha256sum -c SHA256SUMS' | head -1 | cut -d: -f1)
if [ -n "$gmp_fetch" ] && [ -n "$gmp_sum" ] && [ -n "$sums_check" ] && [ "$gmp_fetch" -lt "$gmp_sum" ] && [ "$gmp_sum" -lt "$sums_check" ]; then ok; else
  ng "release.yml: the release job fetches the source of GMP, adds it to SHA256SUMS and then checks SHA256SUMS (docs/adr/0259, decision 1)"
fi

# ---------------------------------------------------------------- step-timeouts.sh
# (docs/adr/0230)

# The fake gh answers with the copies of the API in testdata/step-timeouts/:
# runs.json and jobs-<id>.json are answers of GitHub of 2026-11-08, cut to
# the fields read; runs-2.json and jobs-1.json, a second page with a run
# whose steps failed and were cancelled, are made by hand. Every call is
# written to $WORK/gh.args.
ST=$WORK/step-timeouts
STD=$HERE/testdata/step-timeouts
mkdir -p "$ST"
cat >"$ST/gh" <<GH
#!/bin/sh
printf '%s\n' "\$*" >>"$WORK/gh.args"
[ -z "\${FAKE_GH_FAIL-}" ] || exit 1
for a in "\$@"; do
  case \$a in
    page=1) cat "$STD/runs.json"; exit 0 ;;
    page=2) cat "$STD/runs-2.json"; exit 0 ;;
    page=*) echo '{"total_count":5,"workflow_runs":[]}'; exit 0 ;;
    repos/tett23/golem/actions/runs/*/jobs)
      id=\${a#repos/tett23/golem/actions/runs/}
      cat "$STD/jobs-\${id%/jobs}.json"; exit ;;
  esac
done
exit 1
GH
chmod +x "$ST/gh"
step_timeouts() { rm -f "$WORK/gh.args"; GH=$ST/gh GITHUB_REPOSITORY=tett23/golem sh "$HERE/step-timeouts.sh" "$@"; }
: >"$WORK/in"
TAB=$(printf '\t')
run step_timeouts 2026-10-23 10
expect "step-timeouts: the runs with the steps, newest first" 0 "run${TAB}created${TAB}qpdf is installed${TAB}epubcheck is installed
42476899008${TAB}2026-11-08T11:42:09Z${TAB}success=3${TAB}success=1
42475288545${TAB}2026-11-08T11:20:12Z${TAB}success=8${TAB}success=2
1${TAB}2026-11-08T11:00:00Z${TAB}cancelled=1${TAB}failure=1 success=1"
if grep -qxF -- 'api -X GET repos/tett23/golem/actions/workflows/ci.yml/runs -f per_page=100 -f page=3' "$WORK/gh.args" 2>/dev/null; then ok; else ng "step-timeouts: the runs of ci.yml page by page until a page without a run"; fi
if grep -qF -- 'repos/tett23/golem/actions/runs/42475288545/jobs -f filter=all -f per_page=100' "$WORK/gh.args" 2>/dev/null; then ok; else ng "step-timeouts: the jobs of every attempt of a run"; fi
# the runs without the steps (build skipped for documents only) are not
# counted: two runs are the two newest that have the steps
run step_timeouts 2026-10-23 2
expect "step-timeouts: two runs with the steps" 0 "run${TAB}created${TAB}qpdf is installed${TAB}epubcheck is installed
42476899008${TAB}2026-11-08T11:42:09Z${TAB}success=3${TAB}success=1
42475288545${TAB}2026-11-08T11:20:12Z${TAB}success=8${TAB}success=2"
if ! grep -qF 'actions/runs/1/jobs' "$WORK/gh.args" 2>/dev/null; then ok; else ng "step-timeouts: no run is read after the count is reached"; fi
run step_timeouts 2026-10-23T00:00:00Z 1
expect "step-timeouts: a date and time" 0 "run${TAB}created${TAB}qpdf is installed${TAB}epubcheck is installed
42476899008${TAB}2026-11-08T11:42:09Z${TAB}success=3${TAB}success=1"
# the runs created after the time only, and no page after the one that
# reaches it: the filter created of the API gives at most 1000 runs
run step_timeouts 2026-11-08T11:30:00Z 10
expect "step-timeouts: the runs after a time" 0 "run${TAB}created${TAB}qpdf is installed${TAB}epubcheck is installed
42476899008${TAB}2026-11-08T11:42:09Z${TAB}success=3${TAB}success=1"
if ! grep -q 'page=2' "$WORK/gh.args" 2>/dev/null && ! grep -q 'created' "$WORK/gh.args" 2>/dev/null; then ok; else ng "step-timeouts: no page after the one that reaches the time, and no filter created"; fi
run step_timeouts 2026-11-08T11:00:00Z 10
expect "step-timeouts: a run created at the time is not after it" 0 "run${TAB}created${TAB}qpdf is installed${TAB}epubcheck is installed
42476899008${TAB}2026-11-08T11:42:09Z${TAB}success=3${TAB}success=1
42475288545${TAB}2026-11-08T11:20:12Z${TAB}success=8${TAB}success=2"
run step_timeouts 2026-10-23
expect "step-timeouts: one argument" 2
run step_timeouts 2026-10-23 x
expect "step-timeouts: a count that is not a number" 2
run step_timeouts 2026-10-23 0
expect "step-timeouts: a count of zero" 2
run step_timeouts yesterday 10
expect "step-timeouts: a date that is not of the API" 2
FAKE_GH_FAIL=1 run step_timeouts 2026-10-23 10
expect "step-timeouts: gh fails" 1
unset FAKE_GH_FAIL

# ---------------------------------------------------------------- gate.sh

gate() { sh "$HERE/gate.sh" "$@"; }
needs() { # needs NAME=RESULT...: the JSON of the needs context
  build=$1
  shift
  printf '{'
  sep=
  for nr in "$@"; do
    outputs='{}'
    if [ "${nr%%=*}" = changes ]; then outputs=$(printf '{"build":"%s"}' "$build"); fi
    printf '%s"%s":{"result":"%s","outputs":%s}' "$sep" "${nr%%=*}" "${nr#*=}" "$outputs"
    sep=,
  done
  printf '}\n'
}
needs true changes=success scripts-linux=success build=success build-outputs=success native-deps=success latex-import-wasm=success determinism=success visual=success release-scripts=success scripts-macos=success format=success plugins=success editors=success editors-lsp=success verapdf=success wasm=success wasm-compare=success parser-fmt-proofs=success parser-fmt-manuscripts=success sample-papers=success line-breaking-proof=success manuscript-conversion-proof=success emet=success emet-sources=success >"$WORK/in"
run gate
expect "gate: all succeeded" 0
needs false changes=success scripts-linux=success build=skipped build-outputs=skipped native-deps=skipped latex-import-wasm=skipped determinism=skipped visual=skipped release-scripts=skipped scripts-macos=skipped format=skipped plugins=skipped editors=skipped editors-lsp=skipped verapdf=skipped wasm=skipped wasm-compare=skipped parser-fmt-proofs=skipped parser-fmt-manuscripts=skipped sample-papers=skipped line-breaking-proof=skipped manuscript-conversion-proof=skipped emet=skipped emet-sources=skipped >"$WORK/in"
run gate
expect "gate: docs only" 0
needs true changes=success scripts-linux=success build=failure determinism=skipped visual=skipped release-scripts=success scripts-macos=success format=success plugins=success editors=success >"$WORK/in"
run gate
expect "gate: a failed build" 1
if grep -q 'build' "$WORK/err" && grep -q 'failure' "$WORK/err"; then ok; else ng "gate: the failed job is named"; fi
needs true changes=success scripts-linux=success build=success determinism=cancelled visual=cancelled release-scripts=success scripts-macos=success format=success plugins=success editors=success >"$WORK/in"
run gate
expect "gate: a cancelled job" 1
needs true changes=success scripts-linux=success build=success determinism=success visual=success release-scripts=success scripts-macos=success plugins=success editors=success >"$WORK/in"
run gate
expect "gate: a missing job" 1
if grep -q 'format' "$WORK/err"; then ok; else ng "gate: the missing job is named"; fi
needs true changes=success scripts-linux=success build=success determinism=success visual=failure release-scripts=success scripts-macos=success format=success plugins=success editors=success >"$WORK/in"
run gate
expect "gate: a failed visual (docs/adr/0095)" 1
if grep -q 'visual' "$WORK/err"; then ok; else ng "gate: the failed visual is named"; fi
echo 'not json' >"$WORK/in"
run gate
expect "gate: not JSON" 1

gate_needs() {
  build=$1
  job=$2
  result=$3
  set --
  for j in $(gate --names); do
    if [ "$j" = "$job" ]; then r=$result; else r=success; fi
    set -- "$@" "$j=$r"
  done
  needs "$build" "$@"
}
for job in $(gate --names); do
  for result in failure cancelled skipped; do
    gate_needs true "$job" "$result" >"$WORK/in"
    run gate
    expect "root_adr0681_i3_gate: $job is $result on a build" 1
  done
done
for job in changes scripts-linux; do
  gate_needs false "$job" skipped >"$WORK/in"
  run gate
  expect "root_adr0681_i3_gate: $job is required on a docs-only change" 1
done
gate_needs '' editors skipped >"$WORK/in"
run gate
expect "root_adr0681_i3_gate: an absent classification does not allow the editors to skip" 1

DOCS_YML=$HERE/../../.github/workflows/docs.yml
if job_of "$CI_YML" changes | grep -qxF '        run: sh scripts/ci/docs-refs.sh' &&
  job_of "$CI_YML" changes | grep -qxF '        run: sh scripts/ci/suite-limits.sh --check' &&
  job_of "$CI_YML" scripts-linux | grep -qxF '        run: sh scripts/ci/actions-pins.sh check' &&
  job_of "$DOCS_YML" adr | grep -q 'uses: tett23/adr-guard@' &&
  job_of "$DOCS_YML" textlint | grep -q 'run: sh scripts/ci/textlint.sh'; then
  ok
else
  ng "root_adr0681_i1_docs: document, record, existing budget and action-pin checks remain"
fi
if [ "$(job_of "$CI_YML" editors | sed -n 's/^    if: //p')" = "needs.changes.outputs.build != 'false'" ] &&
  [ "$(job_of "$CI_YML" editors | sed -n 's/^    needs: //p')" = changes ] &&
  [ "$(job_of "$CI_YML" scripts-linux | grep -c "^        if: needs.changes.outputs.build != 'false'$")" -eq 8 ] &&
  ! job_of "$CI_YML" scripts-linux | grep -q '^    if:'; then
  ok
else
  ng "root_adr0681_i1_docs: skip only the test environment, script tests and editors job"
fi

# Exercise the actual workflow step against commits with independent PR/push ranges.
classify_repo() (
  set -e
  git_repo "$WORK/classify"
  cd "$WORK/classify"
  mkdir -p scripts/ci docs/research
  printf '%s\n' '# Initial content' >README.md
  git add . && git commit -qm before
  git tag before
  cp "$HERE/changed-paths.sh" "$HERE/needs-build.sh" scripts/ci/
  git add . && git commit -qm classifier
  git tag classifier
  git checkout -qb topic
  printf 'study\n' >"docs/research/first
second.md"
  git add . && git commit -qm study
  printf 'other\n' >CONTRIBUTING
  git add . && git commit -qm contribution
  git tag docs-only
  git checkout -q main
  printf 'code\n' >code.hs
  git add . && git commit -qm code
  git tag with-code
  mkdir -p docs/research
  git mv code.hs docs/research/moved.md && git commit -qm rename
  git tag to-docs
  git mv docs/research/moved.md other.hs && git commit -qm back
  git tag from-docs
  git checkout -qb push-mixed with-code
  mkdir -p docs/research
  printf 'study\n' >docs/research/study.md
  git add . && git commit -qm study
  git checkout -q topic
  printf 'printf "false\\n"\n' >scripts/ci/needs-build.sh
  git add . && git commit -qm classifier-on-head
  git tag pr-changed-classifier
)
fixture "root ADR 0681 classification repository" classify_repo
job_of "$CI_YML" changes | awk '
  /^      - id: decide$/ { step = 1 }
  step && /^        run: \|/ { body = 1; next }
  body && /^          / { print substr($0, 11); next }
  body { exit }
' >"$WORK/classify-step"
# classify_step EVENT BASE HEAD [REF]: the output of the step, build or
# CLASSIFY_OUTPUT, on the commits of CLASSIFY_REPO
classify_step() (
  cd "${CLASSIFY_REPO:-$WORK/classify}" || exit 1
  event=$1
  base=$(git rev-parse --verify "$2" 2>/dev/null || printf '%s\n' "$2")
  head=$(git rev-parse --verify "$3") || exit 1
  git checkout -q --detach "$head" || exit 1
  output=$WORK/classification
  : >"$output"
  EVENT=$event PR_BASE=$base PR_HEAD=$head BEFORE=$base GITHUB_SHA=$head \
    GITHUB_REF=${4:-refs/heads/main} GITHUB_OUTPUT=$output RUNNER_TEMP=$WORK bash -eo pipefail "$WORK/classify-step" >/dev/null &&
    grep "^${CLASSIFY_OUTPUT:-build}=" "$output"
)
: >"$WORK/in"
run classify_step pull_request with-code docs-only
expect "root_adr0681_a1_events: PR uses merge base and retains a newline within its document path" 0 'build=false'
run classify_step push classifier docs-only refs/heads/topic
expect "root_adr0681_a1_events: a push to an existing named branch" 0 'build=false'
run classify_step push classifier push-mixed
expect "root_adr0681_a1_events: a multi-commit push includes the first commit" 0 'build=true'
run classify_step push with-code to-docs
expect "root_adr0681_i2_inputs: renaming code to docs builds" 0 'build=true'
run classify_step push to-docs from-docs
expect "root_adr0681_i2_inputs: renaming docs to code builds" 0 'build=true'
run classify_step pull_request classifier pr-changed-classifier
expect "root_adr0681_a2_fallback: the PR's classifier is not used" 0 'build=true'
run classify_step pull_request before docs-only
expect "root_adr0681_a2_fallback: missing classifier on the base" 0 'build=true'
run classify_step push classifier classifier
expect "root_adr0681_a2_fallback: empty diff" 0 'build=true'
run classify_step push 0000000000000000000000000000000000000000 docs-only
expect "root_adr0681_a2_fallback: new branch" 0 'build=true'
run classify_step pull_request 1111111111111111111111111111111111111111 docs-only
expect "root_adr0681_a2_fallback: unavailable base commit" 0 'build=true'
run classify_step workflow_dispatch classifier docs-only
expect "root_adr0681_a2_fallback: release workflow event" 0 'build=true'

# the jobs of ci.yml, but ci itself, and caches and cache-dist, which ci
# does not need (docs/adr/0228, root ADR 0416), are the jobs that gate.sh
# knows
ci_jobs() { # ci_jobs WORKFLOW: the names of its jobs
  awk '/^jobs:/ { on = 1; next } on && /^[^ #]/ { on = 0 } on && /^  [a-z][a-z0-9-]*:$/ { sub(/^  /, ""); sub(/:$/, ""); print }' "$1"
}
# names_match GATE: the names of the gate.sh at GATE are the jobs of ci.yml
names_match() {
  : >"$WORK/in"
  run sh "$1" --names
  [ "$CODE" = 0 ] && [ "$(sort "$WORK/out")" = "$(ci_jobs "$HERE/../../.github/workflows/ci.yml" | grep -vx -e ci -e caches -e cache-dist | sort)" ]
}
if names_match "$HERE/gate.sh"; then ok; else ng "gate: the names are the jobs of ci.yml"; fi
# the same comparison finds a job missing from the names, in a copy of
# gate.sh without format (docs/adr/0077)
sed 's/^BUILD_JOBS="\(.*\) format\(.*\)"$/BUILD_JOBS="\1\2"/' "$HERE/gate.sh" >"$WORK/gate-fewer.sh"
if grep -q '^BUILD_JOBS=.*format' "$WORK/gate-fewer.sh" || cmp -s "$HERE/gate.sh" "$WORK/gate-fewer.sh"; then
  ng "gate: the copy of gate.sh has no format"
elif names_match "$WORK/gate-fewer.sh"; then
  ng "gate: a job missing from the names is found"
else
  ok
fi

# the report of a failure needs actions: read for the artifacts of other
# runs: visual has it, and the workflow keeps contents: read (docs/adr/0096)
if [ "$(awk '/^permissions:/ { on = 1; next } on && /^[^ ]/ { on = 0 } on && /^  [a-z]/' "$CI_YML")" = "  contents: read" ]; then ok; else ng "ci.yml: the permissions of the workflow are contents: read only"; fi
# the warnings of CI (docs/adr/0245 sections 2 and 6): werror.sh in the
# changes job, and the logs read in the ci job, apart from gate.sh
if job_of "$CI_YML" changes | grep -qxF '        run: sh scripts/ci/werror.sh'; then ok; else ng "ci.yml: the changes job runs werror.sh"; fi
if [ "$(perms_of "$CI_YML" ci | sort | tr '\n' ' ')" = "actions: read contents: read " ]; then ok; else ng "ci.yml: the ci job has contents: read and actions: read"; fi
if job_of "$CI_YML" ci | grep -qF 'sh scripts/ci/job-logs.sh scripts/ci/warnings-allowed.tsv' &&
  job_of "$CI_YML" ci | awk '/sh scripts\/ci\/job-logs/ { exit } /^      - name: No warning in the logs/ { s = 1 } s && /^        if: always\(\)$/ { f = 1 } END { exit !f }'; then ok; else ng "ci.yml: the ci job checks the logs in a step of its own, also when gate.sh failed"; fi
if [ "$(perms_of "$CI_YML" visual)" = "contents: read
actions: read" ]; then ok; else ng "ci.yml: visual has contents: read and actions: read"; fi
ACTIONS_READ_JOBS=$(ci_jobs "$CI_YML" | while IFS= read -r j; do if perms_of "$CI_YML" "$j" | grep -qx 'actions: read'; then printf '%s\n' "$j"; fi; done)
if [ "$(printf '%s\n' "$ACTIONS_READ_JOBS" | LC_ALL=C sort | tr '\n' ' ')" = "ci visual " ]; then ok; else ng "ci.yml: no job but visual and ci (docs/adr/0245) has actions: read (root ADR 0814)"; fi
# caches alone has a write permission, actions: write, to delete the stale
# dist- caches of main; it runs on pushes to main only, after the saves of
# build and wasm, and uses no action but checkout (docs/adr/0228)
WRITE_JOBS=$(ci_jobs "$CI_YML" | while IFS= read -r j; do if perms_of "$CI_YML" "$j" | grep -q ': *write'; then printf '%s\n' "$j"; fi; done)
if [ "$WRITE_JOBS" = caches ] && [ "$(perms_of "$CI_YML" caches)" = "contents: read
actions: write" ]; then ok; else ng "ci.yml: no job but caches has a write permission, and caches has contents: read and actions: write (docs/adr/0228)"; fi
if [ "$(grep -cE ': *write' "$CI_YML")" = 1 ]; then ok; else ng "ci.yml: one write permission, that of caches (docs/adr/0228)"; fi
CACHES_IF=$(job_lines caches | sed -n 's/^    if: //p')
case "$CACHES_IF" in
  *"github.event_name == 'push' && github.ref == 'refs/heads/main'"*) ok ;;
  *) ng "ci.yml: caches runs on pushes to main only (docs/adr/0228)" ;;
esac
if job_lines caches | grep -Eq '^    needs: \[(.*[ ,])?cache-dist([],].*)?$' &&
  job_lines caches | grep -Eq '^    needs: \[(.*[ ,])?wasm([],].*)?$'; then ok; else ng "ci.yml: caches needs cache-dist and wasm, which save the dist- caches (docs/adr/0228, root ADR 0416)"; fi
if job_lines ci | grep -Eq '^    needs: \[(.*[ ,])?caches([],].*)?$'; then ng "ci.yml: ci does not need caches (docs/adr/0228)"; else ok; fi
if [ "$(job_lines caches | grep -E '^ +(- )?uses: ' | grep -vE '^ +(- )?uses: actions/checkout@')" = "" ] &&
  job_lines caches | grep -qE '^ +(- )?uses: actions/checkout@'; then ok; else ng "ci.yml: caches uses no action but actions/checkout (docs/adr/0228)"; fi
if job_lines caches | grep -qF 'gh cache list --ref refs/heads/main --key dist- --limit 100 --json id,key,createdAt' &&
  job_lines caches | grep -qF 'sh scripts/ci/stale-dist-caches.sh' &&
  job_lines caches | grep -qF 'gh cache delete'; then ok; else ng "ci.yml: caches lists the dist- caches of main, and deletes those that stale-dist-caches.sh writes (docs/adr/0228)"; fi
if visual_step "uses: actions/checkout@" | grep -qxF '          fetch-depth: 0'; then ok; else ng "ci.yml: visual checks out the whole history"; fi
REPORT_IF="if: failure() && steps.check.outcome == 'failure'"
if visual_step "name: The pages match the references" | grep -qxF '      - id: check' || grep -B1 'name: The pages match the references' "$VJ" | grep -qxF '      - id: check'; then ok; else ng "ci.yml: the step of check.sh has the id check"; fi
if visual_step "name: Report of the changed pages" | grep -qxF "        $REPORT_IF" &&
  visual_step "name: Report of the changed pages" | grep -qF 'sh scripts/visual/report.sh "$RUNNER_TEMP/visual.txt" visual-pdfs "$RUNNER_TEMP/visual-diff"' &&
  visual_step "name: Report of the changed pages" | grep -qF 'GH_TOKEN: ${{ github.token }}'; then ok; else
  ng "ci.yml: report.sh runs only when the check failed, with the token of the run"
fi
if visual_step "name: Report of the changed pages" | grep -qF "github.event.pull_request.base.sha" &&
  visual_step "name: Report of the changed pages" | grep -qF "github.event.before"; then ok; else ng "ci.yml: the base of the report is the base of the pull request or the commit before the push"; fi
if visual_step "name: Upload the report of the changed pages" | grep -qxF "        $REPORT_IF" &&
  visual_step "name: Upload the report of the changed pages" | grep -qxF '          name: visual-diff'; then ok; else ng "ci.yml: visual-diff is uploaded only when the check failed"; fi

# ---------------------------------------------------------------- determinism.sh

# docs/adr/0071: the list has the SHA-256 of stdout and of stderr and the
# exit code of each build, and diagnostics is an input. The fake golem
# writes build/out; in the folder named diagnostics it writes $FAKE_STDERR
# to stderr and exits with 1. The manuals are empty projects under
# GOLEM_MANUAL_ROOT with a LICENSE each, built without their fonts. An
# input built with fonts/ja.otf and fonts/latin.otf gets build/fonts too.
DET=$WORK/determinism
mkdir -p "$DET/bin" "$DET/root/manual" "$DET/root/manual-dev"
: >"$DET/root/manual/manifest.toml"
: >"$DET/root/manual-dev/manifest.toml"
: >"$DET/root/manual/LICENSE"
: >"$DET/root/manual-dev/LICENSE"
cat >"$DET/bin/golem" <<'GOLEM'
#!/bin/sh
mkdir -p build
printf 'out\n' >build/out
if [ -f fonts/ja.otf ] && [ -f fonts/latin.otf ]; then printf 'fonts\n' >build/fonts; fi
if [ "$(basename "$(pwd)")" = diagnostics ]; then
  printf '%s\n' "$FAKE_STDERR" >&2
  exit 1
fi
GOLEM
chmod +x "$DET/bin/golem"
# determinism.sh builds in the fixtures of its repository and removes their
# build/: here it runs in a copy of what it reads, so that it never writes
# into the fixtures of this repository while scripts/release/test.sh copies
# them at the same time (scripts-macos runs the two at once, run
# 42492125517); the fonts are empty files, which the fake golem does not read
DR=$DET/repo
mkdir -p "$DR/scripts/env-determinism" "$DR/examples/driver" "$DR/samples/kanikosen/fonts" "$DR/samples/tempest/fonts" "$DR/modules/golem-font/test/fonts" "$DR/modules/golem-driver/test/fixtures"
cp "$HERE/../determinism.sh" "$DR/scripts/"
cp -R "$HERE/../determinism" "$HERE/../manual" "$DR/scripts/"
cp -R "$HERE/../env-determinism/diagnostics" "$DR/scripts/env-determinism/"
cp -R "$HERE/../../modules/golem-driver/test/fixtures/bundled-diagnostics" "$DR/modules/golem-driver/test/fixtures/"
for f in sample functions emet-samples bundled complex-vertical complex-horizontal complex-vertical-multicol complex-mixed-direction book-filters; do
  cp -R "$HERE/../../examples/driver/$f" "$DR/examples/driver/"
  rm -rf "${DR:?}/examples/driver/$f/build"
done
cp -R "$HERE/../../samples/resumes" "$DR/samples/"
rm -rf "${DR:?}/samples/resumes/build" "${DR:?}/samples/resumes/fonts"
: >"$DR/samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
: >"$DR/samples/kanikosen/fonts/LICENSE-NotoSerifJP.txt"
mkdir -p "$DR/samples/icc"
: >"$DR/samples/icc/JapanColor2011Coated.icc"
: >"$DR/samples/tempest/fonts/SourceSerifVariable-Roman.ttf"
: >"$DR/modules/golem-font/test/fonts/SourceSansPro-Regular.otf"
determinism() {
  GOLEM=$DET/bin/golem GOLEM_MANUAL_ROOT=$DET/root GOLEM_MANUAL_SKIP_FONTS=1 \
    GOLEM_MANUAL_COMMIT=0 GOLEM_MANUAL_TAG=v0 FAKE_STDERR=$1 \
    sh "$DR/scripts/determinism.sh"
}
: >"$WORK/in"
run determinism '{"diagnostics":[{"code":"G00000"}]}'
cp "$WORK/out" "$DET/first"
expect "determinism: a build that exits with 1" 0
if grep -qx 'exit 1  diagnostics' "$WORK/out"; then ok; else ng "determinism: the exit code of diagnostics"; fi
if grep -qx 'exit 0  sample' "$WORK/out"; then ok; else ng "determinism: the exit code of sample"; fi
if grep -qx 'exit 0  functions' "$WORK/out"; then ok; else ng "determinism: the fixture of the functions of .emet (docs/adr/0162)"; fi
if grep -qx 'exit 0  sample-markdown' "$WORK/out" && grep -qx 'exit 0  complex-horizontal-markdown' "$WORK/out"; then ok; else ng "determinism: the Markdown of sample and complex-horizontal in builds of their own (root ADR 0606)"; fi
for book in complex-vertical complex-horizontal complex-vertical-multicol complex-mixed-direction; do
  if grep -qx "exit 0  $book" "$WORK/out" && grep -qE "^[0-9a-f]{64}  $book/stdout\$" "$WORK/out" && grep -qE "^[0-9a-f]{64}  $book/stderr\$" "$WORK/out"; then ok; else ng "determinism: the book $book"; fi
  if grep -qE "^[0-9a-f]{64}  $book/build/fonts\$" "$WORK/out"; then ok; else ng "determinism: $book is built with the fonts copied in"; fi
done
if grep -qx 'exit 0  resumes' "$WORK/out" && grep -qE '^[0-9a-f]{64}  resumes/build/out$' "$WORK/out"; then ok; else ng "determinism: the résumés of samples/resumes (root ADR 0525 I1)"; fi
if [ -e "$DR/samples/resumes/fonts" ] || [ -e "$DR/samples/resumes/build" ]; then ng "determinism: the résumés are built in a copy"; else ok; fi
if grep -qE '^[0-9a-f]{64}  diagnostics/stderr$' "$WORK/out"; then ok; else ng "determinism: the stderr of diagnostics"; fi
if grep -qx 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  sample/stdout' "$WORK/out"; then ok; else ng "determinism: the empty stdout of sample"; fi
if grep -qE '^[0-9a-f]{64}  manual/build/out$' "$WORK/out"; then ok; else ng "determinism: the files of a manual"; fi
run determinism '{"diagnostics":[{"code":"G00001"}]}'
expect "determinism: another stderr" 0
if [ "$(grep '  diagnostics/stderr$' "$DET/first")" != "$(grep '  diagnostics/stderr$' "$WORK/out")" ]; then ok; else ng "determinism: a change of one character in stderr changes the list"; fi
if [ "$(grep -v '  diagnostics/stderr$' "$DET/first")" = "$(grep -v '  diagnostics/stderr$' "$WORK/out")" ]; then ok; else ng "determinism: the rest of the list stays"; fi

# --no-manuals leaves out the manuals, whose colophon has the commit; the
# rest of the list is the same (docs/adr/0173)
determinism_no_manuals() {
  GOLEM=$DET/bin/golem GOLEM_MANUAL_ROOT=$DET/root GOLEM_MANUAL_SKIP_FONTS=1 \
    GOLEM_MANUAL_COMMIT=0 GOLEM_MANUAL_TAG=v0 FAKE_STDERR=$1 \
    sh "$DR/scripts/determinism.sh" --no-manuals
}
run determinism_no_manuals '{"diagnostics":[{"code":"G00000"}]}'
expect "determinism: --no-manuals" 0
if grep -qE '  manual(-dev)?/' "$WORK/out"; then ng "determinism: --no-manuals lists no file of the manuals"; else ok; fi
if [ "$(grep -vE '  manual(-dev)?/' "$DET/first")" = "$(cat "$WORK/out")" ]; then ok; else ng "determinism: --no-manuals is the list without the manuals"; fi
determinism_unknown() {
  GOLEM=$DET/bin/golem GOLEM_MANUAL_ROOT=$DET/root sh "$DR/scripts/determinism.sh" --no-such-option
}
run determinism_unknown
expect "determinism: an unknown option" 2

# ---------------------------------------------------------------- timings.sh

timings() { sh "$HERE/timings.sh" "$@"; }

cp "$HERE/testdata/run.json" "$WORK/in"
run timings
expect "timings: run 38319536503" 0 "| ジョブ | ステップ | 秒 |
|---|---|---|
| \`build (ubuntu-24.04)\` | ジョブ全体 | 564 |
| \`build (ubuntu-24.04)\` | \`Set up job\` | 1 |
| \`build (ubuntu-24.04)\` | \`Run actions/checkout@v7\` | 1 |
| \`build (ubuntu-24.04)\` | \`Run haskell-actions/setup@v2\` | 143 |
| \`build (ubuntu-24.04)\` | \`Run cabal build all\` | 230 |
| \`adr\` | ジョブ全体 | 5 |
| \`adr\` | \`Set up job\` | 0 |
| \`adr\` | \`Run actions/checkout@v7\` | 2 |
| \`adr\` | \`Run tett23/adr-guard@v0.2.1\` | 0 |
| \`determinism\` | ジョブ全体 | 4 |
| \`determinism\` | \`Set up job\` | 1 |
| \`determinism\` | \`Run actions/download-artifact@v8\` | 1 |
| \`determinism\` | \`Outputs are byte-identical on x86-64 and aarch64\` | 0 |"

# run J S1 S2 DURATION...: one run with the job J; step i lasts the i-th
# duration in seconds, or is cancelled if the duration is "-"
mkrun() {
  job=$1
  shift
  printf '{"jobs":[{"name":"%s","startedAt":"2026-10-12T00:00:00Z","completedAt":"2026-10-12T00:01:00Z","steps":[' "$job"
  i=0
  for d in "$@"; do
    i=$((i + 1))
    [ "$i" -gt 1 ] && printf ','
    if [ "$d" = - ]; then
      end=0001-01-01T00:00:00Z
    else
      end=$(printf '2026-10-12T00:00:%02dZ' "$d")
    fi
    printf '{"name":"s%s","number":%s,"startedAt":"2026-10-12T00:00:00Z","completedAt":"%s"}' "$i" "$i" "$end"
  done
  printf ']}]}\n'
}

mkrun j 3 - >"$WORK/in"
run timings
expect "timings: a cancelled step" 0 "| ジョブ | ステップ | 秒 |
|---|---|---|
| \`j\` | ジョブ全体 | 60 |
| \`j\` | \`s1\` | 3 |
| \`j\` | \`s2\` | - |"

printf '%s\n' '{"jobs":[{"name":"d","startedAt":"2026-10-12T22:23:26Z","completedAt":"2026-10-12T22:23:25Z","conclusion":"skipped","steps":[]}]}' >"$WORK/in"
run timings
expect "timings: a skipped job" 0 "| ジョブ | ステップ | 秒 |
|---|---|---|
| \`d\` | ジョブ全体 | - |"

mkrun 'a | b' 1 >"$WORK/in"
run timings
expect "timings: a bar in a name" 0 "| ジョブ | ステップ | 秒 |
|---|---|---|
| \`a \\| b\` | ジョブ全体 | 60 |
| \`a \\| b\` | \`s1\` | 1 |"

{
  mkrun j 10 10 -
  mkrun j 30 20 -
  mkrun j 20 -
} >"$WORK/in"
run timings --median
expect "timings: --median" 0 "| ジョブ | ステップ | 最小 | 中央値 | 最大 |
|---|---|---|---|---|
| \`j\` | ジョブ全体 | 60 | 60 | 60 |
| \`j\` | \`s1\` | 10 | 20 | 30 |
| \`j\` | \`s2\` | 10 | 15 | 20 |
| \`j\` | \`s3\` | - | - | - |"

{
  cat "$HERE/testdata/run.json"
  cat "$HERE/testdata/run.json"
} >"$WORK/in"
run timings --median
if grep -qx '| `build (ubuntu-24.04)` | `Run haskell-actions/setup@v2` | 143 | 143 | 143 |' "$WORK/out"; then ok; else ng "timings: --median of run 38319536503 twice"; fi

: >"$WORK/in"
run timings --bogus
expect "timings: an unknown option" 2

# ---------------------------------------------------------------- release.yml calls ci.yml
# A called workflow gets at most the permissions of the job that calls it,
# and a job of ci.yml that asks for more makes every run of release.yml
# end in startup_failure, whether the job would run or not: the ci job of
# release.yml grants each permission that a job of ci.yml asks for, at the
# same level or write (run 42480681991, the caches job of docs/adr/0228).
# It grants actions: write, which caches alone receives, and caches does
# not run on the push of a tag (docs/adr ADR 0287)
# ci_perms CI RELEASE: the predicates P1 to P4 of docs/adr ADR 0287 that
# the two workflows break, one per line with what breaks it
ci_perms() {
  cp_ci=$1 cp_rel=$2
  cp_asked=$(ci_jobs "$cp_ci" | while IFS= read -r j; do perms_of "$cp_ci" "$j"; done | LC_ALL=C sort -u)
  cp_granted=$(perms_of "$cp_rel" ci | LC_ALL=C sort -u)
  # P1 no job but caches asks for actions: write
  ci_jobs "$cp_ci" | while IFS= read -r j; do
    if [ "$j" != caches ] && perms_of "$cp_ci" "$j" | grep -qx 'actions: write'; then printf 'P1 %s\n' "$j"; fi
  done
  # P2 caches runs on pushes to main only
  cp_if=$(job_of "$cp_ci" caches | sed -n 's/^    if: //p')
  case "$cp_if" in
    *"github.event_name == 'push'"*) ;;
    *) echo "P2 github.event_name == 'push'" ;;
  esac
  case "$cp_if" in
    *"github.ref == 'refs/heads/main'"*) ;;
    *) echo "P2 github.ref == 'refs/heads/main'" ;;
  esac
  # P3 nothing granted that no job asks for
  printf '%s\n' "$cp_granted" | while IFS= read -r p; do
    [ -n "$p" ] || continue
    printf '%s\n' "$cp_asked" | grep -qxF "$p" || printf 'P3 %s\n' "$p"
  done
  # P4 everything asked is granted, at the same level or write
  printf '%s\n' "$cp_asked" | while IFS= read -r p; do
    [ -n "$p" ] || continue
    printf '%s\n' "$cp_granted" | grep -qxF -e "$p" -e "${p%%:*}: write" || printf 'P4 %s\n' "$p"
  done
}
CP=$HERE/testdata/ci-permissions
broken=$(ci_perms "$CI_YML" "$RELEASE_YML")
if [ -z "$broken" ]; then ok; else ng "ci.yml and release.yml: P1 to P4 hold (docs/adr ADR 0287): $broken"; fi
# p4 grants no actions: write, which visual asks for as read and caches as write
for cp_case in "now:" "none:" "p1:P1 visual" "p2:P2 github.ref == 'refs/heads/main'" "p3:P3 contents: write" "p4:P4 actions: read|P4 actions: write"; do
  cp_dir=${cp_case%%:*}
  cp_want=$(printf '%s\n' "${cp_case#*:}" | tr '|' '\n')
  cp_got=$(ci_perms "$CP/$cp_dir/ci.yml" "$CP/$cp_dir/release.yml")
  case "$cp_dir" in
    now) cp_name="P1 to P4 hold for the two workflows of testdata" ;;
    none) cp_name="P1 to P4: a job without permissions asks for nothing" ;;
    *) cp_name="$(printf '%s' "$cp_want" | cut -c1-2) breaks for $cp_dir ($cp_want)" ;;
  esac
  if [ "$cp_got" = "$cp_want" ]; then ok; else ng "ci-permissions: $cp_name, got: $cp_got"; fi
done

# ---------------------------------------------------------------- race-needed.sh
# (docs/adr/0075-race-search-repetitions.md)

# The fake gh writes its arguments to $WORK/gh.args and prints
# $FAKE_HEAD, the head of the last successful run of race.yml.
RN=$WORK/race-needed
mkdir -p "$RN"
cat >"$RN/gh" <<GH
#!/bin/sh
printf '%s\n' "\$*" >"$WORK/gh.args"
[ -z "\${FAKE_GH_FAIL-}" ] || exit 1
printf '%s\n' "\$FAKE_HEAD"
GH
chmod +x "$RN/gh"
A=0123456789abcdef0123456789abcdef01234567
B=89abcdef0123456789abcdef0123456789abcdef
race_needed() { GH=$RN/gh FAKE_HEAD=$1 sh "$HERE/race-needed.sh" "$2"; }
: >"$WORK/in"
run race_needed "$A" "$A"
expect "race-needed: main has not changed" 0 false
if [ "$(cat "$WORK/gh.args" 2>/dev/null)" = "run list --workflow race.yml --branch main --status success --limit 1 --json headSha --jq .[0].headSha" ]; then ok; else ng "race-needed: the last successful run of race.yml on main"; fi
run race_needed "$B" "$A"
expect "race-needed: main has changed" 0 true
run race_needed "" "$A"
expect "race-needed: no successful run yet" 0 true
run race_needed null "$A"
expect "race-needed: no successful run yet (null)" 0 true
run race_needed "not a commit" "$A"
expect "race-needed: gh answers with what is not a commit" 1
run race_needed "$A" "${A%?}"
expect "race-needed: a SHA that is not a commit" 2
FAKE_GH_FAIL=1 run race_needed "$A" "$A"
expect "race-needed: gh fails" 1
# another workflow (docs/adr/0204); the assignment before the function
# call above stays set in some shells (bash in POSIX mode)
unset FAKE_GH_FAIL
race_needed_in() { GH=$RN/gh FAKE_HEAD=$1 sh "$HERE/race-needed.sh" "$2" "$3"; }
run race_needed_in "$A" "$A" enum.yml
expect "race-needed: enum.yml has not changed" 0 false
if [ "$(cat "$WORK/gh.args" 2>/dev/null)" = "run list --workflow enum.yml --branch main --status success --limit 1 --json headSha --jq .[0].headSha" ]; then ok; else ng "race-needed: the last successful run of enum.yml on main"; fi
run race_needed_in "$A" "$A" enum
expect "race-needed: a workflow that is not a file" 2

# ---------------------------------------------------------------- github-anchors.sh
# (docs/adr/0235)

# docs/diagnostics/ of the rules without a code, 01.md of three codes and
# headings that are not of a code (another level, more than the code), and
# e01.md of one E code; the fake gh prints $FAKE_HTML/<file>, a small HTML
# of GitHub, and adds its arguments to $WORK/gh.args.
GA=$WORK/github-anchors
mkdir -p "$GA/root/docs/diagnostics" "$GA/html"
printf '# diagnostic のコード\n\n## 節の形\n' >"$GA/root/docs/diagnostics/diagnostics.md"
cat >"$GA/root/docs/diagnostics/01.md" <<'MD'
# G01

## G01001

a

### G01004

## G01002

b

## G01005（説明）

## G01003
MD
printf '# E01\n\n## E01100\n\nc\n' >"$GA/root/docs/diagnostics/e01.md"
cat >"$GA/gh" <<GH
#!/bin/sh
printf '%s\n' "\$*" >>"$WORK/gh.args"
[ -z "\${FAKE_GH_FAIL-}" ] || exit 1
file=\${2#*/docs/diagnostics/}
cat "\$FAKE_HTML/\${file%%\\?*}"
GH
chmod +x "$GA/gh"
ga_html() { # ga_html FILE CODE...: the HTML of FILE with the ids of the codes
  f=$1
  shift
  for c in "$@"; do
    l=$(printf '%s' "$c" | tr GE ge)
    printf '<div class="markdown-heading"><h2 class="heading-element">%s</h2><a id="user-content-%s" class="anchor" href="#%s"></a></div>\n' "$c" "$l" "$l"
  done >"$GA/html/$f"
}
github_anchors() { GH=$GA/gh FAKE_HTML=$GA/html GOLEM_ROOT=$GA/root GITHUB_REPOSITORY=tett23/golem sh "$HERE/github-anchors.sh" "$@"; }
SHA_GA=0123456789abcdef0123456789abcdef01234567
: >"$WORK/in"
ga_html 01.md G01001 G01002 G01003
ga_html e01.md E01100
rm -f "$WORK/gh.args"
run github_anchors "$SHA_GA"
expect "github-anchors: I2 every code of every file has its id" 0
printf 'api repos/tett23/golem/contents/docs/diagnostics/%s.md?ref=%s -H Accept: application/vnd.github.html\n' 01 "$SHA_GA" e01 "$SHA_GA" >"$GA/args"
if cmp -s "$GA/args" "$WORK/gh.args"; then ok; else ng "github-anchors: the HTML of each file with a code of the commit, rendered by GitHub, and not of the rules"; fi
if grep -q '4 codes' "$WORK/out"; then ok; else ng "github-anchors: counts the codes of every file"; fi
ga_html 01.md G01001 G01003
run github_anchors "$SHA_GA"
expect "github-anchors: I2 a code without its id" 1
if grep -q 'G01002' "$WORK/err" && ! grep -q 'G01001\|G01003\|E01100' "$WORK/err"; then ok; else ng "github-anchors: names the code without its id, and only it"; fi
# ### G01004 and ## G01005（説明） are not headings of a code: their ids
# are not asked for above
if ! grep -q 'G01004\|G01005' "$WORK/err"; then ok; else ng "github-anchors: ### G01004 and ## G01005（説明） are not codes"; fi
ga_html 01.md G01001 G01002 G01003
: >"$GA/html/e01.md"
run github_anchors "$SHA_GA"
expect "github-anchors: an HTML without any id (a file over the size GitHub renders)" 1
if grep -q 'E01100' "$WORK/err" && grep -q 'docs/diagnostics/e01.md' "$WORK/err"; then ok; else ng "github-anchors: names the E code and its file"; fi
ga_html e01.md E01100
FAKE_GH_FAIL=1 run github_anchors "$SHA_GA"
expect "github-anchors: a commit the API does not give" 1
FAKE_GH_FAIL=1 GITHUB_ANCHORS_SKIP_UNREACHABLE=1 run github_anchors "$SHA_GA"
expect "github-anchors: a commit the API does not give, of a fork" 0
if grep -q 'skipped' "$WORK/out"; then ok; else ng "github-anchors: says that it skipped"; fi
unset FAKE_GH_FAIL GITHUB_ANCHORS_SKIP_UNREACHABLE
run github_anchors
expect "github-anchors: no commit" 2
run github_anchors main
expect "github-anchors: a commit that is not a SHA" 2

# ---------------------------------------------------------------- scripts/models/check.sh
# (docs/adr/0235)

# The fake java writes ---Trace--- for the commands of $FAKE_FOUND and
# nothing for the others, as Alloy does; FAKE_JAVA_FAIL makes it fail,
# FAKE_SLOW sleeps for its commands until it is stopped, FAKE_CALLS counts
# the calls, and FAKE_MODELS writes the scopes of the model it was given. A
# model of three commands and its expected.txt.
MC=$WORK/models
mkdir -p "$MC/root/docs/m/models" "$MC/bin"
: >"$MC/alloy.jar"
cat >"$MC/root/docs/m/models/a.als" <<'ALS'
sig A {}
run one { some A } for 3 but 2 Int
run two { no A } for 3 but 2 Int
check three { some A } for 3 but 2 Int
ALS
cat >"$MC/bin/java" <<'JAVA'
#!/bin/sh
[ -z "${FAKE_JAVA_FAIL-}" ] || { echo "java: failed" >&2; exit 1; }
[ -z "${FAKE_CALLS-}" ] || echo call >>"$FAKE_CALLS"
while [ $# -gt 0 ]; do
  case $1 in -c) cmd=$2; shift 2 ;; *) model=$1; shift ;; esac
done
[ -z "${FAKE_MODELS-}" ] || echo "$cmd $(grep -o ' for [0-9]* but ' "$model" | sort -u | tr -d '\n')" >>"$FAKE_MODELS"
case " ${FAKE_SLOW-} " in *" $cmd "*) exec sleep 30 ;; esac
case " $FAKE_FOUND " in *" $cmd "*) printf '%s\n' '---Trace---' 'univ={A$0}' ;; esac
exit 0
JAVA
chmod +x "$MC/bin/java"
models_check() { GOLEM_ROOT=$MC/root ALLOY_JAR=$MC/alloy.jar JAVA=$MC/bin/java JOBS=2 FAKE_FOUND="one three" sh "$HERE/../models/check.sh" "$@"; }
printf 'one found\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: I3 every command as expected.txt says" 0 "docs/m/models/a.als one found
docs/m/models/a.als two none
docs/m/models/a.als three found"
printf 'one none\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: I3 a command with a solution that expected.txt says none" 1
if grep -q 'a.als one: found, but expected.txt says none' "$WORK/err"; then ok; else ng "models: names the command"; fi
printf 'one found\ntwo found\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: I3 a command without a solution that expected.txt says found" 1
if grep -q 'a.als two: none, but expected.txt says found' "$WORK/err"; then ok; else ng "models: names the command without a solution"; fi
printf '# the results\none found\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: a command not in expected.txt is not run" 0 "check: not in expected.txt, not run: docs/m/models/a.als two
docs/m/models/a.als one found
docs/m/models/a.als three found"
printf 'one found\nfour none\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: a command of expected.txt that the model does not have" 1
if grep -q 'no command four' "$WORK/err"; then ok; else ng "models: names the command the model does not have"; fi
printf 'one maybe\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: a result that is not found nor none" 1
printf 'one found\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
FAKE_JAVA_FAIL=1 run models_check
expect "models: a run of Alloy that fails is not none" 1
unset FAKE_JAVA_FAIL
rm "$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: a model without expected.txt" 1
run models_check x
expect "models: an argument" 2
# the lists and the commands (docs/adr/0242): -f LIST reads another list,
# COMMANDs run only those, TIMEOUT stops a command and is exit code 3
printf 'one found\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
printf 'two none\n' >"$MC/root/docs/m/models/other.txt"
run models_check -f other.txt
expect "models: -f reads the list of that name" 0 "check: not in other.txt, not run: docs/m/models/a.als one
check: not in other.txt, not run: docs/m/models/a.als three
docs/m/models/a.als two none"
run models_check -f missing.txt
expect "models: a model without the list of -f" 1
if grep -q 'a.als has no missing.txt' "$WORK/err"; then ok; else ng "models: names the list the model does not have"; fi
run models_check -f
expect "models: -f without a list" 2
run models_check three
expect "models: I5 one COMMAND runs that command only" 0 "docs/m/models/a.als three found"
run models_check three one
expect "models: I5 two COMMANDs run those two only" 0 "docs/m/models/a.als one found
docs/m/models/a.als three found"
: >"$MC/calls"
FAKE_CALLS=$MC/calls run models_check one four
expect "models: I5 a COMMAND in no list is an error of the usage" 2
if [ ! -s "$MC/calls" ]; then ok; else ng "models: I5 nothing runs when a COMMAND is in no list"; fi
FAKE_CALLS=$MC/calls run models_check one
unset FAKE_CALLS
if [ "$(wc -l <"$MC/calls" | tr -d ' ')" = 1 ]; then ok; else ng "models: the fake java counts its calls"; fi
FAKE_SLOW=two TIMEOUT=1 run models_check
unset FAKE_SLOW TIMEOUT
expect "models: I3 I4 a time-out alone is exit code 3" 3 "docs/m/models/a.als one found
check: time-out after 1 s, not decided: docs/m/models/a.als two
docs/m/models/a.als three found"
if grep -qE 'a\.als two (found|none)' "$WORK/out" "$WORK/err"; then ng "models: I3 a time-out is neither found nor none"; else ok; fi
printf 'one none\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
FAKE_SLOW=two TIMEOUT=1 run models_check
unset FAKE_SLOW TIMEOUT
expect "models: I4 a time-out does not hide a wrong result" 1
if grep -q 'a.als one: found, but expected.txt says none' "$WORK/err" && grep -q 'time-out after 1 s, not decided: docs/m/models/a.als two' "$WORK/out"; then ok; else ng "models: I4 the wrong result and the time-out are both written"; fi
printf 'one found\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
TIMEOUT=0 run models_check
unset TIMEOUT
expect "models: TIMEOUT=0 is no limit" 0 "docs/m/models/a.als one found
docs/m/models/a.als two none
docs/m/models/a.als three found"
TIMEOUT= run models_check
unset TIMEOUT
expect "models: an empty TIMEOUT is no limit" 0 "docs/m/models/a.als one found
docs/m/models/a.als two none
docs/m/models/a.als three found"
TIMEOUT=x run models_check
unset TIMEOUT
expect "models: a TIMEOUT that is not a number" 2
rm "$MC/root/docs/m/models/other.txt"
# a scope in the list runs a copy of the model at that scope
: >"$MC/models"
printf 'one found 2\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"
FAKE_MODELS=$MC/models run models_check
unset FAKE_MODELS
expect "models: a command with a scope in the list" 0 "docs/m/models/a.als one found
docs/m/models/a.als two none
docs/m/models/a.als three found"
if grep -qx 'one  for 2 but ' "$MC/models" && grep -qx 'two  for 3 but ' "$MC/models"; then ok; else ng "models: the scope of the list replaces that of the model for its command only"; fi
# every "for <n> but" of a line is replaced, not the first alone (docs/adr/0242)
mkdir -p "$MC/root/docs/m2/models"
printf 'sig B {}\nrun four { some B } for 3 but 2 Int -- was for 2 but 2 Int\n' >"$MC/root/docs/m2/models/b.als"
printf 'four none 4\n' >"$MC/root/docs/m2/models/expected.txt"
: >"$MC/models"
FAKE_MODELS=$MC/models run models_check
unset FAKE_MODELS
expect "models: a model of two \"for <n> but\" on a line" 0 "docs/m/models/a.als one found
docs/m/models/a.als two none
docs/m/models/a.als three found
docs/m2/models/b.als four none"
if grep -qx 'four  for 4 but ' "$MC/models"; then ok; else ng "models: every \"for <n> but\" of a line gets the scope of the list (docs/adr/0242)"; fi
rm -r "$MC/root/docs/m2"
printf 'one found x\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: a scope that is not a number" 1
if grep -q 'one: not a scope: x' "$WORK/err"; then ok; else ng "models: names the scope that is not a number"; fi
printf 'one found 2 more\n' >"$MC/root/docs/m/models/expected.txt"
run models_check
expect "models: more than a command, its result and its scope" 1
printf 'one found\ntwo none\nthree found\n' >"$MC/root/docs/m/models/expected.txt"

# the models of the repository (docs/adr/0242): I2 each command of a model
# is in exactly one of expected.txt and nightly.txt
for model in "$HERE"/../../docs/*/models/*.als; do
  [ -f "$model" ] || continue
  dir=$(dirname "$model")
  name=${model#"$HERE"/../../}
  sed -n 's/^run[[:space:]][[:space:]]*\([A-Za-z_][A-Za-z0-9_]*\).*/\1/p; s/^check[[:space:]][[:space:]]*\([A-Za-z_][A-Za-z0-9_]*\).*/\1/p' "$model" | sort -u >"$WORK/model-commands"
  cat "$dir/expected.txt" "$dir/nightly.txt" 2>/dev/null | awk '$1 !~ /^#/ && NF { print $1 }' | sort >"$WORK/listed-commands"
  if [ -s "$WORK/model-commands" ] && [ "$(sort -u "$WORK/listed-commands")" = "$(cat "$WORK/model-commands")" ] &&
    [ -z "$(uniq -d "$WORK/listed-commands")" ]; then ok; else ng "models: I2 each command of $name is in exactly one of expected.txt and nightly.txt"; fi
done
# the jar: fetched by scripts/ci/fetch-url.sh into GOLEM_DOWNLOADS, by its
# name of the release, and one there of the SHA-256 is used without curl
# (docs/adr/0243). A copy of check.sh pins the SHA-256 of a fake jar
mkdir -p "$MC/fr/scripts/models" "$MC/fr/scripts/ci"
cp "$HERE/fetch-url.sh" "$MC/fr/scripts/ci/"
printf 'a jar\n' >"$MC/fake.jar"
sed "s/^ALLOY_SHA256=.*/ALLOY_SHA256=$(fu_sha "$MC/fake.jar")/" "$HERE/../models/check.sh" >"$MC/fr/scripts/models/check.sh"
cat >"$MC/bin/curl" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$MC_CURL_LOG"
while [ $# -gt 0 ]; do
  case "$1" in -o) cp "$MC_JAR" "$2" || exit 22; shift ;; esac
  shift
done
FAKE
chmod +x "$MC/bin/curl"
mc_fetch() { env PATH="$MC/bin:$PATH" MC_CURL_LOG="$MC/curl.log" GOLEM_ROOT="$MC/root" JAVA="$MC/bin/java" JOBS=2 FAKE_FOUND="one three" "$@" sh "$MC/fr/scripts/models/check.sh"; }
MC_DL=$MC/fr/third_party/downloads/org.alloytools.alloy.dist.jar
: >"$MC/curl.log"
run mc_fetch MC_JAR="$MC/fake.jar"
if [ "$CODE" = 0 ] && cmp -s "$MC/fake.jar" "$MC_DL" && grep -qF "https://github.com/AlloyTools/org.alloytools.alloy/releases/download/v6.2.0/org.alloytools.alloy.dist.jar" "$MC/curl.log"; then ok; else ng "models: the jar is fetched into third_party/downloads (docs/adr/0243)"; fi
: >"$MC/curl.log"
run mc_fetch MC_JAR="$MC/fake.jar"
if [ "$CODE" = 0 ] && [ ! -s "$MC/curl.log" ]; then ok; else ng "models: a jar of the SHA-256 in third_party/downloads is not fetched again (docs/adr/0243)"; fi
printf 'other\n' >"$MC_DL"
run mc_fetch MC_JAR="$MC/fake.jar"
if [ "$CODE" = 0 ] && [ -s "$MC/curl.log" ] && cmp -s "$MC/fake.jar" "$MC_DL"; then ok; else ng "models: a jar of another SHA-256 in third_party/downloads is fetched again (docs/adr/0243)"; fi
rm -rf "$MC/elsewhere"
run mc_fetch MC_JAR="$MC/fake.jar" GOLEM_DOWNLOADS="$MC/elsewhere"
if [ "$CODE" = 0 ] && cmp -s "$MC/fake.jar" "$MC/elsewhere/org.alloytools.alloy.dist.jar"; then ok; else ng "models: GOLEM_DOWNLOADS is where the jar is kept (docs/adr/0243)"; fi
printf 'replaced\n' >"$MC/replaced.jar"
rm -rf "$MC/fr/third_party"
run mc_fetch MC_JAR="$MC/replaced.jar" FETCH_ATTEMPTS=1
if [ "$CODE" = 1 ] && [ ! -e "$MC_DL" ] && grep -qF 'SHA-256 mismatch' "$WORK/err"; then ok; else ng "models: a jar of another SHA-256 fails, and is not kept"; fi
# I6 models.yml runs expected.txt, models-nightly.yml runs nightly.txt, only
# on a schedule and by hand, reading the repository and the runs
MODELS_YML=$HERE/../../.github/workflows/models.yml
NIGHTLY_YML=$HERE/../../.github/workflows/models-nightly.yml
if grep -q 'sh scripts/models/check.sh$' "$MODELS_YML" && ! grep -q 'check.sh -f' "$MODELS_YML"; then ok; else ng "models.yml: I6 check.sh reads expected.txt"; fi
if grep -qF 'sh scripts/models/check.sh -f nightly.txt "$COMMAND"' "$NIGHTLY_YML"; then ok; else ng "models-nightly.yml: I6 check.sh reads nightly.txt, one command a job"; fi
if [ "$(awk '/^on:/ { on = 1; next } on && /^[^ ]/ { on = 0 } on && /^  [a-z_]/' "$NIGHTLY_YML")" = "  schedule:
  workflow_dispatch:" ]; then ok; else ng "models-nightly.yml: I6 only schedule and workflow_dispatch"; fi
if [ "$(awk '/^permissions:/ { on = 1; next } on && /^[^ ]/ { on = 0 } on && /^  [a-z]/' "$NIGHTLY_YML")" = "  contents: read
  actions: read" ]; then ok; else ng "models-nightly.yml: the permissions are contents: read and actions: read"; fi
if grep -qF 'sh scripts/ci/race-needed.sh "$GITHUB_SHA" models-nightly.yml' "$NIGHTLY_YML"; then ok; else ng "models-nightly.yml: race-needed.sh decides whether it runs"; fi

# ---------------------------------------------------------------- race.yml
# (docs/adr/0075-race-search-repetitions.md)

RACE_YML=$HERE/../../.github/workflows/race.yml
if [ -f "$RACE_YML" ]; then ok; else ng "race.yml: exists"; fi
# once a day, and by hand
if grep -qE '^    - cron: "[0-9]+ [0-9]+ \* \* \*"$' "$RACE_YML" && grep -qx '  workflow_dispatch:' "$RACE_YML"; then ok; else ng "race.yml: a schedule of once a day and workflow_dispatch"; fi
# it reads the repository and the runs, and writes nothing
if [ "$(awk '/^permissions:/ { on = 1; next } on && /^[^ ]/ { on = 0 } on && /^  [a-z]/' "$RACE_YML")" = "  contents: read
  actions: read" ]; then ok; else ng "race.yml: the permissions are contents: read and actions: read"; fi
if grep -qE ': *write' "$RACE_YML" || grep -q 'actions/cache@' "$RACE_YML"; then ng "race.yml: nothing is written, the caches are only restored"; else ok; fi
if grep -qF 'GH_TOKEN: ${{ github.token }}' "$RACE_YML" && grep -qF 'sh scripts/ci/race-needed.sh "$GITHUB_SHA"' "$RACE_YML"; then ok; else ng "race.yml: race-needed.sh decides with the token of the run"; fi
# the tests run with GOLEM_RACE_TESTS, and only the three race tests
RT=$WORK/race-tests
awk '/name: The race tests/ { on = 1; next } on && /^      - / { on = 0 } on' "$RACE_YML" >"$RT"
if grep -qx '          GOLEM_RACE_TESTS: "40"' "$RT"; then ok; else ng "race.yml: the race tests have GOLEM_RACE_TESTS=40"; fi
if [ "$(grep -c 'cabal test' "$RACE_YML")" = 2 ] &&
  grep -qx '          cabal test golem-driver-parallel-test golem-font-race-test' "$RT" &&
  grep -qx "          cabal test golem-font-test --test-option=-p --test-option='/one font from many threads/'" "$RT"; then ok; else
  ng "race.yml: only golem-driver-parallel-test, golem-font-race-test and the concurrency tests of golem-font-test run"
fi
if grep -qF 'one font from many threads' "$HERE/../../modules/golem-font/test/ConcurrencySpec.hs"; then ok; else ng "race.yml: the pattern names the group of ConcurrencySpec"; fi
if awk -v c="if: steps.needed.outputs.run == 'true'" 'index($0, "name: The race tests") { getline; if (index($0, c)) f = 1 } END { exit !f }' "$RACE_YML"; then ok; else ng "race.yml: the tests run only when race-needed.sh says so"; fi
# after the race tests, the golem of the commit against rc4 and in a
# terminal (root ADR 0415, items 4 and 5): the archive of rc4 is checked
# against SHA256SUMS and against a SHA-256 pinned in race.yml before it is
# unpacked, every experiments/syntax/*-release.mjs runs, and no ruby fails
RC=$WORK/race-rc4
awk '/name: "root ADRs 0341 to 0344 I3, I4: / { on = 1; print; next } on && /^      - / { on = 0 } on' "$RACE_YML" >"$RC"
sums_at=$(grep -n 'sha256sum -c SHA256SUMS.archive' "$RC" | cut -d: -f1)
pin_at=$(grep -n 'echo "$RC4_SHA256  $D/$RC4_ARCHIVE" | sha256sum -c -' "$RC" | cut -d: -f1)
tar_at=$(grep -n 'tar -xzf' "$RC" | cut -d: -f1)
if grep -qxE '          RC4_SHA256: [0-9a-f]{64}' "$RC" && grep -qx '          RC4_ARCHIVE: golem-v0.1.0-rc4-x86_64-linux.tar.gz' "$RC" &&
  [ -n "$sums_at" ] && [ -n "$pin_at" ] && [ -n "$tar_at" ] && [ "$sums_at" -lt "$tar_at" ] && [ "$pin_at" -lt "$tar_at" ]; then ok; else
  ng "race.yml: the archive of rc4 is checked against SHA256SUMS and a pinned SHA-256 before it is unpacked (root ADR 0415)"
fi
rel=$(cd "$HERE/../../experiments/syntax" && for f in *-release.mjs; do printf '%s ' "${f%-release.mjs}"; done)
if grep -qxF "          for t in ${rel% }; do" "$RC" && grep -qF 'node experiments/syntax/$t-release.mjs "$D/golem-v0.1.0-rc4-x86_64-linux/golem" "$GOLEM"' "$RC"; then ok; else
  ng "race.yml: every experiments/syntax/*-release.mjs compares rc4 with the golem of the commit (root ADR 0415)"
fi
if grep -qF -e '- name: "root ADR 0348 I4, I7: ' "$RACE_YML" &&
  grep -qF 'command -v ruby > /dev/null || { echo "root ADR 0348 I4, I7: no ruby on the runner" >&2; exit 1; }' "$RACE_YML" &&
  grep -qF 'ruby modules/golem-cli/test/repl/terminal.rb "$GOLEM"' "$RACE_YML"; then ok; else
  ng "race.yml: terminal.rb runs, and no ruby fails the step (root ADR 0415)"
fi

# ---------------------------------------------------------------- enum.yml
# (docs/adr/0281-budgets-of-the-exhaustive-tests-and-what-moves-to-the-nightly-job.md)

ENUM_YML=$HERE/../../.github/workflows/enum.yml
enum_timings() { sh "$HERE/enum-timings.sh" "$@"; }
: >"$WORK/in"
run enum_timings --list "$ENUM_YML"
EA=$WORK/enum-areas
cp "$WORK/out" "$EA"
: >"$WORK/out"
# every step with the depth of an area is an area
if [ "$CODE" = 0 ] && [ "$(wc -l <"$EA" | tr -d ' ')" = "$(grep -c '^          GOLEM_ENUM_[A-Z0-9_]*DEPTH:' "$ENUM_YML")" ] && [ -s "$EA" ]; then ok; else ng "enum.yml: every step with GOLEM_ENUM_*DEPTH is an area"; fi
# N4 the step of every area runs whatever the steps before it gave, unless the job is cancelled
if [ -s "$EA" ] && ! awk -F '\t' 'index($3, "!cancelled()") == 0 { bad = 1 } END { exit bad }' "$EA"; then
  ng "enum.yml: N4 the step of every area has !cancelled()"
  awk -F '\t' 'index($3, "!cancelled()") == 0 { print "  " $1 ": " $3 }' "$EA"
else ok; fi
# N5 exactly one step times the areas, before the step of the first area, into the summary of the job
first_area=$(grep -n '^          GOLEM_ENUM_[A-Z0-9_]*DEPTH:' "$ENUM_YML" | head -n 1 | cut -d: -f1)
timing_lines=$(grep -n 'sh scripts/ci/enum-timings.sh' "$ENUM_YML" | grep -v -- '--median' | cut -d: -f1)
if [ "$(printf '%s\n' "$timing_lines" | grep -c .)" = 1 ] && [ -n "$first_area" ] && [ "$timing_lines" -lt "$first_area" ] &&
  grep -qF 'sh scripts/ci/enum-timings.sh > "$RUNNER_TEMP/enum-timings.md"' "$ENUM_YML" &&
  grep -qF 'cat "$RUNNER_TEMP/enum-timings.md" >> "$GITHUB_STEP_SUMMARY"' "$ENUM_YML"; then ok; else
  ng "enum.yml: N5 one step runs enum-timings.sh into \$GITHUB_STEP_SUMMARY, before the first area"
fi

# the keep options are an area of their own, KEEP (docs/adr ADR 0304)
# KS1 exactly one area runs the test of the keep options, with the depth
# GOLEM_ENUM_KEEP_DEPTH, and the pattern of the pagination leaves it out
if [ "$(awk -F '\t' 'index($2, "/keep options/") && index($2, "!/keep options/") == 0' "$EA" | grep -c .)" = 1 ] &&
  [ "$(awk -F '\t' 'index($2, "/keep options/") && index($2, "!/keep options/") == 0 { print $1 }' "$EA")" = GOLEM_ENUM_KEEP_DEPTH ] &&
  [ "$(awk -F '\t' '$1 == "GOLEM_ENUM_DEPTH" { print $2 }' "$EA")" = '/pagination invariants/&&/every input/&&!/keep options/' ] &&
  [ "$(awk -F '\t' '$1 == "GOLEM_ENUM_KEEP_DEPTH" { print $2 }' "$EA")" = '/pagination invariants/&&/keep options/&&/every input/' ]; then ok; else
  ng "enum.yml: KS1 one area runs the keep options with GOLEM_ENUM_KEEP_DEPTH, and the pagination leaves them out"
  sed 's/^/  /' "$EA"
fi
# KS2 every night the keep options check every input up to a depth of
# pull requests or more, and draw inputs one element past it
keep_env() {
  # the value of $1 in the steps with GOLEM_ENUM_KEEP_DEPTH, if one step gives one
  awk -v v="$1" '
    function flush() { if (keep && val != "") vals[n++] = val; keep = 0; val = "" }
    /^      - |^  [a-z]/ { flush() }
    /^          GOLEM_ENUM_KEEP_DEPTH:/ { keep = 1 }
    { line = $0; sub(/^ */, "", line) }
    index(line, v ": ") == 1 { val = substr(line, length(v) + 3); gsub(/"/, "", val) }
    END { flush(); if (n == 1) print vals[0] }
  ' "$ENUM_YML"
}
keep_pr=$(sed -n 's/^prDepth = \([0-9][0-9]*\)$/\1/p' "$HERE/../../modules/golem-layout/test/PaginateInvariantsSpec.hs")
keep_depth=$(keep_env GOLEM_ENUM_KEEP_DEPTH)
keep_samples=$(keep_env GOLEM_ENUM_KEEP_SAMPLES)
case "$keep_pr$keep_depth$keep_samples" in
  '' | *[!0-9]*) keep_ok=false ;;
  *) if [ -n "$keep_pr" ] && [ -n "$keep_depth" ] && [ -n "$keep_samples" ] && [ "$keep_depth" -ge "$keep_pr" ] && [ "$keep_samples" -gt 0 ]; then keep_ok=true; else keep_ok=false; fi ;;
esac
if [ "$keep_ok" = true ]; then ok; else
  ng "enum.yml: KS2 GOLEM_ENUM_KEEP_DEPTH ($keep_depth) is prDepth ($keep_pr) or more, and GOLEM_ENUM_KEEP_SAMPLES ($keep_samples) is more than 0"
fi

# started by hand with timings, four jobs time the areas alone, and a job
# after them writes the medians of their tables into the summary
# (docs/adr ADR 0286)
if awk '/^  workflow_dispatch:/ { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$ENUM_YML" | grep -qx '        type: boolean' &&
  grep -qxF "        job: \${{ fromJSON(inputs.timings && '[1, 2, 3, 4]' || '[1]') }}" "$ENUM_YML"; then ok; else
  ng "enum.yml: the input timings runs four jobs, and one without it"
fi
if [ -s "$EA" ] && ! awk -F '\t' 'index($3, "!inputs.timings") == 0 { bad = 1 } END { exit bad }' "$EA"; then
  ng "enum.yml: the step of every area is left out when timing"
else ok; fi
if grep -qF '          name: enum-timings-${{ matrix.job }}' "$ENUM_YML" &&
  awk '/^  medians:/ { on = 1 } on' "$ENUM_YML" | grep -qF '    needs: enum' &&
  awk '/^  medians:/ { on = 1 } on' "$ENUM_YML" | grep -qF "    if: \${{ !cancelled() && inputs.timings }}" &&
  awk '/^  medians:/ { on = 1 } on' "$ENUM_YML" | grep -qF 'sh scripts/ci/enum-timings.sh --median "$RUNNER_TEMP"/tables/enum-timings-*/enum-timings.md > "$RUNNER_TEMP/medians.md"' &&
  awk '/^  medians:/ { on = 1 } on' "$ENUM_YML" | grep -qF 'cat "$RUNNER_TEMP/medians.md" >> "$GITHUB_STEP_SUMMARY"'; then ok; else
  ng "enum.yml: each job keeps its table, and the job medians writes their medians into the summary"
fi

# the sum of the times of the areas, judged on every run (root ADR 0415):
# the step that times the areas and the step of every area record their
# start and end in $RUNNER_TEMP through enum-budget.sh step, and the last
# step of the job sums them with enum-budget.sh judge
enum_budget() { sh "$HERE/enum-budget.sh" "$@"; }
EB=$WORK/enum-budget
mkdir -p "$EB"
: >"$WORK/in"
# I2 the boundaries of the table of the ADR: steps of 1800 and 1799, 1800
# and 1800, 1800 and 1801 seconds, and a run whose steps were all left out
printf '100\t1900\n5000\t6799\n' >"$EB/3599"
printf '100\t1900\n5000\t6800\n' >"$EB/3600"
printf '100\t1900\n5000\t6801\n' >"$EB/3601"
: >"$EB/none"
run enum_budget judge "$EB/3599"
expect "root ADR 0415 I2: a sum of 59 minutes 59 seconds does not fail" 0
run enum_budget judge "$EB/3600"
expect "root ADR 0415 I2: a sum of exactly 60 minutes does not fail" 0
run enum_budget judge "$EB/3601"
expect "root ADR 0415 I2: a sum of 60 minutes 1 second fails" 1
if grep -qF '3601' "$WORK/err"; then ok; else ng "root ADR 0415 I2: the failure says the sum"; fi
run enum_budget judge "$EB/none"
expect "root ADR 0415 I2: a run whose steps were all left out sums to 0 and does not fail" 0
if grep -qx 'the areas took 0 seconds of 3600' "$WORK/out"; then ok; else ng "root ADR 0415 I2: the sum of no step is 0"; fi
# no file: no step wrote one, as when main has not changed
run enum_budget judge "$EB/no-such-file"
expect "root ADR 0415 I2: a run with no record sums to 0 and does not fail" 0
# a line that is not two times is an error, not a time of 0
printf '100\tx\n' >"$EB/bad"
run enum_budget judge "$EB/bad"
expect "root ADR 0415 I2: a line that is not two times fails" 2
printf '200\t100\n' >"$EB/back"
run enum_budget judge "$EB/back"
expect "root ADR 0415 I2: an end before its start fails" 2
run enum_budget
expect "root ADR 0415 I2: enum-budget.sh needs a command" 2
# step: the script of the step runs under sh -e with the exit code of the
# step, and one line of its start and its end is added to the record,
# whether the script passes or fails
printf 'echo ran\n' >"$EB/pass.sh"
printf 'false\necho not reached\n' >"$EB/fail.sh"
rm -f "$EB/steps.tsv"
run env RUNNER_TEMP="$EB" sh "$HERE/enum-budget.sh" step "$EB/pass.sh"
if [ "$CODE" = 0 ] && grep -qx ran "$WORK/out"; then ok; else ng "root ADR 0415 I2: step runs the script of the step"; fi
run env RUNNER_TEMP="$EB" sh "$HERE/enum-budget.sh" step "$EB/fail.sh"
if [ "$CODE" = 1 ] && ! grep -q 'not reached' "$WORK/out"; then ok; else ng "root ADR 0415 I2: step fails with the script, under sh -e"; fi
if [ "$(wc -l <"$EB/enum-steps.tsv" | tr -d ' ')" = 2 ] &&
  awk -F '\t' 'NF != 2 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ || $2 < $1 { bad = 1 } END { exit bad }' "$EB/enum-steps.tsv"; then ok; else
  ng "root ADR 0415 I2: step adds the start and the end of each run to \$RUNNER_TEMP/enum-steps.tsv"
fi
run env -u RUNNER_TEMP sh "$HERE/enum-budget.sh" step "$EB/pass.sh"
expect "root ADR 0415 I2: step needs RUNNER_TEMP" 2
# the workflow: the step that times the areas and the step of every area
# run through enum-budget.sh step, and the last step of the job enum
# judges, unless the run is cancelled
EJ=$WORK/enum-job
awk '$0 == "  enum:" { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$ENUM_YML" >"$EJ"
awk '
  function flush() { if (step != "") { if (timed && !shell) bad = 1; if (shell) n++ } step = ""; timed = 0; shell = 0 }
  /^      - / { flush(); step = $0 }
  /^          GOLEM_ENUM_[A-Z0-9_]*DEPTH:/ || index($0, "sh scripts/ci/enum-timings.sh > ") { timed = 1 }
  $0 == "        shell: sh scripts/ci/enum-budget.sh step {0}" { shell = 1 }
  { step = step "\n" $0 }
  END { flush(); print (bad ? "bad" : n) }
' "$EJ" >"$EB/shells"
if [ -s "$EA" ] && [ "$(cat "$EB/shells")" = "$(($(wc -l <"$EA" | tr -d ' ') + 1))" ]; then ok; else
  ng "root ADR 0415 I2: enum.yml: the step that times the areas and the step of every area, and no other, run through enum-budget.sh step"
fi
last=$(awk '/^      - / { s = "" } { s = s $0 "\n" } END { printf "%s", s }' "$EJ")
if printf '%s\n' "$last" | grep -qx "        if: \${{ !cancelled() }}" &&
  printf '%s\n' "$last" | grep -qxF '        run: sh scripts/ci/enum-budget.sh judge "$RUNNER_TEMP/enum-steps.tsv"'; then ok; else
  ng "root ADR 0415 I2: enum.yml: the last step of the job enum judges the sum, if: \${{ !cancelled() }}"
fi
if grep -q 'gh api\|github-api-read' "$EJ"; then ng "root ADR 0415 I2: enum.yml: the judgement reads no API"; else ok; fi
# I3 (root ADR 0415): no test has the replaced ADR in its name
if git -C "$HERE/../.." grep -n -e 'ADR 031[9]' -- modules scripts experiments ':!*.md' >"$WORK/out" 2>"$WORK/err"; then
  ng "root ADR 0415 I3: no test has in its name the ADR that root ADR 0345 replaced"
else ok; fi

# enum-timings.sh on workflows of its own: a cabal whose list-bin names a
# test executable that says what it was given, and a clock that gives the
# times of a list, one per call; the three write what they did, in order,
# to one log (docs/adr ADR 0286)
ET=$WORK/enum-timings
mkdir -p "$ET"
cat >"$ET/cabal" <<'CABAL'
#!/bin/sh
printf 'cabal %s\n' "$*" >>"$ET_DIR/events"
case "$*" in
  "list-bin golem-layout-test") [ -z "${ET_NO_BIN-}" ] || exit 1; printf '%s\n' "$ET_DIR/bin" ;;
  *) exit 1 ;;
esac
CABAL
chmod +x "$ET/cabal"
cat >"$ET/bin" <<'BIN'
#!/bin/sh
printf 'bin %s|%s|%s\n' "$*" "${GOLEM_ENUM_DEPTH-unset}" "${GOLEM_ENUM_LINES_SAMPLES-unset}" >>"$ET_DIR/events"
case "$*" in *"/broken/"*) exit 1 ;; esac
exit 0
BIN
chmod +x "$ET/bin"
cat >"$ET/clock" <<'CLOCK'
#!/bin/sh
echo clock >>"$ET_DIR/events"
head -n 1 "$ET_DIR/times"
tail -n +2 "$ET_DIR/times" >"$ET_DIR/times.next"
mv "$ET_DIR/times.next" "$ET_DIR/times"
CLOCK
chmod +x "$ET/clock"
# et_workflow FILE PATTERN...: a workflow with one area per pattern, and a step that is not one
et_workflow() {
  out=$1
  shift
  {
    printf 'name: Enum\njobs:\n  enum:\n    steps:\n      - uses: actions/checkout@v7\n      - name: Build\n        run: cabal build golem-layout-test\n'
    n=0
    for p in "$@"; do
      n=$((n + 1))
      printf "      - name: Area %s\n        if: \${{ !cancelled() }}\n        env:\n          GOLEM_ENUM_A%s_DEPTH: \"3\"\n        run: cabal test golem-layout-test --test-option=-p --test-option='%s'\n" "$n" "$n" "$p"
    done
  } >"$out"
}
et_run() {
  printf '%s\n' "$@" >"$ET/times"
  : >"$ET/events"
  run env ET_DIR="$ET" CABAL="$ET/cabal" CLOCK="$ET/clock" GOLEM_ENUM_DEPTH=5 GOLEM_ENUM_LINES_SAMPLES=9 sh "$HERE/enum-timings.sh" "$ET/w.yml"
}
et_workflow "$ET/w.yml" '/one/' '/two/&&/three/'
run enum_timings --list "$ET/w.yml"
expect "enum-timings: --list writes the variable, the pattern and the condition of each area" 0 "GOLEM_ENUM_A1_DEPTH	/one/	\${{ !cancelled() }}
GOLEM_ENUM_A2_DEPTH	/two/&&/three/	\${{ !cancelled() }}"
# the budget of an area is 10 seconds: exactly 10 is within it, 10.01 is over
et_run 100 110 200 210.01
expect "enum-timings: N5 a row per area and the sum, 10 seconds within the budget and 10.01 over" 0 "| 範囲 | \`-p\` の式 | 秒 | 予算 | テスト |
| --- | --- | --- | --- | --- |
| \`GOLEM_ENUM_A1_DEPTH\` | \`/one/\` | 10.00 | 10 秒以内 | 通る |
| \`GOLEM_ENUM_A2_DEPTH\` | \`/two/&&/three/\` | 10.01 | 10 秒を超える | 通る |
| 和 | | 20.01 | 30 秒以内 | |"
# M1 the executable of cabal list-bin runs once an area, with -p and the
# pattern and no variable GOLEM_ENUM_*, between the two readings of the
# clock; cabal runs no test
if [ "$(cat "$ET/events")" = "cabal list-bin golem-layout-test
clock
bin -p /one/|unset|unset
clock
clock
bin -p /two/&&/three/|unset|unset
clock" ]; then ok; else ng "enum-timings: M1 two areas time the executable alone, once each, with -p and the pattern"; sed 's/^/  /' "$ET/events"; fi
et_workflow "$ET/w.yml" '/a/' '/b/' '/c/' '/d/' '/e/' '/f/'
et_run 0 1 1 2 2 3 3 4 4 5 5 6
if [ "$CODE" = 0 ] && [ "$(grep -c '^bin -p /[a-f]/|unset|unset$' "$ET/events")" = 6 ] && [ "$(grep -c '^cabal ' "$ET/events")" = 1 ] &&
  [ "$(grep -c '^clock$' "$ET/events")" = 12 ] && [ "$(tail -n 1 "$WORK/out")" = "| 和 | | 6.00 | 30 秒以内 | |" ]; then ok; else
  ng "enum-timings: M1 six areas run the executable six times, and cabal once"
fi
# M1 without the executable: no table, no test, and the script fails
et_workflow "$ET/w.yml" '/one/'
printf '0\n1\n' >"$ET/times"
: >"$ET/events"
run env ET_DIR="$ET" ET_NO_BIN=1 CABAL="$ET/cabal" CLOCK="$ET/clock" sh "$HERE/enum-timings.sh" "$ET/w.yml"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ] && [ "$(cat "$ET/events")" = "cabal list-bin golem-layout-test" ]; then ok; else ng "enum-timings: M1 cabal list-bin fails, and so does the script, before any test"; fi
# the sum: 30 seconds within the budget, over it when every area is within its own
et_workflow "$ET/w.yml" '/a/' '/b/' '/c/'
et_run 0 10 10 20 20 30
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "| 和 | | 30.00 | 30 秒以内 | |" ]; then ok; else ng "enum-timings: a sum of 30 seconds is within the budget"; fi
et_workflow "$ET/w.yml" '/a/' '/b/' '/c/' '/d/'
et_run 0 8 8 16 16 24 24 32
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "| 和 | | 32.00 | 30 秒を超える | |" ] && [ "$(grep -c '10 秒以内' "$WORK/out")" = 4 ]; then ok; else ng "enum-timings: only the sum over its budget, and the script does not fail"; fi
# tests that fail fail the script, after every area has run
et_workflow "$ET/w.yml" '/broken/' '/b/'
et_run 0 1 1 2
if [ "$CODE" = 1 ] && grep -qF '| `/broken/` | 1.00 | 10 秒以内 | 落ちる |' "$WORK/out" && grep -qF '| `/b/` | 1.00 | 10 秒以内 | 通る |' "$WORK/out"; then ok; else ng "enum-timings: a failing area fails the script after the others ran"; fi
# a step without the depth of an area, or another command, is not an area
printf "jobs:\n  enum:\n    steps:\n      - name: no depth\n        run: cabal test golem-layout-test --test-option=-p --test-option='/x/'\n      - name: other\n        env:\n          GOLEM_ENUM_X_DEPTH: \"3\"\n        run: cabal test golem-layout-test\n" >"$ET/none.yml"
run enum_timings --list "$ET/none.yml"
expect "enum-timings: a step is an area with both a depth and a pattern" 0 ""
run enum_timings "$ET/none.yml"
expect "enum-timings: a workflow without areas fails" 1

# enum-timings.sh --median on tables of its own (docs/adr ADR 0286)
# et_table FILE SUM SECONDS...: a table of enum-timings.sh with an area
# /aN/ of GOLEM_ENUM_AN_DEPTH for each of SECONDS, and the sum SUM
et_table() {
  out=$1 sum=$2
  shift 2
  {
    printf '| 範囲 | `-p` の式 | 秒 | 予算 | テスト |\n| --- | --- | --- | --- | --- |\n'
    n=0
    for s in "$@"; do
      n=$((n + 1))
      printf '| `GOLEM_ENUM_A%s_DEPTH` | `/a%s/` | %s | - | 通る |\n' "$n" "$n" "$s"
    done
    printf '| 和 | | %s | - | |\n' "$sum"
  } >"$out"
}
EM=$ET/median
mkdir -p "$EM"
# M2 one table: its own seconds
et_table "$EM/1" 3.00 1.00 2.00
run enum_timings --median "$EM/1"
expect "enum-timings: M2 the median of one table is its seconds" 0 "| 範囲 | \`-p\` の式 | 1 | 中央値 | 予算 |
| --- | --- | --- | --- | --- |
| \`GOLEM_ENUM_A1_DEPTH\` | \`/a1/\` | 1.00 | 1.00 | 10 秒以内 |
| \`GOLEM_ENUM_A2_DEPTH\` | \`/a2/\` | 2.00 | 2.00 | 10 秒以内 |
| 和 | | 3.00 | 3.00 | 30 秒以内 |"
# M2 two tables: the mean of the two in the middle
et_table "$EM/2" 7.00 2.00 5.00
run enum_timings --median "$EM/1" "$EM/2"
expect "enum-timings: M2 the median of two tables is the mean of the two" 0 "| 範囲 | \`-p\` の式 | 1 | 2 | 中央値 | 予算 |
| --- | --- | --- | --- | --- | --- |
| \`GOLEM_ENUM_A1_DEPTH\` | \`/a1/\` | 1.00 | 2.00 | 1.50 | 10 秒以内 |
| \`GOLEM_ENUM_A2_DEPTH\` | \`/a2/\` | 2.00 | 5.00 | 3.50 | 10 秒以内 |
| 和 | | 3.00 | 7.00 | 5.00 | 30 秒以内 |"
# M2 three tables: the one in the middle, whatever the order of the tables
et_table "$EM/3" 4.00 9.00 0.50
run enum_timings --median "$EM/3" "$EM/1" "$EM/2"
if [ "$CODE" = 0 ] && grep -qxF '| `GOLEM_ENUM_A1_DEPTH` | `/a1/` | 9.00 | 1.00 | 2.00 | 2.00 | 10 秒以内 |' "$WORK/out" &&
  grep -qxF '| `GOLEM_ENUM_A2_DEPTH` | `/a2/` | 0.50 | 2.00 | 5.00 | 2.00 | 10 秒以内 |' "$WORK/out" &&
  grep -qxF '| 和 | | 4.00 | 3.00 | 7.00 | 4.00 | 30 秒以内 |' "$WORK/out"; then ok; else ng "enum-timings: M2 the median of three tables is the one in the middle"; fi
# M2 four tables, where the median of the sums (8, 9, 10, 10: 9.50) is not
# the sum of the medians of the areas (5.00 + 3.50 = 8.50)
et_table "$EM/4a" 10.00 1.00 9.00
et_table "$EM/4b" 10.00 9.00 1.00
et_table "$EM/4c" 8.00 4.00 4.00
et_table "$EM/4d" 9.00 6.00 3.00
run enum_timings --median "$EM/4a" "$EM/4b" "$EM/4c" "$EM/4d"
expect "enum-timings: M2 the sum is the median of the sums of four tables, not the sum of the medians" 0 "| 範囲 | \`-p\` の式 | 1 | 2 | 3 | 4 | 中央値 | 予算 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| \`GOLEM_ENUM_A1_DEPTH\` | \`/a1/\` | 1.00 | 9.00 | 4.00 | 6.00 | 5.00 | 10 秒以内 |
| \`GOLEM_ENUM_A2_DEPTH\` | \`/a2/\` | 9.00 | 1.00 | 4.00 | 3.00 | 3.50 | 10 秒以内 |
| 和 | | 10.00 | 10.00 | 8.00 | 9.00 | 9.50 | 30 秒以内 |"
# M3 the budgets on the medians: 10.00 and 30.00 within, 10.01 and 30.01 over
et_table "$EM/b1" 30.00 10.00 20.00
run enum_timings --median "$EM/b1"
if [ "$CODE" = 0 ] && grep -qxF '| `GOLEM_ENUM_A1_DEPTH` | `/a1/` | 10.00 | 10.00 | 10 秒以内 |' "$WORK/out" &&
  grep -qxF '| 和 | | 30.00 | 30.00 | 30 秒以内 |' "$WORK/out"; then ok; else ng "enum-timings: M3 a median of 10.00 an area and 30.00 in all is within the budgets"; fi
et_table "$EM/b2" 30.01 10.01 20.00
run enum_timings --median "$EM/b2"
if [ "$CODE" = 0 ] && grep -qxF '| `GOLEM_ENUM_A1_DEPTH` | `/a1/` | 10.01 | 10.01 | 10 秒を超える |' "$WORK/out" &&
  grep -qxF '| 和 | | 30.01 | 30.01 | 30 秒を超える |' "$WORK/out"; then ok; else ng "enum-timings: M3 a median of 10.01 an area and 30.01 in all is over the budgets"; fi
# M3 one table over the budgets, the median within: no mark
et_table "$EM/c1" 40.00 12.00 1.00
et_table "$EM/c2" 20.00 8.00 1.00
et_table "$EM/c3" 20.00 9.00 1.00
run enum_timings --median "$EM/c1" "$EM/c2" "$EM/c3"
if [ "$CODE" = 0 ] && ! grep -q '超える' "$WORK/out" && grep -qxF '| `GOLEM_ENUM_A1_DEPTH` | `/a1/` | 12.00 | 8.00 | 9.00 | 9.00 | 10 秒以内 |' "$WORK/out" &&
  grep -qxF '| 和 | | 40.00 | 20.00 | 20.00 | 20.00 | 30 秒以内 |' "$WORK/out"; then ok; else ng "enum-timings: M3 one table over the budgets, the medians within, marks nothing"; fi
# M4 the areas of the tables differ: no table, and the script fails
et_table "$EM/m1" 3.00 1.00 2.00
et_table "$EM/m2" 1.00 1.00
run enum_timings --median "$EM/m1" "$EM/m1" "$EM/m2"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng "enum-timings: M4 a table without one of the areas fails, writing no table"; fi
sed 's|`/a1/`|`/a9/`|' "$EM/m1" >"$EM/m3"
run enum_timings --median "$EM/m1" "$EM/m3"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng "enum-timings: M4 a table with another pattern fails, writing no table"; fi
{ sed -n 1,2p "$EM/m1"; sed -n 4p "$EM/m1"; sed -n 3p "$EM/m1"; sed -n 5p "$EM/m1"; } >"$EM/m4"
run enum_timings --median "$EM/m1" "$EM/m4"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng "enum-timings: M4 the areas in another order fail, writing no table"; fi
run enum_timings --median "$EM/m1" "$EM/m1"
expect "enum-timings: M4 the same areas in the same order make a table" 0
run enum_timings --median
expect "enum-timings: --median needs a table" 2

# ---------------------------------------------------------------- advisories.yml
# (docs/adr/0157-check-wasmtime-pin-against-advisories.md)

ADV_YML=$HERE/../../.github/workflows/advisories.yml
if [ -f "$ADV_YML" ]; then ok; else ng "advisories.yml: exists"; fi
# once a day, and by hand; never on a pull request or a push
if grep -qE '^    - cron: "[0-9]+ [0-9]+ \* \* \*"$' "$ADV_YML" && grep -qx '  workflow_dispatch:' "$ADV_YML" &&
  ! grep -qE '^  (pull_request|push):' "$ADV_YML"; then ok; else ng "advisories.yml: a schedule of once a day and workflow_dispatch only"; fi
if [ "$(awk '/^permissions:/ { on = 1; next } on && /^[^ ]/ { on = 0 } on && /^  [a-z]/' "$ADV_YML")" = "  contents: read" ] &&
  ! grep -qE ': *write' "$ADV_YML"; then ok; else ng "advisories.yml: the permissions are contents: read only"; fi
if grep -qF 'GH_TOKEN: ${{ github.token }}' "$ADV_YML" && grep -qx '        run: sh scripts/wasmtime-advisories.sh' "$ADV_YML"; then ok; else ng "advisories.yml: runs wasmtime-advisories.sh with the token of the run"; fi

# ---------------------------------------------------------------- test-suites.sh
# (docs/adr/0140-ci-split-test-runners-and-visual-pdfs-first.md)

test_suites() { sh "$HERE/test-suites.sh" "$@"; }
TS=$WORK/test-suites
mkdir -p "$TS/golem-driver" "$TS/golem-pdf" "$TS/golem-plain" "$TS/other-dir"
printf 'cabal-version: 3.0\nname:          golem-driver\n\nlibrary\n  exposed-modules: A\n\ntest-suite golem-driver-test\n  type: exitcode-stdio-1.0\n\ntest-suite golem-driver-parallel-test\n  type: exitcode-stdio-1.0\n\ntest-suite golem-driver-pdf-test\n  type: exitcode-stdio-1.0\n' >"$TS/golem-driver/golem-driver.cabal"
printf 'cabal-version: 3.0\nname: golem-pdf\n\nlibrary\n\nTest-Suite   golem-pdf-test\n  type: exitcode-stdio-1.0\n' >"$TS/golem-pdf/golem-pdf.cabal"
printf 'cabal-version: 3.0\nname: golem-plain\n\nlibrary\n' >"$TS/golem-plain/golem-plain.cabal"
# the name of the package, not of its directory
printf 'cabal-version: 3.0\nname: golem-renamed\n\ntest-suite renamed-test\n  type: exitcode-stdio-1.0\n' >"$TS/other-dir/golem-renamed.cabal"
: >"$WORK/in"
run test_suites driver "$TS"
expect "test-suites: driver has the suites of golem-driver" 0 "golem-driver:test:golem-driver-test
golem-driver:test:golem-driver-parallel-test
golem-driver:test:golem-driver-pdf-test"
run test_suites driver-a "$TS"
expect "root ADR 0416 I2: test-suites: driver-a has the suites of golem-driver of DRIVER_A" 0 "golem-driver:test:golem-driver-pdf-test"
run test_suites driver-b "$TS"
expect "root ADR 0416 I2: test-suites: driver-b has the other suites of golem-driver" 0 "golem-driver:test:golem-driver-test
golem-driver:test:golem-driver-parallel-test"
run test_suites rest "$TS"
expect "test-suites: rest has every other suite, by the name of its package" 0 "golem-pdf:test:golem-pdf-test
golem-renamed:test:renamed-test"
run test_suites all "$TS"
expect "test-suites: all is all of cabal test all" 0 "all"
run test_suites
expect "test-suites: no argument" 2
run test_suites tests "$TS"
expect "test-suites: an unknown part" 2
run test_suites driver "$WORK/no-such-modules"
expect "test-suites: no such directory" 1
# the real modules/: driver and rest share no suite, and together they are
# every test-suite of modules/*/*.cabal
test_suites driver >"$WORK/ts-driver" 2>"$WORK/err" || true
test_suites rest >"$WORK/ts-rest" 2>>"$WORK/err" || true
for f in "$HERE"/../../modules/*/*.cabal; do
  pkg=$(awk 'tolower($1) == "name:" { print $2; exit }' "$f")
  awk -v p="$pkg" 'tolower($1) == "test-suite" { print p ":test:" $2 }' "$f"
done | LC_ALL=C sort >"$WORK/ts-every"
if [ -s "$WORK/ts-driver" ] && [ -s "$WORK/ts-rest" ] &&
  [ -z "$(LC_ALL=C sort "$WORK/ts-driver" "$WORK/ts-rest" | uniq -d)" ] &&
  [ "$(cat "$WORK/ts-driver" "$WORK/ts-rest" | LC_ALL=C sort)" = "$(cat "$WORK/ts-every")" ] &&
  ! grep -qv '^golem-driver:' "$WORK/ts-driver"; then ok; else
  ng "test-suites: driver and rest of modules/ split every test suite in two"
fi
# driver-a, driver-b and driver-c split driver in three (root ADR 0416 I2, root ADR 0749)
test_suites driver-a >"$WORK/ts-driver-a" 2>>"$WORK/err" || true
test_suites driver-b >"$WORK/ts-driver-b" 2>>"$WORK/err" || true
test_suites driver-c >"$WORK/ts-driver-c" 2>>"$WORK/err" || true
if [ -s "$WORK/ts-driver-a" ] && [ -s "$WORK/ts-driver-b" ] && [ -s "$WORK/ts-driver-c" ] &&
  [ "$(cat "$WORK/ts-driver-a" "$WORK/ts-driver-b" "$WORK/ts-driver-c" | LC_ALL=C sort)" = "$(LC_ALL=C sort "$WORK/ts-driver")" ] &&
  [ -z "$(LC_ALL=C sort "$WORK/ts-driver-a" "$WORK/ts-driver-b" "$WORK/ts-driver-c" | uniq -d)" ]; then ok; else
  ng "root ADR 0416 I2: test-suites: driver-a, driver-b and driver-c of modules/ split driver in three (root ADR 0749)"
fi
# (docs/adr/0293 A1, root ADR 0415 I1): wasm is every suite of the golem
# packages that the packages: of cabal.project.wasm, next to MODULES,
# lists, and golem-test-support-test, and no other
printf 'packages:\n  modules/golem-pdf\n  modules/other-dir\n  third_party/other-package\n\ntests: False\n\npackage golem-driver\n  flags: -plugins\n' >"$WORK/cabal.project.wasm"
run test_suites wasm "$TS"
expect "root ADR 0415 I1: test-suites: wasm has the suites of the golem packages of cabal.project.wasm and golem-test-support-test" 0 "golem-pdf:test:golem-pdf-test
golem-renamed:test:renamed-test
golem-test-support:test:golem-test-support-test"
rm -f "$WORK/cabal.project.wasm"
run test_suites wasm "$TS"
expect "A1 test-suites: wasm without cabal.project.wasm" 1
test_suites wasm >"$WORK/ts-wasm" 2>"$WORK/err" || true
for d in $(sed -n 's|^  modules/\([a-z0-9-]*\)[[:space:]]*$|\1|p' "$HERE/../../cabal.project.wasm"); do
  f="$HERE/../../modules/$d/$d.cabal"
  pkg=$(awk 'tolower($1) == "name:" { print $2; exit }' "$f")
  awk -v p="$pkg" 'tolower($1) == "test-suite" { print p ":test:" $2 }' "$f"
done >"$WORK/ts-wasm-every"
# (root ADR 0415 I1) and golem-test-support-test, the suite of the limits
# of time on wasm32 (root ADR 0388 I2), without golem-test-support-par-test
if grep -qx 'test-suite golem-test-support-test' "$HERE/../../modules/golem-test-support/golem-test-support.cabal"; then ok; else
  ng "root ADR 0415 I1: golem-test-support has the suite golem-test-support-test"
fi
echo golem-test-support:test:golem-test-support-test >>"$WORK/ts-wasm-every"
LC_ALL=C sort -o "$WORK/ts-wasm-every" "$WORK/ts-wasm-every"
if [ -s "$WORK/ts-wasm-every" ] && [ "$(LC_ALL=C sort "$WORK/ts-wasm")" = "$(cat "$WORK/ts-wasm-every")" ]; then ok; else
  ng "root ADR 0415 I1: test-suites: wasm is every suite of the golem packages of cabal.project.wasm and golem-test-support-test"
fi
if grep -qF 'sh scripts/ci/test-suites.sh wasm' "$HERE/../../.github/workflows/wasm-tests.yml" 2>/dev/null; then ok; else
  ng "A1 wasm-tests.yml: runs the suites of test-suites.sh wasm"
fi

# ---------------------------------------------------------------- run-all.sh

run_all() { sh "$HERE/run-all.sh" "$@"; }
RA=$WORK/run-all
mkdir -p "$RA"
# the first ends last; the output is in the order of the arguments
printf 'sleep 1\necho one\necho one-err >&2\n' >"$RA/one.sh"
printf 'echo two\n' >"$RA/two.sh"
: >"$WORK/in"
run run_all "$RA/one.sh" "$RA/two.sh"
if [ "$CODE" = 0 ] && [ "$(grep -v '^==> ' "$WORK/out")" = "one
one-err
two" ] && [ "$(grep -c '^==> ' "$WORK/out")" = 2 ]; then ok; else ng "run-all: the outputs of the scripts, in the order of the arguments"; fi
if grep -q "^==> $RA/one.sh: exit 0" "$WORK/out"; then ok; else ng "run-all: a header names the script and its exit code"; fi
# the scripts run at the same time: each waits for the other's file
printf 'touch "%s/a"; i=0; while [ ! -f "%s/b" ]; do i=$((i + 1)); [ $i -lt 100 ] || exit 9; sleep 0.1; done\n' "$RA" "$RA" >"$RA/a.sh"
printf 'touch "%s/b"; i=0; while [ ! -f "%s/a" ]; do i=$((i + 1)); [ $i -lt 100 ] || exit 9; sleep 0.1; done\n' "$RA" "$RA" >"$RA/b.sh"
run run_all "$RA/a.sh" "$RA/b.sh"
expect "run-all: the scripts run at the same time" 0
# a failure fails the run, and the failed script is named on stderr; the
# others still run to their end
printf 'exit 3\n' >"$RA/three.sh"
run run_all "$RA/three.sh" "$RA/two.sh"
if [ "$CODE" = 1 ] && grep -qx "run-all: $RA/three.sh failed (exit 3)" "$WORK/err" && grep -qx two "$WORK/out"; then ok; else ng "run-all: a failed script fails the run and is named"; fi
# no standard input reaches the scripts
printf 'cat\n' >"$RA/cat.sh"
printf 'from stdin\n' >"$WORK/in"
run run_all "$RA/cat.sh"
if [ "$CODE" = 0 ] && ! grep -q 'from stdin' "$WORK/out"; then ok; else ng "run-all: the scripts read no standard input"; fi
: >"$WORK/in"
run run_all
expect "run-all: no argument" 2
# -t SECONDS stops a script still running after SECONDS seconds, writes
# what it wrote so far after a header that says so, and fails the run;
# the output of run-all.sh is closed when it ends, so a pipe after it
# does not wait for the stopped script (docs/adr/0154)
printf 'echo before\nsleep 30\necho after\n' >"$RA/hang.sh"
T0=$(date +%s)
CODE=0
sh "$HERE/run-all.sh" -t 2 "$RA/hang.sh" "$RA/two.sh" <"$WORK/in" 2>"$WORK/err" | cat >"$WORK/out" || true
sh "$HERE/run-all.sh" -t 2 "$RA/hang.sh" "$RA/two.sh" </dev/null >/dev/null 2>&1 || CODE=$?
T1=$(date +%s)
if [ $((T1 - T0)) -lt 20 ] && [ "$CODE" = 1 ] &&
  grep -A1 -xF "==> $RA/hang.sh: timed out after 2 s" "$WORK/out" | tail -1 | grep -qx before &&
  ! grep -qx after "$WORK/out" &&
  grep -q "^==> $RA/two.sh: exit 0" "$WORK/out"; then ok; else ng "run-all: -t stops a script over its seconds and writes what it wrote"; fi
if [ "$(cat "$WORK/err")" = "run-all: $RA/hang.sh timed out (2 s)" ]; then ok; else ng "run-all: a stopped script is named on stderr"; fi
run run_all -t 0 "$RA/two.sh"
expect "run-all: -t 0" 2
run run_all -t x "$RA/two.sh"
expect "run-all: -t of a word" 2

# ---------------------------------------------------------------- golem-driver's suites and threads
# (docs/adr/0146-threaded-golem-driver-test.md, root ADR 0416)
# The options are under if !arch(wasm32), indented (docs/adr/0293)

# stanza NAME: the lines of the test-suite NAME of golem-driver.cabal
# (common NAME for a common stanza)
DRIVER_CABAL=$HERE/../../modules/golem-driver/golem-driver.cabal
stanza() { awk -v n="$1" 'n !~ / / { n = "test-suite " n } $0 == n { on = 1; next } on && /^[^ \t-]/ { on = 0 } on' "$DRIVER_CABAL"; }
# modules NAME: the other-modules of the test-suite NAME, one per line, those
# under a condition too (the flag plugins, docs/adr ADR 0300)
modules_of() {
  stanza "$1" | awk '
    /^ +other-modules:/ { on = 1; sub(/^ +other-modules: */, ""); if ($0 != "") print $1; next }
    on && /^ +([a-z-]+:|if |else)/ { on = 0 }
    on { print $1 }'
}
# main_of NAME: the module of main-is of the test-suite NAME
main_of() { stanza "$1" | sed -n 's/^ *main-is: *\([A-Za-z]*\)\.hs$/\1/p'; }
# the four suites that golem-driver-test was split into (root ADR 0416)
THREADED="golem-driver-pdf-test golem-driver-page-test golem-driver-output-test golem-driver-cli-test"
if stanza "common driver-suite" | grep -Eq '^ +ghc-options: .*-threaded' && stanza "common driver-suite" | grep -qF '"-with-rtsopts=-N"'; then ok; else
  ng "golem-driver.cabal: the common stanza driver-suite is built -threaded with -N"
fi
for s in $THREADED; do
  if stanza "$s" | grep -qx '  import: *driver-suite' && [ -n "$(main_of "$s")" ]; then ok; else
    ng "golem-driver.cabal: $s imports driver-suite and has a main-is (root ADR 0416)"
  fi
done
if [ -n "$(stanza golem-driver-global-test)" ] && ! stanza golem-driver-global-test | grep -q -- '-threaded'; then ok; else
  ng "golem-driver.cabal: golem-driver-global-test is a suite without -threaded"
fi
if ! for s in $THREADED; do modules_of "$s"; done | grep -Eqx 'PluginsSpec|LocaleSpec' &&
  modules_of golem-driver-global-test | grep -qx PluginsSpec && modules_of golem-driver-global-test | grep -qx LocaleSpec; then ok; else
  ng "golem-driver.cabal: PluginsSpec and LocaleSpec are in golem-driver-global-test, not in the threaded suites"
fi
# the threaded suites change no state of the process: tasty runs their
# tests at the same time, and the others would read the state half changed
GLOBAL_STATE=$(for s in $THREADED; do for m in $(modules_of "$s") $(main_of "$s"); do
  grep -lwE 'withEnv|setEnv|unsetEnv|setLocaleEncoding|setCurrentDirectory|withCurrentDirectory' "$HERE/../../modules/golem-driver/test/$m.hs" 2>/dev/null
done; done)
if [ -n "$(modules_of golem-driver-pdf-test)" ] && [ -z "$GLOBAL_STATE" ]; then ok; else
  ng "golem-driver: no test of the threaded suites changes the state of the process ($GLOBAL_STATE)"
fi
# the time-out of the tests is hangTimeout of Support.hs, in one place
# (docs/adr/0237-raise-the-hang-time-outs-of-golem-driver-test-to-300-seconds.md)
OWN_TIMEOUT=$(for s in $THREADED; do for m in $(modules_of "$s") $(main_of "$s"); do
  [ "$m" = Support ] || grep -lw 'mkTimeout' "$HERE/../../modules/golem-driver/test/$m.hs" 2>/dev/null
done; done)
if [ -n "$(modules_of golem-driver-pdf-test)" ] && [ -z "$OWN_TIMEOUT" ] &&
  grep -qw 'hangTimeout' "$HERE/../../modules/golem-driver/test/Support.hs"; then ok; else
  ng "golem-driver: no module of the threaded suites but Support.hs has mkTimeout, and Support.hs has hangTimeout ($OWN_TIMEOUT)"
fi

# ---------------------------------------------------------------- test-only-deps.sh

PLANS=$HERE/testdata/test-only-deps
test_only_deps() { sh "$HERE/test-only-deps.sh" "$@"; }

# deps NAME CODE PLAN [COMPONENT...]: the exit code, and the components
# named on stderr (exactly these, when the code is 1)
deps() {
  name=$1 code=$2 plan=$3
  shift 3
  : >"$WORK/in"
  run test_only_deps "$plan"
  if [ "$CODE" != "$code" ]; then
    ng "test-only-deps: $name (exit code $CODE, expected $code)"
    return 0
  fi
  if [ "$code" = 1 ]; then
    for c in "$@"; do
      if ! grep -qF " $c " "$WORK/err"; then
        ng "test-only-deps: $name ($c is not on stderr)"
        return 0
      fi
    done
    if [ "$(wc -l <"$WORK/err" | tr -d ' ')" != $# ]; then
      ng "test-only-deps: $name (stderr has not $# lines)"
      return 0
    fi
  fi
  ok
}

deps "only test suites depend" 0 "$PLANS/test-only.json"
deps "an executable depends directly" 1 "$PLANS/exe-direct.json" golem-cli:exe:golem
deps "an executable depends through a library" 1 "$PLANS/exe-transitive.json" golem-cli:exe:golem golem-driver:lib
deps "a library no executable uses depends" 1 "$PLANS/lib-only.json" golem-lsp:lib:golem-lsp-internal
deps "the lib of a per-package element depends" 1 "$PLANS/package-components.json" golem-custom:lib
deps "only through exe-depends and setup" 0 "$PLANS/exe-depends.json"
deps "a package that is not local depends" 0 "$PLANS/not-local.json"
deps "golem-test-support is not in the plan" 0 "$PLANS/absent.json"
# golem-test-support depends on no package of this repository (docs/adr/0087)
deps "golem-test-support depends on a local package" 1 "$PLANS/support-local-direct.json" golem-syntax,
deps "golem-test-support reaches a local package through Hackage" 1 "$PLANS/support-local-through-hackage.json" golem-syntax,
deps "golem-test-support depends on Hackage packages only" 0 "$PLANS/support-hackage-only.json"
# golem-doc-gen, the generators of the semantic IR, is only for the test
# suites too, and may depend on golem-doc (docs/adr/0191)
deps "a library depends directly on golem-doc-gen" 1 "$PLANS/docgen-direct.json" golem-driver:lib
deps "a library reaches golem-doc-gen through another package" 1 "$PLANS/docgen-transitive.json" golem-driver:lib golem-plugin:lib
deps "only test suites depend on golem-doc-gen, which depends on golem-doc" 0 "$PLANS/docgen-test-only.json"
# a test suite depends on no golem-* package that the library of its
# package does not reach, but golem-test-support and golem-doc-gen
# (root ADR 0494)
deps "the golem-* packages of a test suite are in the closure of its library (root ADR 0494 I1, I2)" 0 "$PLANS/suite-in-closure.json"
deps "a test suite adds golem-test-support and golem-doc-gen only (root ADR 0494 I1, I2)" 0 "$PLANS/suite-test-only.json"
deps "a test suite depends on a golem-* package outside the closure of its library (root ADR 0494 I2)" 1 "$PLANS/suite-outside.json" golem-layout:test:golem-layout-test
deps "the test suites of two packages, one per-package, each depend on one (root ADR 0494 I2)" 1 "$PLANS/suite-two-packages.json" golem-layout:test:golem-layout-test golem-lsp:test:golem-lsp-test
deps "a package without a library: the closure of its executable (root ADR 0494 I1, I2)" 1 "$PLANS/suite-executable.json" golem-cli:test:golem-cli-test
if grep -q 'golem-driver' "$WORK/err"; then ng "test-only-deps: golem-driver, which the executable reaches, is not on stderr (root ADR 0494 I1)"; else ok; fi
# golem-length is a utility package: any component may depend on it,
# and its library reaches no other golem-* package (root ADR 0505). The
# tests of root ADR 0494 above stay unchanged (I3).
deps "a test suite depends on golem-length, which its library does not reach (root ADR 0505 I1)" 0 "$PLANS/utility-suite-only.json"
deps "a test suite depends on golem-length and golem-pdf: only golem-pdf (root ADR 0505 I1, I3)" 1 "$PLANS/utility-suite-and-other.json" golem-layout:test:golem-layout-test
if grep -q 'golem-pdf' "$WORK/err" && ! grep -q 'golem-length' "$WORK/err"; then ok; else ng "test-only-deps: golem-pdf, not golem-length, is on stderr (root ADR 0505 I1)"; fi
deps "the library of golem-length depends on golem-color (root ADR 0505 I2)" 1 "$PLANS/utility-lib-local.json" golem-length:lib
if grep -q 'golem-color' "$WORK/err"; then ok; else ng "test-only-deps: golem-color is on stderr (root ADR 0505 I2)"; fi
deps "the lib of a per-package golem-length reaches golem-color through golem-unicode (root ADR 0505 I2)" 1 "$PLANS/utility-lib-package-components.json" golem-length:lib golem-length:lib
deps "the test suite of golem-length depends on golem-test-support (root ADR 0505 I2)" 0 "$PLANS/utility-suite-support.json"
deps "no such file" 2 "$WORK/no-such-plan.json"
printf 'not json\n' >"$WORK/bad.json"
deps "not JSON" 2 "$WORK/bad.json"
printf '{"cabal-version":"3.16.1.0"}\n' >"$WORK/no-plan.json"
deps "no install-plan" 2 "$WORK/no-plan.json"
: >"$WORK/in"
run test_only_deps
expect "test-only-deps: no argument" 2

# ---------------------------------------------------------------- used-deps.sh
# (root ADR 0493): each tree of testdata/used-deps is a ROOT with modules/

USED=$HERE/testdata/used-deps
used_deps() { sh "$HERE/used-deps.sh" "$@"; }
# used NAME CODE TREE [LINE...]: the exit code, and the lines on stderr
# (exactly these, when the code is 1)
used() {
  name=$1 code=$2 tree=$3
  shift 3
  : >"$WORK/in"
  run used_deps "$tree"
  if [ "$CODE" != "$code" ]; then
    ng "used-deps: $name (exit code $CODE, expected $code)"
    return 0
  fi
  if [ "$code" = 0 ] && [ -s "$WORK/err" ]; then
    ng "used-deps: $name (stderr is not empty)"
    return 0
  fi
  if [ "$code" = 1 ]; then
    for l in "$@"; do
      if ! grep -qxF "used-deps: $l, but no source of it imports a module of it" "$WORK/err"; then
        ng "used-deps: $name ($l is not on stderr)"
        return 0
      fi
    done
    if [ "$(wc -l <"$WORK/err" | tr -d ' ')" != $# ]; then
      ng "used-deps: $name (stderr has not $# lines)"
      return 0
    fi
  fi
  ok
}

used "every declaration is used, qualified imports, a test suite and its own library (root ADR 0493 I1)" 0 "$USED/used"
used "a library declares a package it does not import (root ADR 0493 I1, I2)" 1 "$USED/library" \
  "golem-b library declares golem-a"
used "a test suite and an executable each declare one (root ADR 0493 I1, I2)" 1 "$USED/test-and-exe" \
  "golem-b test-suite golem-b-test declares golem-a" "golem-b executable golem-b declares golem-a"
used "a common stanza declares one (root ADR 0493 I2, I3)" 1 "$USED/common" \
  "golem-b library declares golem-a"
used "only the sources of a flag import it (root ADR 0493 I1, I3)" 0 "$USED/flag"
used "only comments import it (root ADR 0493 I1)" 1 "$USED/comment" \
  "golem-b library declares golem-a"
used "Golem.DocGen is not a module of golem-doc (root ADR 0493 I1)" 1 "$USED/prefix" \
  "golem-b library declares golem-doc"
used "a .cabal file without a name (root ADR 0493 I1)" 2 "$USED/unreadable"
used "no .cabal file (root ADR 0493 I1)" 2 "$WORK/no-such-root"
used "the repository (root ADR 0493 I4)" 0 "$HERE/../.."

# ---------------------------------------------------------------- determinism-hashes.sh
# (docs/adr/0173)

HASHES=$HERE/testdata/determinism-hashes
determinism_hashes() { sh "$HERE/determinism-hashes.sh" "$@"; }
# hashes NAME CODE LIST [LINE...]: compares LIST with hashes.txt of the
# testdata; the exit code, and the LINEs on stdout (exactly these, when the
# code is 1)
hashes() {
  name=$1 code=$2 list=$3
  shift 3
  : >"$WORK/in"
  run determinism_hashes "$HASHES/$list" "$HASHES/hashes.txt"
  if [ "$CODE" != "$code" ]; then
    ng "determinism-hashes: $name (exit code $CODE, expected $code)"
    return 0
  fi
  for l in "$@"; do
    if ! grep -qxF -- "$l" "$WORK/out"; then
      ng "determinism-hashes: $name (\"$l\" is not on stdout)"
      return 0
    fi
  done
  if [ "$code" = 1 ] && [ "$(wc -l <"$WORK/out" | tr -d ' ')" != $# ]; then
    ng "determinism-hashes: $name (stdout has not $# lines)"
    return 0
  fi
  ok
}
A=1111111111111111111111111111111111111111111111111111111111111111
C=3333333333333333333333333333333333333333333333333333333333333333
E=4444444444444444444444444444444444444444444444444444444444444444
hashes "the same list" 0 same.txt
hashes "the manuals are left out" 0 manuals.txt
hashes "one hash differs" 1 changed.txt "hashes.txt: $A  sample/build/html/index.html" "outputs: $E  sample/build/html/index.html"
hashes "a line is missing" 1 missing.txt "hashes.txt: $C  sample/stderr"
hashes "a line is more" 1 extra.txt "outputs: $E  sample/build/html/style.css"
hashes "an exit code differs" 1 exit.txt "hashes.txt: exit 0  sample" "outputs: exit 1  sample"
: >"$WORK/in"
run determinism_hashes "$HASHES/same.txt" "$WORK/no-such-hashes.txt"
expect "determinism-hashes: no hashes.txt" 2
run determinism_hashes "$HASHES/same.txt"
expect "determinism-hashes: one argument" 2

# ---------------------------------------------------------------- doc-deps.sh
# (docs/adr/0173)

DOC_PLANS=$HERE/testdata/doc-deps
doc_deps() { sh "$HERE/doc-deps.sh" "$@"; }
# docdeps NAME CODE PLAN [LINE...]: the exit code, and the lines on stderr
# (exactly these, when the code is 1)
docdeps() {
  name=$1 code=$2 plan=$3
  shift 3
  : >"$WORK/in"
  run doc_deps "$plan"
  if [ "$CODE" != "$code" ]; then
    ng "doc-deps: $name (exit code $CODE, expected $code)"
    return 0
  fi
  for l in "$@"; do
    if ! grep -qxF -- "$l" "$WORK/err"; then
      ng "doc-deps: $name (\"$l\" is not on stderr)"
      return 0
    fi
  done
  if [ "$code" = 1 ] && [ "$(wc -l <"$WORK/err" | tr -d ' ')" != $# ]; then
    ng "doc-deps: $name (stderr has not $# lines)"
    return 0
  fi
  ok
}
docdeps "the four packages as the ADR has them" 0 "$DOC_PLANS/ok.json"
docdeps "golem-doc depends on golem-assemble, and through it on golem-numerals" 1 "$DOC_PLANS/doc-assemble.json" \
  "doc-deps: golem-doc depends on golem-assemble" "doc-deps: golem-doc depends on golem-numerals"
docdeps "golem-doc reaches golem-numerals through another package" 1 "$DOC_PLANS/doc-numerals-through.json" \
  "doc-deps: golem-doc depends on golem-numerals"
docdeps "golem-bibliography depends on golem-doc" 1 "$DOC_PLANS/bibliography-doc.json" \
  "doc-deps: golem-bibliography depends on golem-doc"
docdeps "golem-numerals depends on golem-doc" 1 "$DOC_PLANS/numerals-doc.json" \
  "doc-deps: golem-numerals depends on golem-doc"
docdeps "the lib of a per-package element" 1 "$DOC_PLANS/per-package.json" \
  "doc-deps: golem-doc depends on golem-bibliography"
# the library of golem-doc reaches no package of the geometry (root ADR 0743)
docdeps "root ADR 0743 I2: golem-doc reaches golem-geometry through golem-syntax" 1 "$DOC_PLANS/doc-geometry-through.json" \
  "doc-deps: golem-doc depends on golem-geometry"
# the library of golem-typeset reaches none of the evaluation, the other
# outputs and the tools (docs/adr/0192)
docdeps "golem-typeset depends on golem-eval" 1 "$DOC_PLANS/typeset-eval.json" \
  "doc-deps: golem-typeset depends on golem-eval"
# the library of golem-evaluate reaches none of golem-driver and the outputs,
# and the library of golem-lsp none of golem-driver and the outputs but
# golem-pdf, which golem-preflight brings; ok.json has both, golem-lsp
# reaching golem-pdf, and a test suite of golem-lsp on golem-typeset
docdeps "root ADR 0434 I1, I2: golem-evaluate and golem-lsp as the ADR has them" 0 "$DOC_PLANS/ok.json"
docdeps "root ADR 0434 I1, I2: golem-evaluate depends on golem-typeset, and golem-lsp through it" 1 "$DOC_PLANS/evaluate-typeset.json" \
  "doc-deps: golem-evaluate depends on golem-typeset" "doc-deps: golem-lsp depends on golem-typeset"
docdeps "root ADR 0434 I2: golem-lsp depends on golem-driver" 1 "$DOC_PLANS/lsp-driver.json" \
  "doc-deps: golem-lsp depends on golem-driver"
docdeps "root ADR 0434 I1: no library of golem-evaluate in the plan" 2 "$DOC_PLANS/no-evaluate.json"
# the library of golem-project, which reads manifest.toml and style.toml,
# reaches neither golem-assemble nor golem-doc (root ADR 0498)
docdeps "root ADR 0498 I1, I2: golem-project, golem-bibliography and golem-numerals as the ADR has them" 0 "$DOC_PLANS/ok.json"
docdeps "root ADR 0498 I1: golem-project depends on golem-assemble, and through it on golem-doc" 1 "$DOC_PLANS/project-assemble.json" \
  "doc-deps: golem-project depends on golem-assemble" "doc-deps: golem-project depends on golem-doc"
docdeps "root ADR 0498 I1: golem-project reaches golem-doc through another package" 1 "$DOC_PLANS/project-doc-through.json" \
  "doc-deps: golem-project depends on golem-doc"
docdeps "root ADR 0498 I1: no library of golem-project in the plan" 2 "$DOC_PLANS/no-project.json"
docdeps "a package missing from the plan" 2 "$DOC_PLANS/no-numerals.json"
docdeps "no such file" 2 "$WORK/no-such-plan.json"
printf 'not json\n' >"$WORK/bad.json"
docdeps "not JSON" 2 "$WORK/bad.json"
: >"$WORK/in"
run doc_deps
expect "doc-deps: no argument" 2

# ---------------------------------------------------------------- negated-classes.sh
# (root ADR 0856 I10): peg-hs reads [^x] as the character ^ or x

NC=$WORK/negated.hpeg
: >"$WORK/in"
printf '%s\n' "%%library Kinds" "# no [^x] here" "A <- '[^' / \"[^\" / [a^] / [\\^] / (![x] .) / \\[^" "Fl<p> <- t:\$p { Float' t }" >"$NC"
run sh "$HERE/negated-classes.sh" "$NC"
expect "root ADR 0856 I10: a literal, a comment, an escape and a class with ^ after its start pass" 0 ""
for c in 'A <- [^"]' "A <- '\"' [^x]* '\"'" "Ch' <- Float' [^x]" 'A <- [a] [^\]]'; do
  printf '%s\n' "$c" >"$NC"
  run sh "$HERE/negated-classes.sh" "$NC"
  if [ "$CODE" = 1 ] && grep -qF "$NC:1: $c" "$WORK/err"; then ok; else ng "root ADR 0856 I10: $c fails, with its place (exit code $CODE)"; fi
done
run sh "$HERE/negated-classes.sh" "$HERE"/../../modules/golem-highlight/grammar/*.hpeg
expect "root ADR 0856 I10: no grammar of golem-highlight has a negated class" 0 ""
# gen-parser.sh stops before peg-hs runs
GP=$WORK/gen-parser
mkdir -p "$GP/scripts/ci" "$GP/modules/golem-highlight/grammar"
cp "$HERE/../gen-parser.sh" "$GP/scripts/"
cp "$HERE/negated-classes.sh" "$GP/scripts/ci/"
printf 'A <- [^x]\n' >"$GP/modules/golem-highlight/grammar/Bad.hpeg"
run env CABAL=false sh "$GP/scripts/gen-parser.sh"
if [ "$CODE" = 1 ] && grep -q 'Bad.hpeg:1' "$WORK/err"; then ok; else ng "root ADR 0856 I10: gen-parser.sh writes no parser of a grammar with a negated class"; fi

# ---------------------------------------------------------------- highlight-size.sh
# (root ADR 0856 A7)

HS=$WORK/highlight-size
mkdir -p "$HS/build/x/golem-highlight-0.1.0/build" "$HS/empty/build"
: >"$HS/build/x/golem-highlight-0.1.0/build/libHSgolem-highlight-0.1.0-inplace.a"
printf '#!/bin/sh\nprintf "   text\\t   data\\t    bss\\t    dec\\t    hex\\tfilename\\n1000000\\t200000\\t34567\\t1234567\\t12d687\\ta.o\\n1\\t1\\t1\\t2000000\\t3\\tb.o\\n"\n' >"$HS/size"
chmod +x "$HS/size"
run env SIZE="$HS/size" sh "$HERE/highlight-size.sh" "$HS"
expect "root ADR 0856 A7: the sum of dec over the objects, in MB" 0 3.23
run sh "$HERE/highlight-size.sh" "$HS/empty"
expect "root ADR 0856 A7: no library fails" 1 ""

# ---------------------------------------------------------------- color-deps.sh
# The plan must contain exactly one local golem-color library, with base alone
# as its direct dependency (root ADR 0474 I6).
cat >"$WORK/color-plan.json" <<'EOF'
{"install-plan":[
  {"id":"base-4.20","pkg-name":"base","style":"global","component-name":"lib","depends":[]},
  {"id":"golem-pdf-0.1.0-inplace","pkg-name":"golem-pdf","style":"local","component-name":"lib","depends":["base-4.20"]},
  {"id":"golem-color-0.1.0-inplace","pkg-name":"golem-color","style":"local","component-name":"lib","depends":["base-4.20"]},
  {"id":"golem-color-test","pkg-name":"golem-color","style":"local","component-name":"test:golem-color-test","depends":["base-4.20","golem-color-0.1.0-inplace"]}
]}
EOF
: >"$WORK/in"
run sh "$HERE/color-deps.sh" "$WORK/color-plan.json"
expect "root ADR 0474 I6: base-only golem-color library" 0 ""
jq '(."install-plan"[] | select(.id == "golem-color-0.1.0-inplace") | .depends) += ["golem-pdf-0.1.0-inplace"]' "$WORK/color-plan.json" >"$WORK/color-reverse.json"
run sh "$HERE/color-deps.sh" "$WORK/color-reverse.json"
expect "root ADR 0474 I6: reverse output dependency fails" 1 ""
jq '."install-plan" |= map(select(.id != "golem-color-0.1.0-inplace"))' "$WORK/color-plan.json" >"$WORK/color-missing.json"
run sh "$HERE/color-deps.sh" "$WORK/color-missing.json"
expect "root ADR 0474 I6: missing library fails" 1 ""
jq '."install-plan" += [( ."install-plan"[] | select(.id == "golem-color-0.1.0-inplace"))]' "$WORK/color-plan.json" >"$WORK/color-duplicate.json"
run sh "$HERE/color-deps.sh" "$WORK/color-duplicate.json"
expect "root ADR 0474 I6: duplicate library fails" 1 ""

# ---------------------------------------------------------------- wasm-freeze.sh
# (docs/adr/0199 section 6, docs/adr/0202 section 2)

WF_DATA=$HERE/testdata/wasm-freeze
: >"$WORK/in"
run sh "$HERE/wasm-freeze.sh" "$WF_DATA/native.freeze" "$WF_DATA/wasm.freeze"
expect "wasm-freeze: the packages of both files have the same versions; cborg and the boot packages are not compared" 0
run sh "$HERE/wasm-freeze.sh" "$WF_DATA/native.freeze" "$WF_DATA/wasm-other-zlib-clib.freeze"
expect "wasm-freeze: another version of a package of both files fails" 1
if grep -qF "zlib-clib: 1.3.2 (native), 1.3.1 (wasm)" "$WORK/err"; then ok; else ng "wasm-freeze: names the package and both versions"; fi
# a boot package written in the wasm freeze is compared like the others:
# the boot packages stay out of cabal.project.wasm.freeze
run sh "$HERE/wasm-freeze.sh" "$WF_DATA/native.freeze" "$WF_DATA/wasm-with-time.freeze"
expect "wasm-freeze: time of the wasm GHC written in the wasm freeze fails" 1
run sh "$HERE/wasm-freeze.sh" "$WF_DATA/native.freeze" "$WORK/in"
expect "wasm-freeze: a wasm freeze without versions fails" 1
run sh "$HERE/wasm-freeze.sh"
expect "wasm-freeze: cabal.project.wasm.freeze has the versions of cabal.project.freeze" 0
# (docs/adr/0293 section 1): the project of the test suites on wasm32
# takes cabal.project.wasm and its freeze, which cabal does not read for
# a project file of another name
printf 'import: cabal.project.wasm\n\ntests: True\n' >"$WORK/wasm-tests.project"
run sh "$HERE/wasm-freeze.sh" "$WF_DATA/native.freeze" "$WF_DATA/wasm.freeze" "$WORK/wasm-tests.project"
expect "wasm-freeze: a project of the tests that does not import cabal.project.wasm.freeze fails" 1
printf 'import: cabal.project.wasm\nimport: cabal.project.wasm.freeze\n\ntests: True\n' >"$WORK/wasm-tests.project"
run sh "$HERE/wasm-freeze.sh" "$WF_DATA/native.freeze" "$WF_DATA/wasm.freeze" "$WORK/wasm-tests.project"
expect "wasm-freeze: a project of the tests that imports cabal.project.wasm and its freeze passes" 0

# ---------------------------------------------------------------- wasm/compare.sh --check
# (docs/adr/0199 section 7)

WC_DATA=$HERE/testdata/wasm-compare
run sh "$HERE/../wasm/compare.sh" --check "$WC_DATA/native.txt" "$WC_DATA/native.txt"
expect "compare.sh --check: the same lists pass" 0
run sh "$HERE/../wasm/compare.sh" --check "$WC_DATA/native.txt" "$WC_DATA/changed-pdf.txt"
expect "compare.sh --check: a list with another SHA-256 of a PDF fails" 1
if grep -qF "kanikosen/pdf" "$WORK/out"; then ok; else ng "compare.sh --check: shows the line that differs"; fi
run sh "$HERE/../wasm/compare.sh" --check "$WC_DATA/native.txt"
expect "compare.sh --check: one list is a usage error" 2
run sh "$HERE/../wasm/compare.sh"
expect "compare.sh: no argument is a usage error" 2

# ---------------------------------------------------------------- wasm/legacy-eh.sh
# (docs/adr/0238 section 2, I1): small modules written as bytes. Each has
# one function of type [] -> []; the module with throw has one tag of it.
#   none     nop only
#   try      try catch_all end (the legacy exception handling)
#   exnref   block (result exnref) try_table (catch_all_ref 0) end
#            unreachable end throw_ref (the standard exception handling)
#   throw    throw 0 (in both forms)
#   broken   a header and a byte that is no section

R748_LE_AVAIL=0
if command -v node >/dev/null 2>&1 && node --v8-options 2>/dev/null | grep -q -- '--experimental-wasm-legacy-eh '; then R748_LE_AVAIL=1; fi
case "$(script_scope_action linux-tool "$R748_LE_AVAIL")" in
run)
  LE=$WORK/legacy-eh
  mkdir -p "$LE"
  le_head='\000asm\001\000\000\000\001\004\001\140\000\000\003\002\001\000'
  printf "$le_head"'\012\004\001\002\000\013' >"$LE/none.wasm"
  printf "$le_head"'\012\010\001\006\000\006\100\031\013\013' >"$LE/try.wasm"
  printf "$le_head"'\012\017\001\015\000\002\151\037\100\001\003\000\013\000\013\012\013' >"$LE/exnref.wasm"
  printf "$le_head"'\015\003\001\000\000\012\006\001\004\000\010\000\013' >"$LE/throw.wasm"
  printf '\000asm\001\000\000\000\377' >"$LE/broken.wasm"
  run sh "$HERE/../wasm/legacy-eh.sh" "$LE/none.wasm"
  expect "legacy-eh: a module without exception handling passes (I1)" 0
  run sh "$HERE/../wasm/legacy-eh.sh" "$LE/try.wasm"
  expect "legacy-eh: a module with one try fails (I1)" 1
  if grep -qF 'legacy exception handling' "$WORK/err"; then ok; else ng "legacy-eh: says that the module has the legacy exception handling (I1)"; fi
  run sh "$HERE/../wasm/legacy-eh.sh" "$LE/exnref.wasm"
  expect "legacy-eh: a module with try_table and throw_ref only passes (I1)" 0
  run sh "$HERE/../wasm/legacy-eh.sh" "$LE/throw.wasm"
  expect "legacy-eh: a module with throw only passes (I1)" 0
  run sh "$HERE/../wasm/legacy-eh.sh" "$LE/broken.wasm"
  expect "legacy-eh: bytes that the default Node does not validate are another error (I1)" 2
  run sh "$HERE/../wasm/legacy-eh.sh" "$LE/nonexistent.wasm"
  expect "legacy-eh: a file that cannot be read is another error (I1)" 2
  ;;
skip)
  skip 7 "legacy-eh: no node with --experimental-wasm-legacy-eh"
  ;;
fail)
  ng "legacy-eh: no node with --experimental-wasm-legacy-eh"
  ;;
omit) ;;
esac
run sh "$HERE/../wasm/legacy-eh.sh"
expect "legacy-eh: no argument is a usage error" 2
run sh "$HERE/../wasm/legacy-eh.sh" a.wasm b.wasm
expect "legacy-eh: two arguments are a usage error" 2

# ---------------------------------------------------------------- wasm/lacks-profile.sh
# (root ADR 0829 A5): a module with the header of a profile inside, one
# without its last byte, and files that cannot be compared

if command -v node >/dev/null 2>&1; then LP_AVAIL=1; else LP_AVAIL=0; fi
case "$(script_scope_action linux-tool "$LP_AVAIL")" in
run)
  LP=$WORK/lacks-profile
  mkdir -p "$LP"
  # the 128 bytes of a header
  awk 'BEGIN { for (i = 0; i < 128; i++) printf "%c", 65 + i % 26 }' >"$LP/header"
  { cat "$LP/header"; printf 'the tags'; } >"$LP/a.icc"
  { printf '\000asm\001\000\000\000abc'; cat "$LP/a.icc"; printf 'def'; } >"$LP/has.wasm"
  { printf '\000asm\001\000\000\000abc'; head -c 127 "$LP/header"; printf 'defghijk'; } >"$LP/lacks.wasm"
  run sh "$HERE/../wasm/lacks-profile.sh" "$LP/lacks.wasm" "$LP/a.icc"
  expect "root ADR 0829 A5: lacks-profile: a module without the header passes" 0
  run sh "$HERE/../wasm/lacks-profile.sh" "$LP/has.wasm" "$LP/a.icc"
  expect "root ADR 0829 A5: lacks-profile: a module with the header fails" 1
  if grep -qF "has the ICC profile $LP/a.icc" "$WORK/err"; then ok; else ng "root ADR 0829 A5: lacks-profile: the profile is named"; fi
  head -c 127 "$LP/header" >"$LP/short.icc"
  run sh "$HERE/../wasm/lacks-profile.sh" "$LP/lacks.wasm" "$LP/short.icc"
  expect "root ADR 0829 A5: lacks-profile: a profile shorter than a header is another error" 2
  run sh "$HERE/../wasm/lacks-profile.sh" "$LP/nonexistent.wasm" "$LP/a.icc"
  expect "root ADR 0829 A5: lacks-profile: a file that cannot be read is another error" 2
  ;;
skip)
  skip 5 "lacks-profile: no node"
  ;;
fail)
  ng "lacks-profile: no node"
  ;;
omit) ;;
esac
run sh "$HERE/../wasm/lacks-profile.sh" a.wasm
expect "root ADR 0829 A5: lacks-profile: one argument is a usage error" 2

# ---------------------------------------------------------------- wasm-cache.sh
# (docs/adr/0219, docs/adr/0427): why the toolchain cache of the wasm job missed, from
# the hit and whether the toolchain and the project are those of main

wasm_cache() { sh "$HERE/wasm-cache.sh" "$@"; }
: >"$WORK/in"
for t in true false; do
  for p in true false; do
    run wasm_cache true "$t" "$p"
    expect "wasm-cache: a hit (toolchain the same: $t, project the same: $p)" 0 "wasm-cache: the toolchain cache was restored"
  done
done
run wasm_cache false false true
expect "wasm-cache: the toolchain changed" 0 "wasm-cache: missed, as scripts/fetch-ghc-wasm.sh differs from main (the toolchain changed)"
run wasm_cache false false false
expect "wasm-cache: the toolchain and the project changed" 0 "wasm-cache: missed, as scripts/fetch-ghc-wasm.sh differs from main (the toolchain changed)"
run wasm_cache false true false
expect "wasm-cache: the project changed" 0 "wasm-cache: missed, as the project or its freeze differs from main"
run wasm_cache false true true
expect "root ADR 0427 I6: wasm-cache: evicted, a notice and no warning" 0 "::notice::wasm-cache: missed, though the toolchain, the project and its freeze are those of main: the cache was evicted (docs/adr/0219)"
run wasm_cache false
expect "wasm-cache: too few arguments" 2
run wasm_cache yes true true
expect "wasm-cache: not true nor false" 2


# ---------------------------------------------------------------- stale-dist-caches.sh
# (docs/adr/0228): the IDs of the dist- caches of main to delete, from the
# list of gh cache list and the prefixes of the three families of the
# current keys (the keys without the commit hash)

stale() { sh "$HERE/stale-dist-caches.sh" "$@"; }
X64=dist-Linux-X64-ghc-9.10.3-aaaa-bbbb-
ARM=dist-Linux-ARM64-ghc-9.10.3-aaaa-bbbb-
WASM=dist-wasm-cccc-dddd-
# cache_rows ID DATE KEY [ID DATE KEY ...]: the list, one cache a line
cache_rows() {
  while [ $# -ge 3 ]; do
    printf '%s\t%s\t%s\n' "$1" "$2" "$3"
    shift 3
  done
}
: >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: an empty list writes nothing" 0 ""
cache_rows 11 2026-11-08T03:00:00Z "${X64}sha1" 12 2026-11-08T03:00:00Z "${ARM}sha1" 13 2026-11-08T03:00:00Z "${WASM}sha1" >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: one cache of each family writes nothing" 0 ""
cache_rows 21 2026-11-08T01:00:00Z "${ARM}sha1" 23 2026-11-08T03:00:00Z "${ARM}sha3" 22 2026-11-08T02:00:00Z "${ARM}sha2" >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: of three caches of a family, the two older are written" 0 "21
22"
cache_rows 32 2026-11-08T03:00:00Z "${WASM}sha1" 31 2026-11-08T03:00:00Z "${WASM}sha2" >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: of two caches made at the same time, the smaller ID is written" 0 "31"
# the times of the API have a fraction of the second of any length:
# .72 is after .7, and a time without a fraction is before one with it
cache_rows 41 2026-11-08T03:22:56.72Z "${X64}sha1" 42 2026-11-08T03:22:56.7Z "${X64}sha2" 43 2026-11-08T03:22:56Z "${X64}sha3" >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: the fractions of the second are compared as numbers" 0 "42
43"
cache_rows 51 2026-11-08T03:00:00Z "${X64}sha1" 52 2026-11-08T04:00:00Z dist-Linux-X64-ghc-9.10.2-aaaa-bbbb-sha2 53 2026-11-08T04:00:00Z dist-wasm-eeee-dddd-sha2 >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: the dist- caches of no family are written, even the newest" 0 "52
53"
cache_rows 61 2026-11-08T01:00:00Z ghc-Linux-X64-9.10.3-x 62 2026-11-08T01:00:00Z cabal-store-Linux-X64-ghc-9.10.3-x 63 2026-11-08T01:00:00Z "x${X64}sha1" 64 2026-11-08T03:00:00Z "${X64}sha2" >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: no key that does not start with dist- is written (I4)" 0 ""
cache_rows 71 2026-11-08T03:00:00Z "${ARM}sha1" 72 2026-11-08T01:00:00Z "${X64}sha1" >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: the prefix of x86-64 does not take the keys of aarch64" 0 ""
cache_rows 81 2026-11-08T01:00:00Z "${X64}sha1" 82 2026-11-08T02:00:00Z "${ARM}sha1" 83 2026-11-08T03:00:00Z "${X64}sha2" 84 2026-11-08T04:00:00Z "${ARM}sha2" >"$WORK/in"
run stale "$X64" "$ARM" "$WASM"
expect "stale-dist-caches: each family keeps its own newest (I3)" 0 "81
82"
# the response of gh cache list --json id,key,createdAt on main on
# 2026-11-08 (testdata), through the --jq of the caches job of ci.yml:
# two caches of each family a commit older than the newest, and a third
# dist-wasm (docs/adr/0078)
SDC_JQ='.[] | [.id, .createdAt, .key] | @tsv'
if job_lines caches | grep -qF -- "--jq '$SDC_JQ'"; then ok; else ng "ci.yml: caches writes the list with the --jq that the test of stale-dist-caches.sh reads"; fi
jq -r "$SDC_JQ" "$HERE/testdata/stale-dist-caches/main.json" >"$WORK/in"
run stale dist-Linux-X64-ghc-9.10.3-7641a7fffe79bb804fb6b4eccd3ed17d09ca861e25a646df9755060fa0b0ca62-e91b163216f435f37015ff67453bb2dff95f296da7a2e104b497e72e3247d12b- \
  dist-Linux-ARM64-ghc-9.10.3-7641a7fffe79bb804fb6b4eccd3ed17d09ca861e25a646df9755060fa0b0ca62-e91b163216f435f37015ff67453bb2dff95f296da7a2e104b497e72e3247d12b- \
  dist-wasm-02dd81e3eb0b193db19d41bed81ccb417e863b5bdfadc16d7cea7831b763eea0-06ccaeeceea4f2a730d1cd5041e88231d24171038588d870df08b367f536a362-
expect "stale-dist-caches: the caches of main of 2026-11-08" 0 "10180575021
10180816659
10180857328
10180865217"
# the input and the arguments are checked
: >"$WORK/in"
run stale
expect "stale-dist-caches: no prefix" 2
run stale ghc-Linux-X64-
expect "stale-dist-caches: a prefix that does not start with dist-" 2
run stale "dist-wasm- x"
expect "stale-dist-caches: a prefix with a space" 2
printf '1\t2026-11-08T03:00:00Z\n' >"$WORK/in"
run stale "$X64"
expect "stale-dist-caches: a line without a key" 1
printf 'x1\t2026-11-08T03:00:00Z\t%ssha1\n' "$X64" >"$WORK/in"
run stale "$X64"
expect "stale-dist-caches: an ID that is not a number" 1
printf '1\tyesterday\t%ssha1\n' "$X64" >"$WORK/in"
run stale "$X64"
expect "stale-dist-caches: a time that is not of the API" 1

# ---------------------------------------------------------------- wasm/compare.sh --deno, --browser
# (docs/adr/0234 section 5): the lists of Deno and of the browsers have the
# form of that of node:wasi, from a fake deno and a fake node

CB=$WORK/compare-hosts
mkdir -p "$CB/bin"
# deno run --allow-read --allow-write RUN.MJS build WASM DIR PDF: a PDF of
# the name of DIR, the warning of Deno and an empty JSON on stderr
cat >"$CB/deno" <<'FAKE'
#!/bin/sh
printf '%%PDF %s\n' "${7##*/}" >"$8"
printf '(node:123) ExperimentalWarning: WASI is an experimental feature and might change at any time\n[]\n' >&2
FAKE
# node RUN-BROWSER.MJS build BROWSER WASM DIR: the SHA-256 of a PDF on
# stdout, an empty JSON on stderr, for safari only; the input missing-font
# fails
cat >"$CB/bin/node" <<'FAKE'
#!/bin/sh
[ "$3" = safari ] || exit 9
case "$5" in
  */missing-font) printf -- '-\n'; printf '[{"severity":"error"}]' >&2; exit 1 ;;
esac
echo bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
printf '[]' >&2
FAKE
chmod +x "$CB/deno" "$CB/bin/node"
cb_sha() { if command -v sha256sum >/dev/null 2>&1; then sha256sum | cut -d' ' -f1; else shasum -a 256 | cut -d' ' -f1; fi; }
: >"$WORK/in"
# the form of the lists: three lines for each of the sixteen inputs
# (the six of int-width, docs/adr/0247 section 7; code-colors, root ADR 0856;
# page-rounds, root ADR 0894)
cb_form() {
  for name in kanikosen determinism pdf complex-vertical complex-horizontal broken-style missing-font broken-cmap \
    int-width int-width-reference int-width-icc int-width-png int-width-png-chunk int-width-printing code-colors page-rounds; do
    grep -Eq "^([0-9a-f]{64}|-)  $name/pdf\$" "$1" && grep -Eq "^[0-9a-f]{64}  $name/diagnostics\$" "$1" && grep -Eq "^exit [0-9]+  $name\$" "$1" || return 1
  done
  [ "$(wc -l <"$1" | tr -d ' ')" = 48 ]
}
run env DENO="$CB/deno" sh "$HERE/../wasm/compare.sh" --deno golem.wasm
cp "$WORK/out" "$CB/deno.txt"
expect "compare.sh --deno: runs every input" 0
if cb_form "$CB/deno.txt"; then ok; else ng "compare.sh --deno: the list has the form of that of node:wasi (docs/adr/0234 I5)"; fi
if grep -qxF "$(printf '%%PDF kanikosen\n' | cb_sha)  kanikosen/pdf" "$CB/deno.txt"; then ok; else ng "compare.sh --deno: the SHA-256 of the PDF that run.mjs wrote"; fi
if grep -qxF "$(printf '[]\n' | cb_sha)  kanikosen/diagnostics" "$CB/deno.txt"; then ok; else ng "compare.sh --deno: the warning of Deno is not in the JSON"; fi
run env PATH="$CB/bin:$PATH" sh "$HERE/../wasm/compare.sh" --browser safari golem.wasm
cp "$WORK/out" "$CB/browser.txt"
expect "compare.sh --browser: runs every input" 0
if cb_form "$CB/browser.txt"; then ok; else ng "compare.sh --browser: the list has the form of that of node:wasi (docs/adr/0234 I5)"; fi
if grep -qxF "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb  kanikosen/pdf" "$CB/browser.txt"; then ok; else ng "compare.sh --browser: the SHA-256 that the page gave, of the browser asked"; fi
if grep -qxF -- "-  missing-font/pdf" "$CB/browser.txt" && grep -qxF "exit 1  missing-font" "$CB/browser.txt"; then ok; else ng "compare.sh --browser: no PDF and the exit code of a build with an error"; fi
# an input that does not end is stopped past COMPARE_TIMEOUT, its exit
# `exit timeout`, the host and its children with it, and the inputs after
# it still run (docs/adr/0247 section 7)
cat >"$CB/deno-hangs" <<'FAKE'
#!/bin/sh
case "$7" in
  */int-width-png-chunk) sleep 300 & echo "$!" >"$HANG_PID"; wait "$!" ;;
esac
printf '%%PDF %s\n' "${7##*/}" >"$8"
printf '[]\n' >&2
FAKE
chmod +x "$CB/deno-hangs"
# the children of the host are checked by the PID the fake host wrote, not
# by name over the machine; where pgrep -P cannot list a child of this
# shell, compare.sh cannot stop them either and the check is skipped
# (docs/adr/0303 sections 2 and 3)
sleep 30 &
probe=$!
if pgrep -P "$$" 2>/dev/null | grep -qxF "$probe"; then lists_children=1; else lists_children=0; fi
kill "$probe" 2>/dev/null || :
wait "$probe" 2>/dev/null || :
rm -f "$CB/hang.pid"
s0=$(date +%s)
run env DENO="$CB/deno-hangs" HANG_PID="$CB/hang.pid" COMPARE_TIMEOUT=2 sh "$HERE/../wasm/compare.sh" --deno golem.wasm
s1=$(date +%s)
cp "$WORK/out" "$CB/hangs.txt"
expect "compare.sh: an input past COMPARE_TIMEOUT does not fail the list (I1)" 0
if grep -qxF "exit timeout  int-width-png-chunk" "$CB/hangs.txt" && grep -qxF "exit 0  int-width-printing" "$CB/hangs.txt"; then ok; else ng "compare.sh: exit timeout for the input stopped, and the next input runs (I1)"; fi
if grep -qF "int-width-png-chunk: stopped after 2 s" "$WORK/err"; then ok; else ng "compare.sh: says which input it stopped (I1)"; fi
if [ $((s1 - s0)) -lt 60 ]; then ok; else ng "compare.sh: the input is stopped near COMPARE_TIMEOUT, not after the sleep of the host (I1)"; fi
if [ ! -s "$CB/hang.pid" ]; then
  ng "compare.sh: the fake host wrote the PID of its child (docs/adr/0303 I4)"
elif [ "$lists_children" = 0 ]; then
  skip 1 "compare.sh: the children of the host (pgrep -P cannot list processes)"
elif kill -0 "$(cat "$CB/hang.pid")" 2>/dev/null; then
  ng "compare.sh: the children of the host stopped are stopped too (I1, docs/adr/0303 I5)"
else ok; fi
kill_hang
# browser.yml gives its jobs that compare a COMPARE_TIMEOUT of fewer seconds
# than their timeout-minutes, so that an input that does not end is in the
# list as `exit timeout` before the job is cancelled (docs/adr/0247 section 7)
BROWSER_YML=$HERE/../../.github/workflows/browser.yml
for j in chromium safari; do
  ct=$(job_of "$BROWSER_YML" "$j" | sed -n 's/^      COMPARE_TIMEOUT: *//p')
  tm=$(job_of "$BROWSER_YML" "$j" | sed -n 's/^    timeout-minutes: *//p')
  if [ -n "$ct" ] && [ -n "$tm" ] && [ "$ct" -lt $((tm * 60)) ]; then ok; else ng "browser.yml: the $j job sets COMPARE_TIMEOUT below its timeout-minutes (docs/adr/0247 I1)"; fi
done
run sh "$HERE/../wasm/compare.sh" --browser firefox golem.wasm
expect "compare.sh --browser: a browser that is not chromium nor safari is a usage error" 2
run sh "$HERE/../wasm/compare.sh" --browser chromium
expect "compare.sh --browser: without WASM is a usage error" 2
run sh "$HERE/../wasm/compare.sh" --deno
expect "compare.sh --deno: without WASM is a usage error" 2

# ---------------------------------------------------------------- wasm/compare.sh --wasmtime, broken-cmap
# (docs/adr/0238 sections 3 and 4): a fake root with compare.sh, the
# fixtures of the repository and a fake run-wasmtime.sh, whose PDF is the
# two bytes of Noto Serif JP at 30205 in hex; and a fake root whose Noto
# Serif JP is not the font that broken-cmap breaks

CW=$WORK/compare-wasmtime
mkdir -p "$CW/root/scripts/wasm"
cp "$HERE/../wasm/compare.sh" "$CW/root/scripts/wasm/compare.sh"
cp -R "$HERE/../determinism" "$CW/root/scripts/determinism"
ln -s "$HERE/../../modules" "$CW/root/modules"
ln -s "$HERE/../../examples" "$CW/root/examples"
ln -s "$HERE/../../samples" "$CW/root/samples"
cat >"$CW/root/scripts/wasm/run-wasmtime.sh" <<FAKE
#!/bin/sh
case "\$1" in
  compile) echo "compile \$2" >>"$CW/calls"; mkdir -p "\$3" && : >"\$3/golem.cwasm" ;;
  build)
    [ -f "\$2/golem.cwasm" ] || exit 9
    f=\$3/fonts/NotoSerifJP-Regular.otf
    if [ -f "\$f" ]; then od -An -tx1 -j30205 -N2 "\$f" | tr -d ' \n' >"\$4"; else rm -f "\$4"; fi
    printf '[]' >&2 ;;
  *) exit 9 ;;
esac
FAKE
run sh "$CW/root/scripts/wasm/compare.sh" --wasmtime golem.wasm
cp "$WORK/out" "$CW/list.txt"
expect "compare.sh --wasmtime: runs every input" 0
if cb_form "$CW/list.txt"; then ok; else ng "compare.sh --wasmtime: the list has the form of that of node:wasi (docs/adr/0234 I5, docs/adr/0238 I2)"; fi
if [ "$(cat "$CW/calls")" = "compile golem.wasm" ]; then ok; else ng "compare.sh --wasmtime: golem.wasm is compiled once"; fi
if grep -qxF "$(printf '0001' | cb_sha)  kanikosen/pdf" "$CW/list.txt" && grep -qxF "$(printf 'ffff' | cb_sha)  broken-cmap/pdf" "$CW/list.txt"; then ok; else ng "compare.sh: broken-cmap is kanikosen with FF FF at 30205 of Noto Serif JP (docs/adr/0238 I2, I3)"; fi
if grep -qxF -- "-  missing-font/pdf" "$CW/list.txt"; then ok; else ng "compare.sh --wasmtime: no PDF"; fi
run sh "$HERE/../wasm/compare.sh" --wasmtime
expect "compare.sh --wasmtime: without WASM is a usage error" 2
run sh "$HERE/../wasm/compare.sh" --wasmtime a.wasm b.wasm
expect "compare.sh --wasmtime: two modules are a usage error" 2
CS=$WORK/compare-sha
mkdir -p "$CS/scripts/wasm" "$CS/samples/kanikosen/fonts"
cp "$HERE/../wasm/compare.sh" "$CS/scripts/wasm/compare.sh"
printf 'not the font\n' >"$CS/samples/kanikosen/fonts/NotoSerifJP-Regular.otf"
run sh "$CS/scripts/wasm/compare.sh" --native /nonexistent/golem
expect "compare.sh: another Noto Serif JP than the one broken-cmap breaks fails" 1
if grep -qF 'SHA-256' "$WORK/err"; then ok; else ng "compare.sh: says that the SHA-256 of the font differs"; fi

# ---------------------------------------------------------------- wasm/tasty-results.sh, run-suite.sh, check-skips.sh
# (docs/adr/0293 sections 4 and 5): the results of a tasty log; a suite
# against the list of the tests known to fail on wasm32, with a fake
# suite; the SKIPs of wasm32 against the native ones

WT=$WORK/wasm-tests
mkdir -p "$WT"
# P2, P3, P4 of docs/adr/0307: a minimal WASI module exits with 0 or 7,
# or traps. Record the directories made by run-tests.mjs before it removes
# them, so that the two distinct names and their removal can both be checked.
R748_WT_AVAIL=0
if command -v node >/dev/null 2>&1; then R748_WT_AVAIL=1; fi
case "$(script_scope_action linux-tool "$R748_WT_AVAIL")" in
run)
make_wasi_modules() {
node - "$WT" <<'NODE'
const fs = require('node:fs');
const dir = process.argv[2];
const str = s => [s.length, ...Buffer.from(s)];
const sec = (id, body) => [id, body.length, ...body];
const imp = [1, ...str('wasi_snapshot_preview1'), ...str('proc_exit'), 0, 0];
const prefix = [0, 0x61, 0x73, 0x6d, 1, 0, 0, 0,
  ...sec(1, [2, 0x60, 1, 0x7f, 0, 0x60, 0, 0]),
  ...sec(2, imp), ...sec(3, [1, 1]), ...sec(5, [1, 0, 1]),
  ...sec(7, [2, ...str('memory'), 2, 0, ...str('_start'), 0, 1])];
for (const code of [0, 7]) {
  const body = [1, 6, 0, 0x41, code, 0x10, 0, 0x0b];
  fs.writeFileSync(`${dir}/exit${code}.wasm`, Buffer.from([...prefix, ...sec(10, body)]));
}
fs.writeFileSync(`${dir}/trap.wasm`, Buffer.from([...prefix, ...sec(10, [1, 3, 0, 0, 0x0b])]));
NODE
}
fixture 'the WASI modules for P2, P3 and P4' make_wasi_modules
cat >"$WT/record-temp.mjs" <<'NODE'
import fs from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';
const mkdtempSync = fs.mkdtempSync;
fs.mkdtempSync = (...args) => {
  const dir = mkdtempSync(...args);
  fs.appendFileSync(process.env.GOLEM_0307_TEMP_RECORD, `${dir}\n`);
  return dir;
};
syncBuiltinESMExports();
NODE
mkdir "$WT/temp"
: >"$WT/record"
for code in 0 7; do
  run env TMPDIR="$WT/temp" GOLEM_0307_TEMP_RECORD="$WT/record" node --no-warnings --import "$WT/record-temp.mjs" "$HERE/../wasm/run-tests.mjs" "$WT/exit$code.wasm" golem-layout
  expect "run-tests: proc_exit($code) keeps exit code (P4)" "$code"
done
run env TMPDIR="$WT/temp" GOLEM_0307_TEMP_RECORD="$WT/record" node --no-warnings --import "$WT/record-temp.mjs" "$HERE/../wasm/run-tests.mjs" "$WT/trap.wasm" golem-layout
if [ "$CODE" != 0 ]; then ok; else ng "run-tests: a trap has a nonzero exit code (P3)"; fi
if [ "$(wc -l <"$WT/record" | tr -d ' ')" = 3 ] &&
  [ "$(LC_ALL=C sort -u "$WT/record" | wc -l | tr -d ' ')" = 3 ]; then ok; else
  ng "run-tests: each execution creates a distinct temporary directory (P2)"
fi
if [ "$(wc -l <"$WT/record" | tr -d ' ')" = 3 ] &&
  [ -z "$(ls -A "$WT/temp")" ] &&
  (while IFS= read -r dir; do [ ! -e "$dir" ] || exit 1; done <"$WT/record"); then ok; else
  ng "run-tests: temporary directories are removed after exits and traps (P3)"
fi
  ;;
skip)
  skip 5 'run-tests: P2, P3 and P4 (no node)'
  ;;
fail)
  ng 'run-tests: P2, P3 and P4 (no node)'
  ;;
omit) ;;
esac
cat >"$WT/tasty.log" <<'LOG'
suite
  group one
    a test:                OK (0.01s)
    with: a colon:         FAIL (0.02s)
      test/Main.hs:10:
      expected: 1
       but got: 2
      Use -p '/with: a colon/' to rerun this test only.
    nested
      deep:                SKIP
        qpdf is not installed; GOLEM_REQUIRE_EXTERNAL_TOOLS=1 makes this a failure
  last:                    OK

1 out of 4 tests failed (0.03s)
2 tests skipped: qpdf is not installed (GOLEM_REQUIRE_EXTERNAL_TOOLS=1 makes them failures)
LOG
run sh "$HERE/../wasm/tasty-results.sh" "$WT/tasty.log"
expect "tasty-results: each test, its result and its full name, the description of a failure left out" 0 "OK	suite.group one.a test
FAIL	suite.group one.with: a colon
SKIP	suite.group one.nested.deep
OK	suite.last"
# the fake suite: g.a passes, g.b is a SKIP, g.c fails (passes with
# FAKE_C=OK); -p with $0 == "NAME" runs NAME alone, -p !(...) leaves the
# names in it out
cat >"$WT/fake.sh" <<'FAKE'
shift 2
[ "$1" = --color ] && [ "$2" = never ] || exit 9
shift 2
pattern=
if [ "${1:-}" = -p ]; then pattern=$2; fi
names=$(printf '%s' "$pattern" | grep -o '"[^"]*"' | tr -d '"')
echo g
code=0
for t in a b c; do
  case "$pattern" in
    "!("*) if printf '%s\n' "$names" | grep -qx "g.$t"; then continue; fi ;;
    "") ;;
    *) printf '%s\n' "$names" | grep -qx "g.$t" || continue ;;
  esac
  case $t in
    a) echo "  a: OK" ;;
    b) echo "  b: SKIP" ;;
    c) if [ "${FAKE_C:-FAIL}" = OK ]; then echo "  c: OK"; else echo "  c: FAIL"; code=1; fi ;;
  esac
done
exit $code
FAKE
printf 'suite\ttest\treason\tclass\n' >"$WT/none.tsv"
printf 'suite\ttest\treason\tclass\nfake-test\tg.c\tthe width of Int\tproduct\nother-test\tg.a\tanother suite\ttest\n' >"$WT/listed.tsv"
printf 'suite\ttest\treason\tclass\nfake-test\tg.c\tthe width of Int\tproduct\nfake-test\tg.zz\tno such test\ttest\n' >"$WT/stale.tsv"
run env RUN="sh $WT/fake.sh" FAILURES="$WT/listed.tsv" sh "$HERE/../wasm/run-suite.sh" golem-fake:test:fake-test fake.wasm "$WT/out"
if [ "$CODE" = 0 ] && [ "$(cut -f1,3- "$WORK/out")" = "fake-test	0	1	0	1" ] && [ "$(cat "$WT/out/fake-test.skipped")" = g.b ]; then ok; else
  ng "A2 A3 run-suite: the listed test left out passes the others, and fails alone"
fi
run env RUN="sh $WT/fake.sh" FAILURES="$WT/none.tsv" sh "$HERE/../wasm/run-suite.sh" golem-fake:test:fake-test fake.wasm "$WT/out"
if [ "$CODE" = 1 ] && grep -qx 'A2 fake-test: failed: g.c' "$WORK/err"; then ok; else ng "A2 run-suite: a test that fails and is not listed fails the suite"; fi
run env RUN="sh $WT/fake.sh" FAILURES="$WT/listed.tsv" FAKE_C=OK sh "$HERE/../wasm/run-suite.sh" golem-fake:test:fake-test fake.wasm "$WT/out"
if [ "$CODE" = 1 ] && grep -qx 'A3 fake-test: listed, but passes or is not a test of the suite: g.c' "$WORK/err"; then ok; else ng "A3 run-suite: a listed test that passes fails the suite"; fi
run env RUN="sh $WT/fake.sh" FAILURES="$WT/stale.tsv" sh "$HERE/../wasm/run-suite.sh" golem-fake:test:fake-test fake.wasm "$WT/out"
if [ "$CODE" = 1 ] && grep -qx 'A3 fake-test: listed, but passes or is not a test of the suite: g.zz' "$WORK/err" && ! grep -q 'g\.c' "$WORK/err"; then ok; else ng "A3 run-suite: a listed test the suite does not have fails the suite"; fi
run sh "$HERE/../wasm/run-suite.sh" golem-fake fake.wasm "$WT/out"
expect "run-suite: a target without :test: is a usage error" 2
# A pattern of 65536 bytes starts the suite, while 65537 bytes does not
# start even the A3 checks (docs/adr/0307 P5).
cat >"$WT/pattern-fake.sh" <<'FAKE'
echo called >>"$GOLEM_0307_CALLS"
case ${6-} in
  '!'\(* ) echo g; echo '  a: OK'; exit 0 ;;
  *) exit 1 ;;
esac
FAKE
base=$(printf '!($0 == "")' | wc -c | tr -d ' ')
for limit in 65536 65537; do
  name=$(awk -v n="$((limit - base))" 'BEGIN { for (i = 0; i < n; i++) printf "a" }')
  printf 'suite\ttest\treason\tclass\nfake-test\t%s\twidth\ttest\n' "$name" >"$WT/pattern.tsv"
  : >"$WT/calls"
  run env RUN="sh $WT/pattern-fake.sh" GOLEM_0307_CALLS="$WT/calls" FAILURES="$WT/pattern.tsv" sh "$HERE/../wasm/run-suite.sh" golem-fake:test:fake-test fake.wasm "$WT/out"
  if [ "$limit" = 65536 ] && [ -s "$WT/calls" ]; then ok; elif [ "$limit" = 65537 ] && [ "$CODE" = 1 ] && [ ! -s "$WT/calls" ] && grep -q "A2 fake-test: the pattern of 65537 bytes is over 65536" "$WORK/err"; then ok; else
    ng "run-suite: pattern of $limit bytes follows the limit (P5)"
  fi
done
# check-skips.sh
mkdir -p "$WT/native" "$WT/wasm"
printf 'OK\tg.a\nSKIP\tg.b\nOK\tg.c\n' >"$WT/native/fake-test.results"
printf 'OK\tg.a\nSKIP\tg.b\n' >"$WT/wasm/fake-test.results"
printf 'suite\ttest\treason\tclass\nfake-test\tg.c\tthe width of Int\tproduct\n' >"$WT/one.tsv"
run env FAILURES="$WT/one.tsv" sh "$HERE/../wasm/check-skips.sh" "$WT/native" "$WT/wasm"
expect "A3 A4 check-skips: the SKIPs of wasm32 are native SKIPs, and the listed test passes natively" 0
printf 'OK\tg.a\nSKIP\tg.b\nSKIP\tg.c\n' >"$WT/wasm/fake-test.results"
run env FAILURES="$WT/one.tsv" sh "$HERE/../wasm/check-skips.sh" "$WT/native" "$WT/wasm"
if [ "$CODE" = 1 ] && grep -qx 'A4 fake-test: a SKIP on wasm32, not natively: g.c' "$WORK/err"; then ok; else ng "A4 check-skips: a SKIP on wasm32 that is not a native SKIP fails"; fi
printf 'OK\tg.a\nSKIP\tg.b\n' >"$WT/wasm/fake-test.results"
printf 'OK\tg.a\nSKIP\tg.b\nFAIL\tg.c\n' >"$WT/native/fake-test.results"
run env FAILURES="$WT/one.tsv" sh "$HERE/../wasm/check-skips.sh" "$WT/native" "$WT/wasm"
if [ "$CODE" = 1 ] && grep -qx 'A3 fake-test: listed, but does not pass natively: g.c' "$WORK/err"; then ok; else ng "A3 check-skips: a listed test that fails natively fails"; fi
# a listed test of needsTool is a SKIP natively without the tool; a name
# with a backslash is read as it is
printf 'OK\tg.a\nSKIP\tg.b\nOK\tg.\\u{d800}\n' >"$WT/native/fake-test.results"
printf 'suite\ttest\treason\tclass\nfake-test\tg.b\tno PATH\ttest\nfake-test\tg.\\u{d800}\tthe width of Int\tproduct\n' >"$WT/two.tsv"
run env FAILURES="$WT/two.tsv" sh "$HERE/../wasm/check-skips.sh" "$WT/native" "$WT/wasm"
expect "A3 check-skips: a listed test that is a native SKIP, and a name with a backslash, pass natively" 0
# the list itself: a header and four fields, a known suite, product or test
WTF=$HERE/../wasm/test-failures.tsv
if awk -F '\t' 'NR > 1 && $3 ~ /which is not in the preopened root of the repository$/ { exit 1 }' "$WTF"; then ok; else
  ng "test-failures.tsv: no test has only a missing /tmp preopen as its reason (P6)"
fi
if [ "$(head -n 1 "$WTF")" = "$(printf 'suite\ttest\treason\tclass')" ] &&
  awk -F '\t' 'NR > 1 && (NF != 4 || $4 !~ /^(product|test)$/ || $2 == "" || $3 == "") { bad = 1 } END { exit bad }' "$WTF"; then ok; else
  ng "test-failures.tsv: a header, then a suite, a test, a reason and product or test on each line"
fi
sh "$HERE/test-suites.sh" wasm | sed 's/.*://' | LC_ALL=C sort >"$WORK/wasm-suites"
if [ -z "$(awk -F '\t' 'NR > 1 { print $1 }' "$WTF" | LC_ALL=C sort -u | LC_ALL=C comm -23 - "$WORK/wasm-suites")" ]; then ok; else
  ng "test-failures.tsv: every suite is one of test-suites.sh wasm"
fi

# ---------------------------------------------------------------- wasm/run-wasmtime.sh
# (docs/adr/0238 section 4): the arguments

run sh "$HERE/../wasm/run-wasmtime.sh"
expect "run-wasmtime: no argument is a usage error" 2
run sh "$HERE/../wasm/run-wasmtime.sh" compile golem.wasm
expect "run-wasmtime: compile without the folder is a usage error" 2
run sh "$HERE/../wasm/run-wasmtime.sh" build host dir
expect "run-wasmtime: build without the PDF is a usage error" 2
run sh "$HERE/../wasm/run-wasmtime.sh" run a b c
expect "run-wasmtime: an unknown command is a usage error" 2

# (docs/adr/0289 H4): the engine is made with memory64 off, so that the
# linear memory stays within 4 GiB whatever the default of wasmtime
if grep -qF 'wasmtime_config_wasm_memory64_set(config, false)' "$HERE/../wasm/run-wasmtime.c"; then ok; else ng "H4 run-wasmtime.c: engine() turns memory64 off"; fi

# ---------------------------------------------------------------- fetch-chromium.sh, fetch-deno.sh
# (docs/adr/0234 sections 1 and 5): the arguments, and a zip of another
# SHA-256, from a fake curl, is not unpacked

FC=$WORK/fetch-pinned
mkdir -p "$FC/bin"
cat >"$FC/bin/curl" <<'FAKE'
#!/bin/sh
while [ $# -gt 0 ]; do
  case "$1" in -o) printf 'not the pinned zip\n' >"$2"; shift ;; esac
  shift
done
FAKE
chmod +x "$FC/bin/curl"
for f in browser/fetch-chromium.sh wasm/fetch-deno.sh; do
  n=${f##*/}
  run sh "$HERE/../$f" --bogus
  expect "$n: an unknown argument is a usage error" 2
  run sh "$HERE/../$f" --expected
  if [ "$CODE" = 0 ] && grep -Eqx '[0-9.]+ [0-9a-f]{64}' "$WORK/out"; then ok; else ng "$n --expected: the version and the SHA-256"; fi
  R748_FC_AVAIL=0
  if [ "$(uname -s)-$(uname -m)" = Linux-x86_64 ]; then R748_FC_AVAIL=1; fi
  case "$(script_scope_action linux-only "$R748_FC_AVAIL")" in
  run)
    rm -rf "$FC/root"
    mkdir -p "$FC/root/scripts/browser" "$FC/root/scripts/wasm" "$FC/root/scripts/ci"
    cp "$HERE/../$f" "$FC/root/scripts/$f"
    cp "$HERE/fetch-url.sh" "$FC/root/scripts/ci/"
    run env PATH="$FC/bin:$PATH" sh "$FC/root/scripts/$f"
    expect "$n: a zip of another SHA-256 fails" 1
    if grep -qF 'SHA-256 mismatch' "$WORK/err" && [ -z "$(find "$FC/root/third_party" -type f 2>/dev/null)" ]; then ok; else ng "$n: a zip of another SHA-256 is not unpacked nor kept"; fi
    ;;
  skip)
    run sh "$HERE/../$f"
    expect "$n: another platform than x86-64 Linux fails" 1
    skip 2 "$n: the SHA-256 is checked on x86-64 Linux only"
    ;;
  fail)
    ng "$n: the SHA-256 is checked on x86-64 Linux only"
    ;;
  omit)
    run sh "$HERE/../$f"
    expect "$n: another platform than x86-64 Linux fails" 1
    ;;
  esac
done
# the zip is kept in third_party/downloads, and one there of the SHA-256 is
# unpacked without curl (docs/adr/0243): a copy of each script pins the
# SHA-256 of a small zip of the layout of the release
R748_FCZ_AVAIL=0
if [ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] && command -v zip >/dev/null 2>&1; then R748_FCZ_AVAIL=1; fi
case "$(script_scope_action linux-only "$R748_FCZ_AVAIL")" in
run)
  mkdir -p "$FC/src/chromium/chrome-headless-shell-linux64" "$FC/src/deno"
  printf '#!/bin/sh\n' >"$FC/src/chromium/chrome-headless-shell-linux64/chrome-headless-shell"
  DENO_VERSION=$(sed -n 's/^VERSION=//p' "$HERE/../wasm/fetch-deno.sh")
  printf '#!/bin/sh\necho "deno %s (stable, release, x86_64-unknown-linux-gnu)"\n' "$DENO_VERSION" >"$FC/src/deno/deno"
  (cd "$FC/src/chromium" && zip -qr "$FC/chrome-headless-shell-linux64.zip" chrome-headless-shell-linux64)
  (cd "$FC/src/deno" && zip -q "$FC/deno-x86_64-unknown-linux-gnu.zip" deno)
  cat >"$FC/bin/curl" <<'FAKE'
#!/bin/sh
printf '%s\n' "$*" >>"$FC_LOG"
url=
for a in "$@"; do url=$a; done
while [ $# -gt 0 ]; do
  case "$1" in -o) cp "$FC_ZIPS/${url##*/}" "$2" || exit 22; shift ;; esac
  shift
done
FAKE
  for fz in "browser/fetch-chromium.sh chrome-headless-shell-linux64.zip third_party/chromium chrome-headless-shell-linux64/chrome-headless-shell" \
    "wasm/fetch-deno.sh deno-x86_64-unknown-linux-gnu.zip third_party/deno deno"; do
    set -- $fz
    f=$1 z=$2 dest=$3 bin=$3/$4 n=${1##*/}
    rm -rf "$FC/root"
    mkdir -p "$FC/root/scripts/browser" "$FC/root/scripts/wasm" "$FC/root/scripts/ci"
    cp "$HERE/fetch-url.sh" "$FC/root/scripts/ci/"
    sed "s/^SHA256=.*/SHA256=$(fu_sha "$FC/$z")/" "$HERE/../$f" >"$FC/root/scripts/$f"
    : >"$FC/curl.log"
    run env PATH="$FC/bin:$PATH" FC_LOG="$FC/curl.log" FC_ZIPS="$FC" sh "$FC/root/scripts/$f"
    if [ "$CODE" = 0 ] && [ -f "$FC/root/$bin" ] && cmp -s "$FC/$z" "$FC/root/third_party/downloads/$z"; then ok; else ng "$n: the zip is unpacked and kept in third_party/downloads (docs/adr/0243)"; fi
    rm -rf "$FC/root/$dest"
    : >"$FC/curl.log"
    run env PATH="$FC/bin:$PATH" FC_LOG="$FC/curl.log" FC_ZIPS="$FC" sh "$FC/root/scripts/$f"
    if [ "$CODE" = 0 ] && [ -f "$FC/root/$bin" ] && [ ! -s "$FC/curl.log" ]; then ok; else ng "$n: a zip of the SHA-256 in third_party/downloads is unpacked without curl (docs/adr/0243)"; fi
    rm -rf "$FC/root/$dest"
    printf 'other\n' >"$FC/root/third_party/downloads/$z"
    run env PATH="$FC/bin:$PATH" FC_LOG="$FC/curl.log" FC_ZIPS="$FC" sh "$FC/root/scripts/$f"
    if [ "$CODE" = 0 ] && [ -s "$FC/curl.log" ] && cmp -s "$FC/$z" "$FC/root/third_party/downloads/$z"; then ok; else ng "$n: a zip of another SHA-256 in third_party/downloads is fetched again (docs/adr/0243)"; fi
  done
  ;;
skip)
  skip 6 "fetch-chromium, fetch-deno: the archives are of x86-64 Linux, and zip is needed"
  ;;
fail)
  ng "fetch-chromium, fetch-deno: the archives are of x86-64 Linux, and zip is needed"
  ;;
omit) ;;
esac

# ---------------------------------------------------------------- browser/safari-versions.sh
# (docs/adr/0234 section 6, I7): the table of the versions of the safari
# job, from an Info.plist of the fixture and the variables of the runner.
# plutil is of macOS: scripts-macos runs these

R748_SV_AVAIL=0
if [ "$(uname -s)" = Darwin ]; then R748_SV_AVAIL=1; fi
case "$(script_scope_action macos-only "$R748_SV_AVAIL")" in
run)
  SV=$WORK/safari-versions
  mkdir -p "$SV"
  printf '#!/bin/sh\ncase "$1" in -productVersion) echo 15.8.2 ;; -buildVersion) echo 24H232 ;; esac\n' >"$SV/sw_vers"
  chmod +x "$SV/sw_vers"
  sv() { env SW_VERS="$SV/sw_vers" SAFARI_PLIST="$HERE/testdata/safari-versions/Info.plist" ImageOS=macos15 ImageVersion=20261104.0514.1 sh "$HERE/../browser/safari-versions.sh" "$@"; }
  run sv 27.2
  expect "safari-versions: the versions of macOS, the image, Safari and the session (I7)" 0 "| What | Version |
| --- | --- |
| macOS | 15.8.2 |
| macOS build | 24H232 |
| ImageOS | macos15 |
| ImageVersion | 20261104.0514.1 |
| Safari CFBundleShortVersionString | 27.2 |
| Safari CFBundleVersion | 20625.2.8.18.4 |
| WebDriver browserVersion | 27.2 |"
  # the session was not made: the other rows are there (I7)
  run sv ""
  if [ "$CODE" = 0 ] && [ "$(wc -l <"$WORK/out" | tr -d ' ')" = 8 ] && ! grep -q browserVersion "$WORK/out"; then ok; else ng "safari-versions: without browserVersion, the other rows"; fi
  run env SW_VERS=/nonexistent SAFARI_PLIST=/nonexistent ImageOS= ImageVersion= sh "$HERE/../browser/safari-versions.sh"
  if [ "$CODE" = 0 ] && [ "$(grep -c ' - |$' "$WORK/out")" = 6 ]; then ok; else ng "safari-versions: what cannot be read is -, and the table is written"; fi
  ;;
skip)
  skip 3 "safari-versions: plutil is of macOS"
  ;;
fail)
  ng "safari-versions: plutil is of macOS"
  ;;
omit) ;;
esac

# ---------------------------------------------------------------- actions-pins.sh
# every action of the workflows is pinned by the SHA of a commit with the tag
# of its version as a comment (docs/adr/0296); git and gh are stubs that
# answer from scripts/ci/testdata/actions-pins/ and the files below

AP=$WORK/actions-pins
AP_DATA=$HERE/testdata/actions-pins
mkdir -p "$AP/bin" "$AP/tags" "$AP/gh"
: >"$WORK/in"
cp "$AP_DATA"/*.tags "$AP/tags/"
# git ls-remote --tags https://github.com/OWNER/REPO.git: $AP/tags/OWNER_REPO.tags
cat >"$AP/bin/git" <<'STUB'
#!/bin/sh
[ "$1" = ls-remote ] || exit 2
r=${3#https://github.com/}
r=${r%.git}
f=$AP_TAGS/$(printf '%s' "$r" | tr / _).tags
[ -f "$f" ] || { echo "fatal: repository not found" >&2; exit 128; }
cat "$f"
STUB
# gh api -H ... repos/OWNER/REPO/contents/PATH?ref=SHA: the file of that
# argument with /, ? and = turned into _, or a failure (not found)
cat >"$AP/bin/gh" <<'STUB'
#!/bin/sh
for a; do last=$a; done
f=$AP_GH/$(printf '%s' "$last" | tr '/?=' '___')
[ -f "$f" ] || { echo "HTTP 404" >&2; exit 1; }
cat "$f"
STUB
chmod +x "$AP/bin/git" "$AP/bin/gh"
ap() { env PATH="$AP/bin:$PATH" AP_TAGS="$AP/tags" AP_GH="$AP/gh" sh "$HERE/actions-pins.sh" "$@"; }
# action_yml REPO PATH SHA USING [FILE]: the action.yml of the stub
action_yml() {
  printf 'name: x\nruns:\n  using: %s\n  main: index.js\n' "$4" >"$AP/gh/$(printf 'repos/%s/contents/%s%s?ref=%s' "$1" "${2:+$2/}" "${5:-action.yml}" "$3" | tr '/?=' '___')"
}
CO=3d3c42e5aac5ba805825da76410c181273ba90b1     # actions/checkout v7, v7.0.1 (lightweight)
CO0=9c091bb21b7c1c1d1991bb908d89e4e9dddfe3e0    # actions/checkout v7.0.0
HS=0f8e8c99d88aeb3fbfd523f1ef2c6f762d10d64d     # haskell-actions/setup v2.12.1 (annotated)
HSTAG=0f7370ccbc65f22514ec3e094f6601b8d61fbbf7  # the tag object of v2.12.1
FM=1b9df64b784203126500372730b9725c97e4040b     # haskell-actions/run-fourmolu v13 (only majors)
action_yml actions/checkout "" "$CO" node24
action_yml haskell-actions/setup "" "$HS" node24
action_yml haskell-actions/run-fourmolu "" "$FM" node24
# ap_dir NAME: a new directory of workflows, $AP/NAME
ap_dir() { rm -rf "${AP:?}/$1"; mkdir -p "$AP/$1"; }

# check: the form of every uses: line (I1), and the lines that are not (I2)
ap_dir good
cat >"$AP/good/a.yml" <<YML
jobs:
  a:
    steps:
      - uses: actions/checkout@$CO # v7.0.1
      - name: setup
        uses: haskell-actions/setup@$HS # v2.12.1
      - uses: haskell-actions/run-fourmolu@$FM # v13
      - uses: actions/cache/restore@55cc8345863c7cc4c66a329aec7e433d2d1c52a9 # v6.1
      # uses: a comment is not a uses: line
  b:
    uses: ./.github/workflows/ci.yml
YML
cat >"$AP/good/b.yml" <<YML
      - uses: actions/cache/save@55cc8345863c7cc4c66a329aec7e433d2d1c52a9 # v6.1
YML
printf 'not a workflow: uses: x\n' >"$AP/good/c.yaml"
run ap check "$AP/good"
expect "actions-pins check: the pinned forms, ./ and the paths of a repository pass, 6 lines (I1, I3, I4)" 0 "6 uses: lines checked"
for bad in "actions/checkout@v7" "actions/checkout@main" "actions/checkout@3d3c42e" \
  "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b # v7.0.1" \
  "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1a # v7.0.1" \
  "actions/checkout@3D3C42E5AAC5BA805825DA76410C181273BA90B1 # v7.0.1" \
  "actions/checkout@$CO" "actions/checkout@$CO # v7.0.1.2" "actions/checkout@$CO # 7.0.1" \
  "actions/checkout@$CO # v7.0.1 " "actions/checkout@$CO #v7.0.1" "actions/checkout@$CO # v7.0.1 x" \
  "\"actions/checkout@$CO\" # v7.0.1" "docker://alpine:3" "checkout@$CO # v7.0.1"; do
  ap_dir bad
  printf '      - uses: haskell-actions/setup@%s # v2.12.1\n      - uses: %s\n' "$HS" "$bad" >"$AP/bad/w.yml"
  run ap check "$AP/bad"
  if [ "$CODE" = 1 ] && grep -qF "$AP/bad/w.yml:2: " "$WORK/out" && ! grep -qF "w.yml:1:" "$WORK/out" &&
    grep -qxF "2 uses: lines checked" "$WORK/out"; then ok; else ng "actions-pins check: '$bad' fails at FILE:LINE (I2)"; fi
done
# the forms of the line: name: above, a uses: under a step
ap_dir bad
printf '      - name: x\n        uses: actions/checkout@v7\n' >"$AP/bad/w.yml"
run ap check "$AP/bad"
if [ "$CODE" = 1 ] && grep -qF "$AP/bad/w.yml:2: " "$WORK/out"; then ok; else ng "actions-pins check: a uses: under name: is checked (I2)"; fi

# check: the same repository is pinned alike in every file (I3)
for pair in "$CO0 # v7.0.0" "$CO # v7"; do
  ap_dir two
  printf '      - uses: actions/checkout@%s # v7.0.1\n' "$CO" >"$AP/two/a.yml"
  printf 'x: 1\n      - uses: actions/checkout/sub@%s\n' "$pair" >"$AP/two/b.yml"
  run ap check "$AP/two"
  if [ "$CODE" = 1 ] && grep -qF "$AP/two/b.yml:2: actions/checkout is pinned" "$WORK/out"; then ok; else
    ng "actions-pins check: actions/checkout at '$pair' and at $CO # v7.0.1 fails (I3)"
  fi
done

# check: the number of lines, and 0 lines fails (I4)
ap_dir none
printf 'on: push\njobs:\n  a:\n    steps:\n      - run: true\n' >"$AP/none/a.yml"
run ap check "$AP/none"
expect "actions-pins check: no uses: line fails (I4)" 1 "0 uses: lines checked"
ap_dir one
printf '      - uses: ./.github/workflows/ci.yml\n' >"$AP/one/a.yml"
run ap check "$AP/one"
expect "actions-pins check: one uses: line (I4)" 0 "1 uses: lines checked"
run ap check "$AP/nonexistent"
expect "actions-pins check: no directory is an error" 2

# verify: the tag of the comment is the pinned commit, peeled (I5)
ap_dir v
printf '      - uses: actions/checkout@%s # v7.0.1\n      - uses: haskell-actions/setup@%s # v2.12.1\n      - uses: haskell-actions/run-fourmolu@%s # v13\n      - uses: ./.github/workflows/ci.yml\n' "$CO" "$HS" "$FM" >"$AP/v/a.yml"
run ap verify "$AP/v"
expect "actions-pins verify: a lightweight tag, an annotated tag peeled, a major tag (I5)" 0 "4 uses: lines checked"
for case in "haskell-actions/setup@$HSTAG # v2.12.1:the tag object of an annotated tag" \
  "actions/checkout@$CO # v7.0.9:a tag that is not upstream" \
  "actions/checkout@$CO # v7.0.0:a tag of another commit"; do
  ap_dir v
  printf '      - uses: %s\n' "${case%%:*}" >"$AP/v/a.yml"
  run ap verify "$AP/v"
  if [ "$CODE" = 1 ] && [ "$(grep -vc 'uses: lines checked' "$WORK/out")" = 1 ]; then ok; else ng "actions-pins verify: ${case#*:} fails (I5)"; fi
done
# the tag was moved to another commit
cp "$AP/tags/actions_checkout.tags" "$AP/checkout.tags"
sed "s|^$CO	refs/tags/v7.0.1\$|$CO0	refs/tags/v7.0.1|" "$AP/checkout.tags" >"$AP/tags/actions_checkout.tags"
ap_dir v
printf '      - uses: actions/checkout@%s # v7.0.1\n' "$CO" >"$AP/v/a.yml"
run ap verify "$AP/v"
if [ "$CODE" = 1 ] && grep -qF "actions/checkout: v7.0.1 is $CO0 upstream" "$WORK/out"; then ok; else ng "actions-pins verify: a moved tag fails (I5)"; fi
cp "$AP/checkout.tags" "$AP/tags/actions_checkout.tags"
# a repository that is not upstream is an error
ap_dir v
printf '      - uses: nobody/nothing@%s # v1\n' "$CO" >"$AP/v/a.yml"
run ap verify "$AP/v"
expect "actions-pins verify: git ls-remote fails, an error" 2

# latest: the pinned SHA is the commit of the greatest version, and the
# action runs on node 24 or later or is composite (I6)
ap_dir l
printf '      - uses: actions/checkout@%s # v7.0.1\n      - uses: haskell-actions/setup@%s # v2.12.1\n      - uses: haskell-actions/run-fourmolu@%s # v13\n' "$CO" "$HS" "$FM" >"$AP/l/a.yml"
run ap latest "$AP/l"
expect "actions-pins latest: the newest versions, v13 above v9, only majors (I6)" 0 "3 uses: lines checked"
# latest_tags NAME LINE: latest with LINE added to the tags of actions/checkout
latest_tags() {
  { cat "$AP/checkout.tags"; printf '%s\n' "$2"; } >"$AP/tags/actions_checkout.tags"
  run ap latest "$AP/l"
  cp "$AP/checkout.tags" "$AP/tags/actions_checkout.tags"
}
latest_tags patch "$CO0	refs/tags/v7.0.2"
if [ "$CODE" = 1 ] && grep -qF "actions/checkout: the newest is v7.0.2 ($CO0)" "$WORK/out"; then ok; else ng "actions-pins latest: a newer patch fails with its name (I6)"; fi
latest_tags major "$CO0	refs/tags/v8"
if [ "$CODE" = 1 ] && grep -qF "actions/checkout: the newest is v8 " "$WORK/out"; then ok; else ng "actions-pins latest: a newer major fails (I6)"; fi
latest_tags beta "$CO0	refs/tags/v8.0.0-beta.1"
expect "actions-pins latest: a version with a suffix is not newer (I6)" 0 "3 uses: lines checked"
ap_dir l0
printf '      - uses: actions/checkout@%s # v7.0.0\n' "$CO0" >"$AP/l0/a.yml"
action_yml actions/checkout "" "$CO0" node24
run ap latest "$AP/l0"
if [ "$CODE" = 1 ] && grep -qF "the newest is v7.0.1 ($CO), pinned v7.0.0" "$WORK/out"; then ok; else ng "actions-pins latest: an older version fails (I6)"; fi
for u in node26:0 node20:1 composite:0 docker:1 "'node24':0"; do
  action_yml actions/checkout "" "$CO" "${u%%:*}"
  run ap latest "$AP/l"
  expect "actions-pins latest: runs.using ${u%%:*} (I6)" "${u#*:}"
done
# CRLF, as actions/checkout writes its action.yml
printf 'name: x\r\nruns:\r\n  using: node24\r\n  main: index.js\r\n' >"$AP/gh/repos_actions_checkout_contents_action.yml_ref_$CO"
run ap latest "$AP/l"
expect "actions-pins latest: an action.yml with CRLF (I6)" 0 "3 uses: lines checked"
rm -f "$AP/gh/repos_actions_checkout_contents_action.yml_ref_$CO"
action_yml actions/checkout "" "$CO" node24 action.yaml
run ap latest "$AP/l"
expect "actions-pins latest: only action.yaml (I6)" 0 "3 uses: lines checked"
rm -f "$AP/gh/repos_actions_checkout_contents_action.yaml_ref_$CO"
run ap latest "$AP/l"
if [ "$CODE" = 1 ] && grep -qF "runs.using is missing" "$WORK/out"; then ok; else ng "actions-pins latest: no action.yml fails (I6)"; fi
action_yml actions/checkout "" "$CO" node24
# the action of a path is read at its path
ap_dir lp
printf '      - uses: actions/checkout/sub@%s # v7.0.1\n' "$CO" >"$AP/lp/a.yml"
run ap latest "$AP/lp"
if [ "$CODE" = 1 ] && grep -qF "actions/checkout/sub@$CO: runs.using is missing" "$WORK/out"; then ok; else ng "actions-pins latest: the action.yml of a path (I6)"; fi
action_yml actions/checkout sub "$CO" composite
run ap latest "$AP/lp"
expect "actions-pins latest: the action.yml of a path is composite (I6)" 0 "1 uses: lines checked"

# update: rewrites to the newest versions; the result passes check, verify
# and latest, and a second update changes nothing (I7)
ap_dir u
cat >"$AP/u/a.yml" <<YML
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - name: setup
        uses: haskell-actions/setup@v2
      - uses: ./.github/workflows/ci.yml
YML
cat >"$AP/u/b.yml" <<YML
      - uses: haskell-actions/setup@v2
      - uses: haskell-actions/run-fourmolu@v13
      - uses: actions/checkout@$CO0 # v7.0.0
YML
run ap update "$AP/u"
if [ "$CODE" = 0 ] && [ "$(sort "$WORK/out")" = "actions/checkout: v7 -> v7.0.1
haskell-actions/setup: v2 -> v2.12.1" ]; then ok; else ng "actions-pins update: says what it raised (I7)"; fi
if [ "$(cat "$AP/u/a.yml")" = "      - uses: actions/checkout@$CO # v7.0.1
        with:
          persist-credentials: false
      - name: setup
        uses: haskell-actions/setup@$HS # v2.12.1
      - uses: ./.github/workflows/ci.yml" ] && [ "$(cat "$AP/u/b.yml")" = "      - uses: haskell-actions/setup@$HS # v2.12.1
      - uses: haskell-actions/run-fourmolu@$FM # v13
      - uses: actions/checkout@$CO # v7.0.1" ]; then ok; else ng "actions-pins update: the rewritten workflows (I7)"; fi
run ap check "$AP/u"
expect "actions-pins update: the result passes check (I7)" 0 "6 uses: lines checked"
run ap verify "$AP/u"
expect "actions-pins update: the result passes verify (I7)" 0 "6 uses: lines checked"
run ap latest "$AP/u"
expect "actions-pins update: the result passes latest (I7)" 0 "6 uses: lines checked"
cp -R "$AP/u" "$AP/u1"
run ap update "$AP/u"
if [ "$CODE" = 0 ] && [ ! -s "$WORK/out" ] && diff -r "$AP/u1" "$AP/u" >/dev/null; then ok; else ng "actions-pins update: a second update changes nothing (I7)"; fi
# the newest version runs on node20: nothing is written
ap_dir u
printf '      - uses: actions/checkout@v7\n      - uses: haskell-actions/setup@v2\n' >"$AP/u/a.yml"
cp "$AP/u/a.yml" "$AP/u.orig"
action_yml actions/checkout "" "$CO" node20
run ap update "$AP/u"
if [ "$CODE" = 1 ] && grep -qF "actions/checkout@$CO: runs.using is node20" "$WORK/out" && cmp -s "$AP/u.orig" "$AP/u/a.yml"; then ok; else
  ng "actions-pins update: node20 at the newest version fails and writes nothing (I7)"
fi
action_yml actions/checkout "" "$CO" node24

# the workflows of the repository pass check, and the daily job checks
# them against upstream with contents: read only (docs/adr/0296)
run sh "$HERE/actions-pins.sh" check
if [ "$CODE" = 0 ] && grep -Eq '^[1-9][0-9]* uses: lines checked$' "$WORK/out"; then ok; else ng "actions-pins check: the workflows of the repository (I1, I3)"; fi
if [ "$(perms_of "$ADV_YML" actions)" = "contents: read" ]; then ok; else ng "advisories.yml: the actions job has contents: read only"; fi
if job_of "$ADV_YML" actions | grep -qF 'sh scripts/ci/actions-pins.sh verify' &&
  job_of "$ADV_YML" actions | grep -qF 'sh scripts/ci/actions-pins.sh latest' &&
  job_of "$ADV_YML" actions | grep -qF 'GH_TOKEN: ${{ github.token }}' &&
  job_of "$ADV_YML" actions | grep -qxF '    timeout-minutes: 10'; then ok; else ng "advisories.yml: the actions job runs verify and latest with GH_TOKEN in 10 minutes"; fi
if job_lines scripts-linux | grep -qF 'run: sh scripts/ci/actions-pins.sh check'; then ok; else ng "ci.yml: scripts-linux runs actions-pins.sh check"; fi

# ---------------------------------------------------------------- processes looked for by name
# (docs/adr/0303 section 4): a test checks only the processes it started, by
# their PIDs. The tools that look for processes by name over the machine,
# unless -P narrows them to the children of a PID, and a ps that lists every
# process, are reported as FILE:LINE: TEXT. The names are written as
# pgre[p] and the like below so that this file does not match itself
# process_check FILE...: fails on such a line, and with no FILE
process_check() {
  if [ $# -eq 0 ]; then
    echo "0 files checked"
    return 1
  fi
  pc_found=0
  for pc_file in "$@"; do
    pc_lines=$(sed -E 's/(pgre[p]|pkil[l]|killal[l])[[:space:]]+-P[[:space:]]*//g' "$pc_file" |
      grep -nE '(^|[^[:alnum:]_.-])(pgre[p]|pkil[l]|killal[l])([^[:alnum:]_.-]|$)|(^|[[:space:];|&(`$])p[s][[:space:]]+(-[[:alnum:]]*[eA]|aux|ax)' || :)
    if [ -n "$pc_lines" ]; then
      printf '%s\n' "$pc_lines" | sed "s|^\([0-9]*\):|$pc_file:\1: |"
      pc_found=1
    fi
  done
  echo "$# files checked"
  [ "$pc_found" = 0 ]
}
PC_DATA=$HERE/testdata/process-checks
run process_check "$PC_DATA/by-name.sh"
if [ "$CODE" = 1 ] && grep -qF "$PC_DATA/by-name.sh:5: " "$WORK/out" && [ "$(grep -c ': ' "$WORK/out")" = 1 ]; then ok; else ng "process check: a fake test with a search by command line fails at FILE:LINE (I8)"; fi
run process_check "$PC_DATA/by-pid.sh"
expect "process check: a fake test that checks the PIDs it started passes (I8)" 0 "1 files checked"
run process_check
expect "process check: no file fails (I8)" 1 "0 files checked"
PC=$WORK/process-checks
mkdir -p "$PC"
for line in 'pgre''p -f "sleep 300"' 'pgre''p sleep' 'pkil''l -f golem' 'killal''l sleep' 'x=$(pgre''p -P 1; pgre''p -f a)' \
  'p''s -ef | grep sleep' 'p''s -A' 'p''s aux' 'p''s ax' '(p''s -e)'; do
  printf '#!/bin/sh\n%s\n' "$line" >"$PC/t.sh"
  run process_check "$PC/t.sh"
  if [ "$CODE" = 1 ] && grep -qF "$PC/t.sh:2: " "$WORK/out"; then ok; else ng "process check: '$line' fails (I8)"; fi
done
for line in 'pgre''p -P "$$"' 'pkil''l -P "$pid"' 'p''s -p "$pid"' 'kill -0 "$pid"' '# maps -e and steps aux are words' 'the_pgre''p_count=1'; do
  printf '#!/bin/sh\n%s\n' "$line" >"$PC/t.sh"
  run process_check "$PC/t.sh"
  expect "process check: '$line' passes (I8)" 0 "1 files checked"
done
# the test scripts of the repository; git ls-files and the glob, which
# matches scripts/test.sh as well, rather than the files of the work tree
PC_FILES=$(git -C "$HERE/../.." ls-files ':(glob)scripts/**/test*.sh' scripts/ci/test-suites.sh ':(glob)tools/editors/**/test.sh')
# shellcheck disable=SC2086 # the paths have no spaces
run process_check $(printf '%s\n' "$PC_FILES" | sed "s|^|$HERE/../../|")
if [ "$CODE" = 0 ] && grep -Eq '^[1-9][0-9]* files checked$' "$WORK/out"; then ok; else ng "process check: the test scripts of the repository look for no process by name (I8)"; fi
if printf '%s\n' "$PC_FILES" | grep -qxF scripts/ci/test.sh && printf '%s\n' "$PC_FILES" | grep -qxF scripts/test.sh && printf '%s\n' "$PC_FILES" | grep -qxF tools/editors/nvim/test.sh; then ok; else ng "process check: the files checked include scripts/ci/test.sh, scripts/test.sh and tools/editors/nvim/test.sh (I8)"; fi

# ----------------------------------------------------------------
# The browser page leaves WebAssembly to its Worker (docs/adr/0309 I3).
RUN_HTML=$HERE/../wasm/browser/run.html
if grep -qE 'WebAssembly\.|golem_build_pdf' "$RUN_HTML"; then
  ng "run.html: the main thread does not instantiate or call golem.wasm (I3)"
else
  ok
fi
run env GITHUB_ACTIONS= GITHUB_JOB= RUNNER_ENVIRONMENT= RUNNER_OS= \
  sh "$HERE/../wasm/test/browser-leftovers.sh"
if [ "$CODE" = 2 ] && grep -qF 'requires the dedicated GitHub-hosted Safari job' "$WORK/err"; then
  ok
else
  ng "browser-leftovers: refuses to launch Safari outside its dedicated runner (docs/adr/0309)"
fi

# ---------------------------------------------------------------- ci-critical-path.sh
# The time of a run of ci.yml for a pull request, the longest path through
# the needs of its jobs, and the median of the runs (docs/adr ADR 0392)
cpath() { sh "$HERE/ci-critical-path.sh" "$@"; }
CPD=$HERE/testdata/ci-critical-path
CP=$WORK/ci-critical-path
mkdir -p "$CP"
# cp_job NAME SECONDS [CONCLUSION [WAIT]]: one job of the jobs API, created
# at a fixed time, started WAIT seconds later (0 unless given), and run for
# SECONDS seconds, with the conclusion CONCLUSION (success unless given)
cp_job() {
  jq -cn --arg n "$1" --argjson s "$2" --arg c "${3:-success}" --argjson w "${4:-0}" \
    '{name: $n, status: "completed", conclusion: $c, created_at: (1800000000 | todate),
      started_at: (1800000000 + $w | todate), completed_at: (1800000000 + $w + $s | todate)}'
}
# cp_run FILE JOB...: FILE is the response of the jobs API of a run of JOBs
cp_run() {
  f=$1
  shift
  printf '%s\n' "$@" | jq -s '{total_count: length, jobs: .}' >"$f"
}
# cp_all SECONDS [NAME:SECONDS[:CONCLUSION[:WAIT]]]...: the jobs of
# testdata/ci-critical-path/ci.yml, one per line, each of SECONDS seconds
# but those given after it; a NAME of build (or build (RUNNER)) is a runner
# of build, which is not there unless given
cp_all() {
  d=$1
  shift
  for j in changes scripts-linux wasm determinism visual release-scripts scripts-macos format plugins editors editors-lsp verapdf caches ci; do
    printf "%s\n" "$@" | grep -q "^$j:" || cp_job "$j" "$d"
  done
  for o in "$@"; do
    # shellcheck disable=SC2086 # split at the colons
    (IFS=:; set -- $o; cp_job "$@")
  done
}
# cp_files FILE LINES: cp_run FILE with the lines of LINES as the jobs
cp_files() {
  f=$1
  shift
  printf '%s\n' "$1" | jq -s '{total_count: length, jobs: .}' >"$f"
}
: >"$WORK/in"

# ci waits for all jobs except caches and cache-dist (root ADR 0416).
# scripts-linux and editors now wait for changes (root ADR 0681).
cp_norm() {
  while read -r job deps; do
    printf '%s %s\n' "$job" "$(printf '%s\n' $deps | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
  done | sed 's/ $//' | LC_ALL=C sort
}
CP_NEEDS='build: changes
cache-dist: changes
caches: build cache-dist changes wasm
changes:
ci: build changes determinism editors editors-lsp format plugins release-scripts scripts-linux scripts-macos verapdf visual wasm
determinism: build
editors-lsp: changes
editors:
format: changes
plugins: changes
release-scripts: changes
scripts-linux:
scripts-macos: changes
verapdf: changes
visual: changes
wasm: changes'
# Apply new job dependencies to the current workflow and retain the
# original ADR 0392 fixture.
CP_CURRENT_NEEDS=$(
  {
    printf '%s\n' "$CP_NEEDS" | sed \
      -e '/^build:/s/$/ native-deps latex-import-wasm/' -e '/^cache-dist:/s/$/ native-deps latex-import-wasm/' \
      -e '/^ci:/s/$/ native-deps parser-fmt-manuscripts parser-fmt-proofs sample-papers line-breaking-proof manuscript-conversion-proof emet emet-sources latex-import-wasm/' \
      -e '/^scripts-linux:/s/$/ changes/' -e '/^editors:/s/$/ changes/' \
      -e '/^ci:/s/$/ build-outputs wasm-compare/' -e 's/^determinism: build$/determinism: changes build-outputs/' \
      -e '/^editors-lsp:/s/$/ build-outputs/' -e '/^verapdf:/s/$/ build-outputs/' -e '/^visual:/s/$/ build-outputs/'
    printf '%s\n' 'parser-fmt-manuscripts: changes build-outputs' 'parser-fmt-proofs: changes' 'sample-papers: changes build-outputs' 'line-breaking-proof: changes' 'manuscript-conversion-proof: changes'
    # Root ADR 0659 A2 adds the job that builds emet.
    printf '%s\n' 'emet: changes'
    # The job of the tests of the .emet files, which fetches emet (root ADR 0815, I2).
    printf '%s\n' 'emet-sources: changes native-deps'
    # Root ADR 0749 adds native-deps.
    printf '%s\n' 'native-deps: changes'
    # Root ADR 0883 adds the job that builds the module of golem import latex.
    printf '%s\n' 'latex-import-wasm: changes'
    # Root ADR 0814 adds build-outputs and wasm-compare.
    printf '%s\n' 'build-outputs: changes native-deps latex-import-wasm' 'wasm-compare: changes build-outputs wasm'
  } | cp_norm
)
run cpath --needs
if [ "$CODE" = 0 ] && [ "$(cp_norm <"$WORK/out")" = "$CP_CURRENT_NEEDS" ]; then ok; else ng "ADR 0392 I1: the needs read from .github/workflows/ci.yml are those of the ADR"; printf '  got: %s\n' "$(cp_norm <"$WORK/out")"; fi
# the three forms of needs (a word, a list in brackets, the lines of a list),
# quoted or not, with a comment after them, in the ci.yml of 2026-11-18,
# before cache-dist (root ADR 0416)
run cpath --workflow "$CPD/ci.yml" --needs
if [ "$CODE" = 0 ] && [ "$(cp_norm <"$WORK/out")" = "$(printf '%s\n' "$CP_NEEDS" | grep -vx 'cache-dist: changes' | sed 's/^caches: build cache-dist changes wasm$/caches: build changes wasm/')" ]; then ok; else ng "ADR 0392 I1: needs is read in each of its three forms"; fi

# a run of jobs that wait for no job takes the seconds of ci
cp_run "$CP/flat.json" "$(cp_job changes 50)" "$(cp_job editors 70)" "$(cp_job ci 7)"
run cpath --workflow "$CPD/flat.yml" "$CP/flat.json"
expect "ADR 0392 I1: a run of jobs with no needs takes the seconds of ci" 0 7

# changes 10, build 200, determinism 30, the others 5: ci ends at 10 + 200 + 30 + 5
cp_files "$CP/path.json" "$(cp_all 5 'changes:10' 'build (a):200' 'determinism:30')"
run cpath --workflow "$CPD/ci.yml" "$CP/path.json"
expect "ADR 0392 I1: ci ends at changes 10 + build 200 + determinism 30 + ci 5" 0 245

# a job that is not on the longest path does not count: caches is not a need of ci
cp_files "$CP/caches.json" "$(cp_all 5 'changes:10' 'build (a):200' 'determinism:30' 'caches:900')"
run cpath --workflow "$CPD/ci.yml" "$CP/caches.json"
expect "ADR 0392 I1: caches, which ci does not wait for, does not count" 0 245

# a run whose build was skipped is left out
cp_files "$CP/docs.json" "$(cp_all 5 'build:0:skipped')"
run cpath --workflow "$CPD/ci.yml" "$CP/docs.json" "$CP/path.json"
expect "ADR 0392 I2: a run that skipped build is left out" 0 245
run cpath --workflow "$CPD/ci.yml" "$CP/docs.json"
if [ "$CODE" = 1 ] && grep -qF 'no run that ran build' "$WORK/err"; then ok; else ng "ADR 0392 I2: no run left fails"; fi

# a skipped job takes 0 seconds, whatever its times say
cp_files "$CP/skipped.json" "$(cp_all 5 'changes:10' 'build (a):200' 'determinism:30' 'scripts-macos:1000:skipped')"
run cpath --workflow "$CPD/ci.yml" "$CP/skipped.json"
expect "ADR 0392 I2: a skipped job takes 0 seconds" 0 245

# build of runners of 100 and 300 seconds takes 300 seconds
cp_files "$CP/matrix.json" "$(cp_all 5 'build (a):100' 'build (b):300')"
run cpath --workflow "$CPD/ci.yml" "$CP/matrix.json"
expect "ADR 0392 I2: build of runners of 100 and 300 seconds takes 300" 0 315

# scripts-macos waits 2 hours for a runner, then runs 60 seconds: 60
cp_files "$CP/queue.json" "$(cp_all 5 'changes:10' 'build (a):20' 'scripts-macos:60:success:7200')"
run cpath --workflow "$CPD/ci.yml" "$CP/queue.json"
expect "ADR 0392 I3: the wait of scripts-macos for its runner does not count" 0 75

# the median of 1, 2, 3, 4 is 2.5; of 1, 2, 3 is 2; the order of the files does not matter
for s in 1 2 3 4; do cp_run "$CP/m$s.json" "$(cp_job changes 0)" "$(cp_job ci "$s")"; done
run cpath --workflow "$CPD/flat.yml" "$CP/m3.json" "$CP/m1.json" "$CP/m4.json" "$CP/m2.json"
expect "ADR 0392 I4: the median of 1, 2, 3, 4 is 2.5" 0 2.5
run cpath --workflow "$CPD/flat.yml" "$CP/m2.json" "$CP/m3.json" "$CP/m1.json"
expect "ADR 0392 I4: the median of 1, 2, 3 is 2" 0 2
# a workflow without the job ci is refused
printf 'jobs:\n  a:\n    steps: []\n' >"$CP/noci.yml"
run cpath --workflow "$CP/noci.yml" "$CP/m1.json"
if [ "$CODE" = 1 ] && grep -qF 'no job ci' "$WORK/err"; then ok; else ng "ADR 0392 I1: a workflow without the job ci fails"; fi


# root ADR 0472: local reusable workflows are part of the same needs graph.
CPR=$CP/reusable
mkdir -p "$CPR/.github/workflows"
cat >"$CPR/.github/workflows/ci.yml" <<'YAML'
jobs:
  before:
    steps: []
  call:
    needs: before
    uses: ./.github/workflows/child.yml
  ci:
    needs: call
    steps: []
YAML
cp_child() {
  cat >"$CPR/.github/workflows/child.yml" <<YAML
jobs:
  first:
    steps: []
  second:
    $1
    steps: []
YAML
}
cp_child '# independent'
cp_run "$CP/reuse.json" "$(cp_job before 10)" "$(cp_job 'call / first' 20)" "$(cp_job 'call / second' 40)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/reuse.json"
expect 'root ADR 0472 I2, I3: parallel children include the predecessor and successor once' 0 55
cp_run "$CP/wrapper.json" "$(cp_job before 10)" "$(cp_job call 1000)" "$(cp_job 'call / first' 20)" "$(cp_job 'call / second' 40)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/wrapper.json"
expect 'root ADR 0472 I3: a caller wrapper does not add its duration twice' 0 55
cp_child 'needs: first'
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/reuse.json"
expect 'root ADR 0472 I2, I3: serial children include both durations once' 0 75
cp_run "$CP/reuse-wait.json" "$(cp_job before 10)" "$(cp_job 'call / first' 20 success 7200)" "$(cp_job 'call / second' 40 success 7200)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/reuse-wait.json"
expect 'root ADR 0472 I4: runner waiting does not affect child durations' 0 75
cp_run "$CP/reuse-skipped.json" "$(cp_job before 10)" "$(cp_job 'call / first' 20 skipped)" "$(cp_job 'call / second' 40 skipped)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/reuse-skipped.json"
expect 'root ADR 0472 I2: all skipped children take zero seconds' 0 15
# Matrix callers must not combine long stages from different invocations.
cp_run "$CP/caller-matrix.json" "$(cp_job before 10)" "$(cp_job 'call (a) / first' 100)" "$(cp_job 'call (a) / second' 1)" "$(cp_job 'call (b) / first' 1)" "$(cp_job 'call (b) / second' 100)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/caller-matrix.json"
expect 'root ADR 0472 I2: serial stages stay within their caller matrix leg' 0 116
jq '.workflow_revision="not-a-commit"' "$CP/reuse.json" >"$CP/bad-revision.json"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/bad-revision.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: an unreadable recorded workflow revision is rejected'; fi
cp_child '# independent'
cp_run "$CP/reuse-matrix.json" "$(cp_job before 10)" "$(cp_job 'call / first (one)' 20)" "$(cp_job 'call / first (two)' 40)" "$(cp_job 'call / second' 10)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/reuse-matrix.json"
expect 'root ADR 0472 I2: the longest child matrix leg is used' 0 55
cat >"$CPR/.github/workflows/child.yml" <<'YAML'
jobs:
  nested:
    uses: ./.github/workflows/grandchild.yml
YAML
cat >"$CPR/.github/workflows/grandchild.yml" <<'YAML'
jobs:
  proof:
    steps: []
YAML
cp_run "$CP/nested.json" "$(cp_job before 10)" "$(cp_job 'call / nested / proof (one)' 20)" "$(cp_job 'call / nested / proof (two)' 40)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/nested.json"
expect 'root ADR 0472 I2, I3: nested reuse with a matrix keeps all dependencies' 0 55
run cpath --workflow "$CPR/.github/workflows/ci.yml" --graph
if [ "$CODE" = 0 ] && jq -e 'has("call / nested / proof") and (.ci == ["call"])' "$WORK/out" >/dev/null; then ok; else ng 'root ADR 0472 I3: the expanded graph is inspectable'; fi
cp_run "$CP/unknown.json" "$(cp_job before 10)" "$(cp_job 'call / unexpected' 40)" "$(cp_job ci 5)"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/unknown.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: an unmatched completed job cannot produce a median'; fi
jq '.jobs[1].status="in_progress" | .jobs[1].conclusion=null | .jobs[1].completed_at=null' "$CP/unknown.json" >"$CP/unknown-running.json"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/unknown-running.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: an unmatched running job cannot produce a median'; fi
rm "$CPR/.github/workflows/grandchild.yml"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/nested.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: a missing workflow cannot produce a median'; fi
cat >"$CPR/.github/workflows/grandchild.yml" <<'YAML'
jobs:
  recurse:
    uses: ./.github/workflows/ci.yml
YAML
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/nested.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: recursive workflow calls are rejected'; fi
cat >"$CPR/.github/workflows/child.yml" <<'YAML'
jobs:
  external:
    uses: someone/repo/.github/workflows/task.yml@main
YAML
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/nested.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: external workflows are not fetched or ignored'; fi
cat >"$CPR/.github/workflows/child.yml" <<'YAML'
jobs:
  a:
    needs: b
    steps: []
  b:
    needs: a
    steps: []
YAML
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/reuse.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: a dependency cycle is rejected'; fi


# A recorded revision is independent of an unreadable current checkout graph.
cp_run "$CP/recorded-current.json" "$(cp_job ci 7)"
jq --arg revision "$(git -C "$HERE/../.." rev-parse HEAD)" '.workflow_revision=$revision' "$CP/recorded-current.json" >"$CP/recorded-current-meta.json"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/recorded-current-meta.json"
expect 'root ADR 0472 I1, I5: a recorded revision does not read the current invalid graph' 0 7

# The PR head is not necessarily the workflow merge revision (root ADR 0472).
CP_HEAD=1111111111111111111111111111111111111111
CP_MERGE=2222222222222222222222222222222222222222
jq -n --arg head "$CP_HEAD" --arg merge "$CP_MERGE" '{head_sha:$head,referenced_workflows:[{path:"tett23/golem/.github/workflows/child.yml@ref",sha:$merge}]}' >"$CP/revision.json"
printf '2026-11-27T00:00:00Z ci-critical-path: workflow_revision=%s\n' "$CP_MERGE" >"$CP/revision-marker.log"
run sh "$HERE/ci-workflow-revision.sh" tett23/golem "$CP/revision.json" "$CP/revision-marker.log"
expect 'root ADR 0472 I1: the execution revision is not the PR head revision' 0 "$CP_MERGE"
jq '.referenced_workflows=[]' "$CP/revision.json" >"$CP/revision-no-reference.json"
run sh "$HERE/ci-workflow-revision.sh" tett23/golem "$CP/revision-no-reference.json"
expect 'root ADR 0472 I5: a missing execution revision requires a job log' 2
cat >"$CP/revision-job.log" <<LOG
2026-11-27T00:00:00Z [command]/usr/bin/git checkout --force refs/remotes/pull/123/merge
2026-11-27T00:00:01Z [command]/usr/bin/git log -1 --format=%H
2026-11-27T00:00:02Z $CP_MERGE
LOG
run sh "$HERE/ci-workflow-revision.sh" tett23/golem "$CP/revision-no-reference.json" "$CP/revision-job.log"
expect 'root ADR 0472 I1: legacy checkout logs preserve the execution merge revision' 0 "$CP_MERGE"
cat >>"$CP/revision-job.log" <<'LOG'
2026-11-27T00:00:03Z ##[group]Run printf 'ci-critical-path: workflow_revision=%s\n' "$GITHUB_WORKFLOW_SHA"
LOG
printf '2026-11-27T00:00:04Z ci-critical-path: workflow_revision=%s\n' "$CP_HEAD" >>"$CP/revision-job.log"
run sh "$HERE/ci-workflow-revision.sh" tett23/golem "$CP/revision-no-reference.json" "$CP/revision-job.log"
expect 'root ADR 0472 I1: workflow metadata takes priority over a checkout ref' 0 "$CP_HEAD"
jq '.referenced_workflows += [{path:"tett23/golem/.github/workflows/other.yml@ref",sha:"3333333333333333333333333333333333333333"}]' "$CP/revision.json" >"$CP/revision-ambiguous.json"
run sh "$HERE/ci-workflow-revision.sh" tett23/golem "$CP/revision-ambiguous.json"
expect 'root ADR 0472 I5: ambiguous local workflow revisions fail' 1
printf 'no revision information\n' >"$CP/revision-empty.log"
run sh "$HERE/ci-workflow-revision.sh" tett23/golem "$CP/revision-no-reference.json" "$CP/revision-empty.log"
expect 'root ADR 0472 I5: missing revision logs cannot fall back to the PR head' 1

# Snapshots keep ephemeral pull-request merge workflows reproducible.
cp_run "$CP/snapshot.json" "$(cp_job ci 7)"
jq --rawfile workflow "$CPD/flat.yml" --arg revision "$CP_MERGE" '.+{workflow_revision:$revision,workflow_files:{".github/workflows/ci.yml":$workflow}}' "$CP/snapshot.json" >"$CP/snapshot-meta.json"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/snapshot-meta.json"
expect 'root ADR 0472 I1: saved workflow files replay without ephemeral Git objects' 0 7
jq '.workflow_files["../outside.yml"]="jobs: {}"' "$CP/snapshot-meta.json" >"$CP/snapshot-invalid.json"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/snapshot-invalid.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: snapshot paths cannot leave the workflow directory'; fi
jq --rawfile workflow "$CPR/.github/workflows/ci.yml" '.workflow_files[".github/workflows/ci.yml"]=$workflow' "$CP/snapshot-meta.json" >"$CP/snapshot-missing.json"
run cpath --workflow "$CPR/.github/workflows/ci.yml" "$CP/snapshot-missing.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: a missing saved callee cannot produce a median'; fi
jq 'del(.workflow_revision)' "$CP/snapshot-meta.json" >"$CP/snapshot-no-revision.json"
run cpath --workflow "$CPD/flat.yml" "$CP/snapshot-no-revision.json"
if [ "$CODE" != 0 ] && [ ! -s "$WORK/out" ]; then ok; else ng 'root ADR 0472 I5: saved workflows require an execution revision'; fi

# root ADR 0536 I2: measuring the same saved runs again, in any order, gives
# the same critical path of each run and the same median; the longest of the
# rest legs (tests-rest-c in two of them) is the build on the path.
cp_files "$CP/r536-1.json" "$(cp_all 5 'build (ubuntu-24.04, tests-rest-a):200' 'build (ubuntu-24.04, tests-rest-b):250' 'build (ubuntu-24.04, tests-rest-c):280')"
cp_files "$CP/r536-2.json" "$(cp_all 5 'build (ubuntu-24.04, tests-rest-a):200' 'build (ubuntu-24.04, tests-rest-b):260' 'build (ubuntu-24.04, tests-rest-c):240')"
cp_files "$CP/r536-3.json" "$(cp_all 5 'build (ubuntu-24.04, tests-rest-a):200' 'build (ubuntu-24.04, tests-rest-b):250' 'build (ubuntu-24.04, tests-rest-c):310')"
run cpath --workflow "$CPD/ci.yml" "$CP/r536-1.json" "$CP/r536-2.json" "$CP/r536-3.json"
expect 'root ADR 0536 I2: the median of the saved runs is that of the longest rest leg of each' 0 295
cp "$WORK/err" "$CP/r536-first.err"
run cpath --workflow "$CPD/ci.yml" "$CP/r536-1.json" "$CP/r536-2.json" "$CP/r536-3.json"
if [ "$CODE" = 0 ] && cmp -s "$WORK/err" "$CP/r536-first.err" && [ "$(cut -f2 "$WORK/err" | tr '\n' ' ')" = "295 275 325 " ]; then ok; else ng 'root ADR 0536 I2: measuring the same saved runs again gives the same critical path of each run'; fi
run cpath --workflow "$CPD/ci.yml" "$CP/r536-3.json" "$CP/r536-1.json" "$CP/r536-2.json"
if [ "$CODE" = 0 ] && [ "$(cat "$WORK/out")" = 295 ] && [ "$(LC_ALL=C sort "$WORK/err")" = "$(LC_ALL=C sort "$CP/r536-first.err")" ]; then ok; else ng 'root ADR 0536 I2: the order of the saved runs changes neither the critical paths nor the median'; fi
# root ADR 0706: the runs read from files that a job with a token collected
# beforehand, for the measure of the budget without a token.
# a gh that fails and leaves a mark when it is called
CPN=$CP/nogh
mkdir -p "$CPN"
cat >"$CPN/gh" <<FAKE
#!/bin/sh
echo "\$*" >>"$CP/nogh-called"
exit 97
FAKE
chmod +x "$CPN/gh"
# I5: 20 runs in GOLEM_CI_JOBS_DIR give the median of the same files given
# as arguments, without gh
CPJ=$CP/jobs-dir
mkdir -p "$CPJ"
for s in $(seq 1 20); do cp_run "$CPJ/r$s.json" "$(cp_job changes 0)" "$(cp_job ci "$s")"; done
run cpath --workflow "$CPD/flat.yml" "$CPJ"/*.json
cp "$WORK/out" "$CP/jobs-dir-args.out"
CP_ARGS_CODE=$CODE
rm -f "$CP/nogh-called"
run env PATH="$CPN:$PATH" GOLEM_CI_JOBS_DIR="$CPJ" sh "$HERE/ci-critical-path.sh" --workflow "$CPD/flat.yml"
if [ "$CODE" = 0 ] && [ "$CP_ARGS_CODE" = 0 ] && [ "$(cat "$WORK/out")" = 10.5 ] && cmp -s "$WORK/out" "$CP/jobs-dir-args.out" && [ ! -e "$CP/nogh-called" ]; then ok; else
  ng "root ADR 0706 I5: GOLEM_CI_JOBS_DIR of 20 runs gives the median of the files as arguments, without gh"
fi
# I5: no file in GOLEM_CI_JOBS_DIR fails as files of no run that ran build do
mkdir -p "$CP/jobs-empty"
cp_run "$CP/docs-only.json" "$(cp_job changes 1)" "$(cp_job build 0 skipped)" "$(cp_job ci 1)"
run cpath --workflow "$CPD/flat.yml" "$CP/docs-only.json"
CP_ARGS_CODE=$CODE
rm -f "$CP/nogh-called"
run env PATH="$CPN:$PATH" GOLEM_CI_JOBS_DIR="$CP/jobs-empty" sh "$HERE/ci-critical-path.sh" --workflow "$CPD/flat.yml"
if [ "$CODE" = 1 ] && [ "$CODE" = "$CP_ARGS_CODE" ] && [ ! -s "$WORK/out" ] && [ ! -e "$CP/nogh-called" ]; then ok; else
  ng "root ADR 0706 I5: an empty GOLEM_CI_JOBS_DIR fails with the exit code of the files form, without gh"
fi

# I6: --collect writes the runs that the form with gh counts. The fake gh
# answers 25 runs, newest first, of which 103, 106, 109, 112 and 115 changed
# documents only; the changes job log of each names the commit HEAD.
CPG=$CP/gh
mkdir -p "$CPG/bin" "$CPG/runs"
CP_REV=$(git -C "$HERE/../.." rev-parse HEAD)
for id in $(seq 101 125); do
  changes=$(cp_job changes 1 | jq -c --argjson id "$((id * 10))" '.id = $id')
  case $id in
    103 | 106 | 109 | 112 | 115) cp_run "$CPG/runs/$id.json" "$changes" "$(cp_job build 0 skipped)" "$(cp_job ci 3)" ;;
    *) cp_run "$CPG/runs/$id.json" "$changes" "$(cp_job ci "$((id - 100))")" ;;
  esac
done
cat >"$CPG/bin/gh" <<FAKE
#!/bin/sh
echo "\$*" >>"$CPG/gh.log"
case "\$*" in
  "run list "*) seq 125 -1 101 ;;
  *actions/runs/*/jobs*) id=\$(printf '%s\n' "\$*" | sed -n 's#.*actions/runs/\([0-9]*\)/jobs.*#\1#p'); cat "$CPG/runs/\$id.json" ;;
  *actions/runs/*) id=\$(printf '%s\n' "\$*" | sed -n 's#.*actions/runs/\([0-9]*\).*#\1#p'); printf '{"id": %s, "head_sha": "$CP_REV", "referenced_workflows": []}\n' "\$id" ;;
  *actions/jobs/*/logs*) printf '2026-12-14T00:00:00Z ci-critical-path: workflow_revision=%s\n' "$CP_REV" ;;
  *) echo "fake gh: \$*" >&2; exit 1 ;;
esac
FAKE
chmod +x "$CPG/bin/gh"
run env PATH="$CPG/bin:$PATH" GH_REPO=tett23/golem sh "$HERE/ci-critical-path.sh" --collect "$CPG/out"
CP_COLLECTED=$(cd "$CPG/out" 2>/dev/null && ls | sort -n | tr '\n' ' ')
CP_EXPECTED=$(for id in $(seq 125 -1 101); do case $id in (103 | 106 | 109 | 112 | 115) ;; (*) echo "$id.json" ;; esac; done | sort -n | tr '\n' ' ')
if [ "$CODE" = 0 ] && [ "$CP_COLLECTED" = "$CP_EXPECTED" ] && [ ! -s "$WORK/out" ]; then ok; else
  ng "root ADR 0706 I6: --collect writes the 20 runs that ran build of 25, and no median"
  printf '  collected: %s\n  expected: %s\n' "$CP_COLLECTED" "$CP_EXPECTED"
fi
run env PATH="$CPG/bin:$PATH" GH_REPO=tett23/golem sh "$HERE/ci-critical-path.sh"
cp "$WORK/out" "$CP/gh.out"
CP_ARGS_CODE=$CODE
rm -f "$CP/nogh-called"
run env PATH="$CPN:$PATH" GOLEM_CI_JOBS_DIR="$CPG/out" sh "$HERE/ci-critical-path.sh"
if [ "$CODE" = 0 ] && [ "$CP_ARGS_CODE" = 0 ] && [ -s "$CP/gh.out" ] && cmp -s "$WORK/out" "$CP/gh.out" && [ ! -e "$CP/nogh-called" ]; then ok; else
  ng "root ADR 0706 I5, I6: the collected runs give the median of the form with gh, without gh"
fi
if [ -d "$CPG/out" ] && jq -e 'has("workflow_files") and .workflow_files[".github/workflows/ci.yml"] != null' "$CPG/out/101.json" >/dev/null 2>&1; then ok; else
  ng "root ADR 0706 I6: a collected run keeps the workflows of its revision, for a job without its Git objects"
fi
# fewer than 20 runs that ran build: --collect fails as the form with gh does
sed 's/seq 125 -1 101/seq 120 -1 101/' "$CPG/bin/gh" >"$CPG/bin/gh.new" && mv "$CPG/bin/gh.new" "$CPG/bin/gh" && chmod +x "$CPG/bin/gh"
run env PATH="$CPG/bin:$PATH" GH_REPO=tett23/golem sh "$HERE/ci-critical-path.sh" --collect "$CPG/out-short"
if [ "$CODE" = 1 ] && grep -qF 'only 15 runs' "$WORK/err"; then ok; else
  ng "root ADR 0706 I6: --collect of fewer than 20 runs that ran build fails"
fi
# an execution revision that the checkout lacks (the merge commit of a pull
# request) is fetched with GH_TOKEN, since the checkout keeps no credentials
# and github.com answers an anonymous fetch from a runner with 403. The token
# goes in the environment of that one fetch, not in its arguments.
CP_MISSING=ffffffffffffffffffffffffffffffffffffffff
sed "s/$CP_REV/$CP_MISSING/g" "$CPG/bin/gh" >"$CPG/bin/gh.new" && mv "$CPG/bin/gh.new" "$CPG/bin/gh" && chmod +x "$CPG/bin/gh"
CP_REAL_GIT=$(command -v git)
cat >"$CPG/bin/git" <<FAKE
#!/bin/sh
case " \$* " in
  *" remote get-url origin "*) echo https://github.com/tett23/golem ;;
  *" fetch "*) { echo "args: \$*"; i=0; while [ "\$i" -lt "\${GIT_CONFIG_COUNT:-0}" ]; do eval "echo \"config: \\\$GIT_CONFIG_KEY_\$i=\\\$GIT_CONFIG_VALUE_\$i\""; i=\$((i + 1)); done; } >>"$CPG/git-fetch.log"; exit 128 ;;
  *) exec "$CP_REAL_GIT" "\$@" ;;
esac
FAKE
chmod +x "$CPG/bin/git"
rm -f "$CPG/git-fetch.log"
run env PATH="$CPG/bin:$PATH" GH_REPO=tett23/golem GH_TOKEN=test-token-0706 sh "$HERE/ci-critical-path.sh" --collect "$CPG/out-fetch"
CP_AUTH="config: http.https://github.com/.extraheader=AUTHORIZATION: basic $(printf 'x-access-token:test-token-0706' | base64 | tr -d '\n')"
if [ "$CODE" != 0 ] && grep -qF " fetch --no-tags origin $CP_MISSING" "$CPG/git-fetch.log" 2>/dev/null &&
  grep -qxF "$CP_AUTH" "$CPG/git-fetch.log" && ! grep '^args: ' "$CPG/git-fetch.log" | grep -qF test-token-0706; then ok; else
  ng "root ADR 0706 I6: --collect fetches a missing execution revision with GH_TOKEN in the environment of that fetch"
  [ ! -f "$CPG/git-fetch.log" ] || sed 's/^/  git: /' "$CPG/git-fetch.log"
fi
rm -f "$CPG/bin/git"

# ---------------------------------------------------------------- the CI of pull requests under five minutes
# (docs/adr/0395-bring-the-pull-request-ci-under-five-minutes.md)

# pr-caches.sh: the IDs of the caches to delete, from the caches of the
# repository as gh api --paginate .../actions/caches writes them and the
# numbers of the open pull requests
prc() { sh "$HERE/pr-caches.sh" "$@"; }
# prc_cache ID REF KEY SIZE CREATED: one cache of the API
prc_cache() {
  printf '{"id":%s,"ref":"%s","key":"%s","size_in_bytes":%s,"created_at":"%s","last_accessed_at":"%s"}\n' "$1" "$2" "$3" "$4" "$5" "$5"
}
# prc_page CACHE...: a page of the API with these caches
prc_page() { printf '%s\n' "$@" | jq -s '{total_count: length, actions_caches: .}'; }
PRX=dist-Linux-X64-ghc-9.10.3-aaaa-bbbb-
PRA=dist-Linux-ARM64-ghc-9.10.3-aaaa-bbbb-
GB=1000000000
prc_page "$(prc_cache 101 refs/pull/5/merge "${PRX}pr-5-sha1" 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 102 refs/pull/5/merge ghc-wasm-x 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 103 refs/pull/5/merge cabal-store-x 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 104 refs/pull/7/merge "${PRX}pr-7-sha1" 100 2026-11-18T01:00:00Z)" >"$WORK/in"
run prc 7
expect "ADR 0395 I1: the three caches of a closed pull request are all deleted" 0 "101
102
103"
prc_page "$(prc_cache 111 refs/heads/main "${PRX}sha1" 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 112 refs/heads/main "${PRX}sha2" 100 2026-11-18T02:00:00Z)" \
  "$(prc_cache 113 refs/heads/main ghc-x 100 2026-11-18T01:00:00Z)" >"$WORK/in"
run prc
expect "ADR 0395 I1: no cache of main is deleted, even with no open pull request" 0 ""
prc_page "$(prc_cache 201 refs/pull/7/merge "${PRX}pr-7-sha1" 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 202 refs/pull/7/merge "${PRX}pr-7-sha2" 100 2026-11-18T02:00:00Z)" \
  "$(prc_cache 203 refs/pull/8/merge "${PRX}pr-8-sha1" 100 2026-11-18T00:00:00Z)" >"$WORK/in"
run prc 7 8
expect "ADR 0395 I2: of two dist- caches of a pull request, the older is deleted" 0 "201"
prc_page "$(prc_cache 211 refs/pull/7/merge "${PRX}pr-7-sha1" 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 212 refs/pull/7/merge ghc-wasm-x 100 2026-11-18T00:00:00Z)" >"$WORK/in"
run prc 7
expect "ADR 0395 I2: one dist- cache of a pull request is kept" 0 ""
# the set of a pull request is one dist-newstyle of each architecture
# (about 970 MB, the section of the ADR on the amount)
prc_page "$(prc_cache 221 refs/pull/7/merge "${PRX}pr-7-sha1" 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 222 refs/pull/7/merge "${PRA}pr-7-sha1" 100 2026-11-18T01:00:01Z)" \
  "$(prc_cache 223 refs/pull/7/merge "${PRA}pr-7-sha2" 100 2026-11-18T02:00:00.5Z)" \
  "$(prc_cache 224 refs/pull/7/merge "${PRX}pr-7-sha2" 100 2026-11-18T02:00:00.25Z)" >"$WORK/in"
run prc 7
expect "ADR 0395 I2: the newest dist- cache of each architecture of a pull request is kept" 0 "221
222"
prc_page "$(prc_cache 232 refs/pull/7/merge "${PRX}pr-7-sha1" 100 2026-11-18T01:00:00Z)" \
  "$(prc_cache 231 refs/pull/7/merge "${PRX}pr-7-sha2" 100 2026-11-18T01:00:00Z)" >"$WORK/in"
run prc 7
expect "ADR 0395 I2: of two made at the same time, the smaller ID is deleted" 0 "231"
prc_page "$(prc_cache 301 refs/heads/main "${PRX}sha1" $((8 * GB)) 2026-11-18T00:00:00Z)" \
  "$(prc_cache 302 refs/pull/7/merge "${PRX}pr-7-sha1" $((GB / 2)) 2026-11-18T01:00:00Z)" \
  "$(prc_cache 303 refs/pull/8/merge "${PRX}pr-8-sha1" $((GB / 2)) 2026-11-18T02:00:00Z)" >"$WORK/in"
run prc 7 8
expect "ADR 0395 I3: a total of exactly 9 GB deletes nothing" 0 ""
prc_page "$(prc_cache 311 refs/heads/main "${PRX}sha1" $((8 * GB + 1)) 2026-11-18T00:00:00Z)" \
  "$(prc_cache 312 refs/pull/8/merge "${PRX}pr-8-sha1" $((GB / 2)) 2026-11-18T02:00:00Z)" \
  "$(prc_cache 313 refs/pull/7/merge "${PRX}pr-7-sha1" $((GB / 2)) 2026-11-18T01:00:00Z)" >"$WORK/in"
run prc 7 8
expect "ADR 0395 I3: a total of 9 GB and 1 byte deletes the oldest dist- cache of an open pull request, and only it" 0 "313"
prc_page "$(prc_cache 321 refs/heads/main "${PRX}sha1" $((8 * GB)) 2026-11-18T00:00:00Z)" \
  "$(prc_cache 322 refs/pull/5/merge "${PRX}pr-5-sha1" $((2 * GB)) 2026-11-18T00:30:00Z)" \
  "$(prc_cache 323 refs/pull/7/merge "${PRX}pr-7-sha1" $((GB / 2)) 2026-11-18T01:00:00Z)" >"$WORK/in"
run prc 7
expect "ADR 0395 I3: the caches deleted by I1 and I2 count, before the oldest are deleted" 0 "322"
prc_page "$(prc_cache 331 refs/heads/main "${PRX}sha1" $((8 * GB)) 2026-11-18T00:00:00Z)" \
  "$(prc_cache 332 refs/pull/7/merge ghc-wasm-x $((2 * GB)) 2026-11-17T00:00:00Z)" \
  "$(prc_cache 333 refs/pull/7/merge "${PRX}pr-7-sha1" $((GB / 2)) 2026-11-18T01:00:00Z)" \
  "$(prc_cache 334 refs/pull/8/merge "${PRX}pr-8-sha1" $((GB / 2)) 2026-11-18T02:00:00Z)" >"$WORK/in"
run prc 7 8
expect "ADR 0395 I3: only the dist- caches of open pull requests are deleted for the total, the oldest first" 0 "333
334"
# the pages of gh api --paginate, one after the other, as one list
{
  prc_page "$(prc_cache 341 refs/pull/5/merge "${PRX}pr-5-sha1" 100 2026-11-18T01:00:00Z)"
  prc_page "$(prc_cache 342 refs/pull/6/merge "${PRX}pr-6-sha1" 100 2026-11-18T01:00:00Z)"
} >"$WORK/in"
run prc
expect "ADR 0395 I1: the caches of every page are read" 0 "341
342"
: >"$WORK/in"
run prc 7
expect "pr-caches: no cache deletes nothing" 0 ""
run prc 7x
expect "pr-caches: a number of a pull request that is not a number" 2

# I4: a pull request saves its dist-newstyle under the family of main with
# pr-NUMBER- after it; the key of main has the commit hash there, which
# never starts with pr-
# (the first such step: build and cache-dist share the steps before cabal build)
ci_step() { awk -v s="$1" '!done && index($0, s) { on = 1; print; next } on && /^      - / { on = 0; done = 1 } on' "$CI_YML"; }
I4_FAMILY="dist-\${{ runner.os }}-\${{ runner.arch }}-ghc-\${{ env.GHC_VERSION }}-\${{ hashFiles('cabal.project', 'cabal.project.freeze') }}-\${{ hashFiles('scripts/fetch-wasmtime.sh', 'scripts/fetch-sofel.sh', 'scripts/fetch-emet.sh') }}-"
I4_PR="\${{ github.event_name == 'pull_request' && format('pr-{0}-', github.event.pull_request.number) || '' }}"
I4_SAVE=$(ci_step "name: Save dist-newstyle (docs/adr/0009" | sed -n 's/^          key: //p')
if [ "$I4_SAVE" = "$I4_FAMILY$I4_PR\${{ github.sha }}" ]; then ok; else
  ng "ADR 0395 I4: the key that saves dist-newstyle is the family of main, pr-NUMBER- on a pull request, and the commit"
  printf '  got: %s\n' "$I4_SAVE"
fi
if ci_step "name: Save dist-newstyle (docs/adr/0009" | grep -qxF "        if: success() && steps.build.outputs.compiled == 'true' && (github.event_name == 'pull_request' || (github.event_name == 'push' && github.ref == 'refs/heads/main'))"; then ok; else
  ng "ADR 0395 I4: a pull request saves dist-newstyle as a push to main does, when GHC compiled"
fi
# the next push of the pull request restores its own newest, and then the
# newest of main
if ci_step "name: Restore dist-newstyle (docs/adr/0009" | grep -qxF "          key: $I4_FAMILY$I4_PR\${{ github.sha }}" &&
  [ "$(ci_step "name: Restore dist-newstyle (docs/adr/0009" | sed -n '/^          restore-keys: |$/,$p' | sed 1d | grep '^            [^ #]' | sed 's/^ *//')" = "$I4_FAMILY$I4_PR
$I4_FAMILY" ]; then ok; else
  ng "ADR 0395 I4: dist-newstyle is restored from the pull request first, then from main"
fi
# the family of main has the commit hash after it, in hexadecimal
if printf 'pr-962-\n' | grep -q '^[0-9a-f]*$'; then ng "ADR 0395 I4: pr- is not a commit hash"; else ok; fi

# the workflow that deletes the caches of pull requests runs on main's
# definition (workflow_run and pull_request_target), checks out nothing,
# and alone has actions: write (docs/adr/0395)
PRC_YML=$HERE/../../.github/workflows/pr-caches.yml
if [ -f "$PRC_YML" ] &&
  [ "$(sed -n '/^on:$/,/^[a-z]/p' "$PRC_YML" | grep -v '^ *#' | sed '$d')" = "on:
  workflow_run:
    workflows: [CI]
    types: [completed]
  pull_request_target:
    types: [closed]" ]; then ok; else
  ng "pr-caches.yml: runs when CI completes and when a pull request is closed (docs/adr/0395)"
fi
if [ -f "$PRC_YML" ] && ! grep -q 'uses:' "$PRC_YML" && ! grep -q 'github.event.pull_request.head' "$PRC_YML"; then ok; else
  ng "pr-caches.yml: checks out nothing and uses no action (docs/adr/0395)"
fi
if [ -f "$PRC_YML" ] && grep -qx 'permissions: {}' "$PRC_YML" && [ "$(grep -c 'actions: write' "$PRC_YML")" = 1 ] &&
  [ "$(grep -n 'actions: write' "$PRC_YML" | cut -d: -f2-)" = "      actions: write" ]; then ok; else
  ng "pr-caches.yml: no permission but in its job, which has actions: write (docs/adr/0395)"
fi
if [ -f "$PRC_YML" ] && grep -qF 'sh "$RUNNER_TEMP/pr-caches.sh"' "$PRC_YML" && grep -qF 'gh cache delete' "$PRC_YML" &&
  grep -qF 'contents/scripts/ci/pr-caches.sh?ref=$BRANCH' "$PRC_YML" && grep -qxF '          BRANCH: ${{ github.event.repository.default_branch }}' "$PRC_YML"; then ok; else
  ng "pr-caches.yml: deletes the caches that pr-caches.sh of the default branch writes (docs/adr/0395)"
fi
# no workflow of a pull request has actions: write: ci.yml gives it to the
# job caches, which runs on pushes to main only (docs/adr/0228)
for wf in "$HERE"/../../.github/workflows/*.yml; do
  case "$wf" in */pr-caches.yml | */release.yml | */ci.yml) continue ;; esac
  if grep -q 'actions: write' "$wf"; then ng "$(basename "$wf"): has no actions: write (docs/adr/0395)"; else ok; fi
done

# build-targets.sh: the targets of cabal build of each runner of build
bt() { sh "$HERE/build-targets.sh" "$@"; }
: >"$WORK/in"
# an executable beside golem, which only all built before root ADR 0416
printf 'cabal-version: 3.0\nname: golem-plain\n\nlibrary\n\nexecutable plain-tool\n  main-is: M.hs\n\nexecutable wasm-only\n  main-is: W.hs\n  if !arch(wasm32)\n    buildable: False\n\nExecutable golem\n  main-is: G.hs\n' >"$TS/golem-plain/golem-plain.cabal"
run bt all "$TS"
expect "build-targets: all builds everything and peg-hs" 0 "all
peg-cli:exe:peg-hs"
run bt rest "$TS"
expect "build-targets: rest builds the suites of rest, peg-hs and the executables but golem and those not buildable (root ADR 0416)" 0 "$(test_suites rest "$TS")
peg-cli:exe:peg-hs
golem-plain:exe:plain-tool"
run bt driver-a "$TS"
expect "root ADR 0416 I2: build-targets: driver-a builds the suites of driver-a" 0 "$(test_suites driver-a "$TS")"
run bt driver-b "$TS"
expect "root ADR 0416 I2: build-targets: driver-b builds the suites of driver-b" 0 "$(test_suites driver-b "$TS")"
run bt golem "$TS"
expect "build-targets: golem builds the executable golem alone" 0 "golem-cli:exe:golem"
run bt driver "$TS"
expect "build-targets: an unknown part" 2
# the runner of the environment check builds golem, as those of the outputs
# do (root ADR 0814 I1, below); the
# runners of the tests build the suites they run; none builds all, which
# cache-dist builds (docs/adr/0395, root ADR 0416, root ADR 0457)
if [ "$(matrix_rows "$CI_YML" | awk '{ print $1, $2, $8 }')" = "ubuntu-24.04 tests-driver-a driver-a
ubuntu-24.04 tests-driver-b driver-b
ubuntu-24.04 tests-driver-c driver-c
ubuntu-24.04 tests-rest-a rest-a
ubuntu-24.04 tests-rest-b rest-b
ubuntu-24.04 tests-rest-c rest-c
ubuntu-24.04 tests-rest-d rest-d
ubuntu-24.04 env golem
ubuntu-24.04-arm tests-driver-a driver-a
ubuntu-24.04-arm tests-driver-b driver-b
ubuntu-24.04-arm tests-driver-c driver-c
ubuntu-24.04-arm tests-rest-a rest-a
ubuntu-24.04-arm tests-rest-b rest-b
ubuntu-24.04-arm tests-rest-c rest-c
ubuntu-24.04-arm tests-rest-d rest-d" ]; then ok; else ng "ci.yml: the runners build their targets, and none builds all (docs/adr/0395, root ADR 0416, root ADR 0457, root ADR 0749)"; fi
if ci_step "name: cabal build (docs/adr/0395)" | grep -qF 'cabal build $(sh scripts/ci/build-targets.sh "$TARGETS")' &&
  ci_step "name: cabal build (docs/adr/0395)" | grep -qxF '          TARGETS: ${{ matrix.build }}'; then ok; else
  ng "ci.yml: cabal build builds the targets of build-targets.sh for the runner (docs/adr/0395)"
fi
if step_if 'name: golem is linked with the wasmtime of fetch-wasmtime.sh' "if: matrix.build == 'golem'"; then ok; else
  ng "ci.yml: the runners building golem check its linked wasmtime even when the cache is cold (root ADR 0581)"
fi

# same-plan.sh: the plan that the checks read is the plan of cabal build all
SP=$WORK/same-plan
mkdir -p "$SP"
printf '{"install-plan":[{"id":"a"},{"id":"b"},{"id":"c"}]}\n' >"$SP/one.json"
printf '{"install-plan":[{"id":"c"},{"id":"a"},{"id":"b"}]}\n' >"$SP/two.json"
printf '{"install-plan":[{"id":"a"},{"id":"b"}]}\n' >"$SP/short.json"
run sh "$HERE/same-plan.sh" "$SP/one.json" "$SP/two.json"
expect "same-plan: the same elements in another order" 0 ""
run sh "$HERE/same-plan.sh" "$SP/one.json" "$SP/short.json"
if [ "$CODE" = 1 ] && grep -qx '< c' "$WORK/out"; then ok; else ng "same-plan: an element missing from the second plan"; fi
run sh "$HERE/same-plan.sh" "$SP/one.json"
expect "same-plan: one plan is a usage error" 2
PLAN_STEP="name: The plan of the build is that of cabal build all (docs/adr/0395)"
if ci_step "$PLAN_STEP" | grep -qF 'cabal build -v0 --dry-run all peg-cli:exe:peg-hs' &&
  ci_step "$PLAN_STEP" | grep -qF 'sh scripts/ci/same-plan.sh "$RUNNER_TEMP/plan.json" dist-newstyle/cache/plan.json'; then ok; else
  ng "ci.yml: the plan of the build is compared with that of cabal build all (docs/adr/0395)"
fi
PLAN_AT=$(grep -n "$PLAN_STEP" "$CI_YML" | head -1 | cut -d: -f1)
DEPS_AT=$(grep -n 'run: sh scripts/ci/test-only-deps.sh' "$CI_YML" | head -1 | cut -d: -f1)
if [ -n "$PLAN_AT" ] && [ -n "$DEPS_AT" ] && [ "$PLAN_AT" -lt "$DEPS_AT" ]; then ok; else ng "ci.yml: the plan is compared before test-only-deps.sh reads it (docs/adr/0395)"; fi

# the x86-64 outputs in two runners: the artifacts that visual, verapdf,
# wasm-compare and editors-lsp use on build-outputs (ubuntu-24.04, outputs),
# every other step of the outputs on outputs-checks (docs/adr/0395)
for s in "name: Copy golem for the job editors-lsp" "name: Upload golem for the job editors-lsp" \
  "name: The PDFs of the visual regression test" "name: Upload the PDFs of the visual regression test" \
  "name: The native list of the comparison with golem.wasm" "name: Upload the native list of the comparison with golem.wasm" \
  "name: The PDFs that declare PDF/A-2a and PDF/UA-1" "name: Upload the PDFs that declare PDF/A-2a and PDF/UA-1"; do
  if step_if "$s" "if: matrix.artifacts"; then ok; else ng "ci.yml: $s on the runner of the artifacts (docs/adr/0395)"; fi
done

# ---------------------------------------------------------------- root ADR 0416
# (docs/adr/0416-shorten-the-build-of-the-pull-request-ci.md)

# I2: on each architecture of build, each suite of golem-driver runs on
# exactly one runner, and the suites are split between the two runners
# tests-driver-a and tests-driver-b. driver_legs FILE [MODULES] fails, with
# the reason on stderr, unless the matrix of build in FILE does so
driver_legs() {
  matrix_rows "$1" | awk '$3 == "true" { print $1, $2, $7 }' >"$WORK/legs" || return 1
  [ -s "$WORK/legs" ] || { echo "no runner of the tests" >&2; return 1; }
  sh "$HERE/test-suites.sh" driver ${2:+"$2"} >"$WORK/legs-driver" || return 1
  : >"$WORK/legs-runs"
  while read -r runner part suites; do
    [ "$suites" = none ] && continue
    sh "$HERE/test-suites.sh" "$suites" ${2:+"$2"} | grep '^golem-driver:' | sed "s|^|$runner $part |" >>"$WORK/legs-runs" || true
  done <"$WORK/legs"
  for runner in $(awk '{ print $1 }' "$WORK/legs" | sort -u); do
    while IFS= read -r suite; do
      n=$(awk -v r="$runner" -v s="$suite" '$1 == r && $3 == s' "$WORK/legs-runs" | wc -l | tr -d ' ')
      [ "$n" = 1 ] || { echo "$suite runs on $n runners of $runner" >&2; return 1; }
    done <"$WORK/legs-driver"
    parts=$(awk -v r="$runner" '$1 == r { print $2 }' "$WORK/legs-runs" | sort -u | tr '\n' ' ')
    [ "$parts" = "tests-driver-a tests-driver-b tests-driver-c " ] || { echo "the suites of golem-driver run on $parts on $runner" >&2; return 1; }
  done
}
run driver_legs "$CI_YML"
expect "root ADR 0416 I2: each suite of golem-driver runs on one runner of each architecture, tests-driver-a, tests-driver-b or tests-driver-c (root ADR 0749)" 0
# the inputs of the table of the ADR: a runner that drops its suites, the
# same suites on two runners
sed 's/^            suites: driver-b$/            suites: none/' "$CI_YML" >"$WORK/legs-dropped.yml"
run driver_legs "$WORK/legs-dropped.yml"
if [ "$CODE" = 1 ] && grep -q 'runs on 0 runners' "$WORK/err"; then ok; else ng "root ADR 0416 I2: a runner that drops a suite of golem-driver fails the check"; fi
sed 's/^            suites: driver-a$/            suites: driver/' "$CI_YML" >"$WORK/legs-twice.yml"
run driver_legs "$WORK/legs-twice.yml"
if [ "$CODE" = 1 ] && grep -q 'runs on 2 runners' "$WORK/err"; then ok; else ng "root ADR 0416 I2: a suite of golem-driver on two runners fails the check"; fi
# tests-driver-a, tests-driver-b and tests-driver-c run the suites as root ADR 0749 says
run test_suites driver-a
expect "root ADR 0749 I3: tests-driver-a runs golem-driver-pdf-test" 0 "golem-driver:test:golem-driver-pdf-test"
run test_suites driver-c
expect "root ADR 0749 I3: tests-driver-c runs golem-driver-cli-test" 0 "golem-driver:test:golem-driver-cli-test"
run test_suites driver-b
expect "root ADR 0749 I3: tests-driver-b runs golem-driver-page-test, golem-driver-output-test, golem-driver-global-test and golem-driver-parallel-test" 0 "golem-driver:test:golem-driver-page-test
golem-driver:test:golem-driver-output-test
golem-driver:test:golem-driver-global-test
golem-driver:test:golem-driver-parallel-test"

# I3: cache-dist builds everything and saves dist-newstyle on each
# architecture, under the key and on the condition of the runner of build
# that saved before the ADR; ci does not need it, and no runner of build
# saves dist-newstyle. cache_dist FILE fails, with the reason on stderr,
# unless FILE does so
cache_dist() {
  awk '$0 == "  cache-dist:" { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$1" >"$WORK/cd-job"
  [ -s "$WORK/cd-job" ] || { echo "no job cache-dist" >&2; return 1; }
  awk '$0 == "  ci:" { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$1" | grep '^    needs: ' >"$WORK/cd-needs" || true
  if grep -Eq '[[ ,]cache-dist([],]|$)' "$WORK/cd-needs"; then echo "ci needs cache-dist" >&2; return 1; fi
  grep -qxF '        runner: [ubuntu-24.04, ubuntu-24.04-arm]' "$WORK/cd-job" || { echo "cache-dist does not run on both architectures" >&2; return 1; }
  grep -qF 'cabal build $(sh scripts/ci/build-targets.sh all)' "$WORK/cd-job" || { echo "cache-dist does not build all" >&2; return 1; }
  awk '/^      - name: Save dist-newstyle/ { on = 1; print; next } on && /^      - / { on = 0 } on' "$WORK/cd-job" >"$WORK/cd-save"
  [ "$(sed -n 's/^          key: //p' "$WORK/cd-save")" = "$I4_FAMILY$I4_PR\${{ github.sha }}" ] || { echo "cache-dist saves under another key" >&2; return 1; }
  grep -qxF "        if: success() && steps.build.outputs.compiled == 'true' && (github.event_name == 'pull_request' || (github.event_name == 'push' && github.ref == 'refs/heads/main'))" "$WORK/cd-save" || { echo "cache-dist saves on another condition" >&2; return 1; }
  if awk '$0 == "  build:" { on = 1; next } on && /^  [a-z]/ { on = 0 } on' "$1" |
    awk '/^      - / { s = "" } { s = s $0 "\n" } /^          path: dist-newstyle$/ && s ~ /cache\/save@/ { found = 1 } END { exit !found }'; then
    echo "a runner of build saves dist-newstyle" >&2
    return 1
  fi
}
run cache_dist "$CI_YML"
expect "root ADR 0416 I3: cache-dist saves dist-newstyle as build saved it, and ci does not need it" 0
sed 's/^    needs: \[changes, scripts-linux, build, /    needs: [changes, scripts-linux, build, cache-dist, /' "$CI_YML" >"$WORK/cd-needed.yml"
run cache_dist "$WORK/cd-needed.yml"
if [ "$CODE" = 1 ] && grep -qx 'ci needs cache-dist' "$WORK/err"; then ok; else ng "root ADR 0416 I3: ci that needs cache-dist fails the check"; fi
sed "s/^        if: success() && steps.build.outputs.compiled == 'true' && /        if: success() \&\& /" "$CI_YML" >"$WORK/cd-always.yml"
run cache_dist "$WORK/cd-always.yml"
if [ "$CODE" = 1 ] && grep -qx 'cache-dist saves on another condition' "$WORK/err"; then ok; else ng "root ADR 0416 I3: a save on another condition fails the check"; fi
# cache-dist is not on the critical path of ci.yml that ci-critical-path.sh
# measures, however long it takes (ADR 0392 I1)
cp_files "$WORK/cd-path.json" "$(cp_all 5 'changes:10' 'build (a):200' 'build-outputs (a):200' 'determinism:30' 'cache-dist (ubuntu-24.04):900')"
run cpath --workflow "$CI_YML" "$WORK/cd-path.json"
expect "root ADR 0416 I3: cache-dist, which ci does not wait for, does not count in the time of the CI" 0 245

# A1: the checks of a pull request are those before the ADR. Each step
# after cabal build of build is written with the runners it runs on, the
# suites of cabal test with their runners, and the needs of ci; the list of
# the commit before the ADR is testdata. The one step more is the check of
# the plan, item 1 of the ADR. root ADR 0351 independently adds two checks:
# retain every original step, suite and architecture and add only their needs.
# The suites of golem-driver-test are those of the four suites that it was
# split into, on the same runners (root ADR 0416)
CC=$HERE/testdata/ci-checks
{
  awk -F '\t' -v OFS='\t' '$1 == "suites" && $3 == "golem-driver:test:golem-driver-test" {
      for (i = split("pdf page output cli", s, " "); i > 0; i--) print $1, $2, "golem-driver:test:golem-driver-" s[i] "-test"
      next
    } { print }' "$CC/before-0395.txt" |
    # the generated module of docs/diagnostics.md is that of golem-evaluate
    # (root ADR 0434)
    sed 's|modules/golem-driver/src/Golem/Driver/Explain/Embedded.hs|modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs|' |
    # docs/diagnostics.md is split into the documents of docs/diagnostics/,
    # and the step that checks their generated module is named after them
    sed 's|- name: Generated modules match VERSION and docs/diagnostics\.md|- name: Generated modules match VERSION and docs/diagnostics/|' |
    # Root ADR 0578 moves the EPUB inputs and their font source paths.
    sed -e 's|working-directory: modules/golem-driver/test/fixtures/|working-directory: examples/driver/|' \
        -e 's|\.\./\.\./\.\./\.\./golem-font/test/fonts/|../../../modules/golem-font/test/fonts/|g' |
    # Root ADR 0604 moves the built sample plugins into extensions/ (the [p]
    # keeps this line out of the search of root ADR 0604 I6).
    sed 's|\$GITHUB_WORKSPACE/[p]lugins/wasm/glossary\.wasm|$GITHUB_WORKSPACE/extensions/glossary.wasm|' |
    # Root ADR 0716 moves the fonts of kanikosen to samples/.
    sed 's|\.\./kanikosen/fonts/|../../../samples/kanikosen/fonts/|g' |
    # root ADR 0470 adds its bundled declaration to the same generated-file
    # comparison. Every original file and runner is retained.
    sed 's|git diff --exit-code modules/golem-driver/src/Golem/Driver/Version/Embedded\.hs modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded\.hs|& modules/golem-project/src/Golem/Project/Bibliography/Builtin/IEEE.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/Vancouver.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/Sist02.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/UnifiedLinguistics.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/APA.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/ChicagoNotesBibliography.hs modules/golem-project/src/Golem/Project/Bibliography/Builtin/ChicagoAuthorDate.hs|' |
    # root ADR 0779 adds the hyphenation patterns of golem-layout to it.
    sed 's|modules/golem-project/src/Golem/Project/Bibliography/Builtin/ChicagoAuthorDate\.hs|& modules/golem-layout/src/Golem/Layout/Hyphenation/De1996/Embedded.hs modules/golem-layout/src/Golem/Layout/Hyphenation/EnGb/Embedded.hs modules/golem-layout/src/Golem/Layout/Hyphenation/EnUs/Embedded.hs modules/golem-layout/src/Golem/Layout/Hyphenation/Es/Embedded.hs modules/golem-layout/src/Golem/Layout/Hyphenation/Fr/Embedded.hs modules/golem-layout/src/Golem/Layout/Hyphenation/It/Embedded.hs modules/golem-layout/src/Golem/Layout/Hyphenation/Nl/Embedded.hs modules/golem-layout/src/Golem/Layout/Hyphenation/Pt/Embedded.hs|' |
    # Root ADR 0829 adds the license document of the output profile.
    sed 's|modules/golem-driver/src/Golem/Driver/Version/Embedded\.hs|& modules/golem-driver/src-plugins/Golem/Driver/New/Embedded.hs|' |
    # Root ADR 0682 adds the BibTeX parser to the same generated-file check.
    sed 's|git diff --exit-code modules/golem-parser/src/Golem/Parser/Generated\.hs modules/golem-parser/test/StrippedGrammar\.hs|& modules/golem-cli/app/Golem/Cli/Bibtex/Generated.hs modules/golem-markdown/src/Golem/Markdown/Generated.hs modules/golem-markdown/src/Golem/Markdown/LaTeX/Generated.hs modules/golem-markdown/src/Golem/Markdown/TikZ/Generated.hs|' |
    # Root ADR 0856 adds the parsers of the colours of code.
    sed 's|modules/golem-markdown/src/Golem/Markdown/TikZ/Generated\.hs|& modules/golem-highlight/src/Golem/Highlight/Grammar|' |
    # golem-parser ADR 0015 adds the grammar without its %nomemo-repeat lines.
    sed 's|modules/golem-cli/app/Golem/Cli/Bibtex/Generated\.hs|& modules/golem-parser/test/MemoAllGrammar.hs|'
  # root ADR 0670 adds the job of the line-breaking proof
  # root ADR 0679 adds the job of the manuscript-conversion proof
  # Root ADR 0659 A2 adds the job that builds emet.
  # root ADR 0814 adds the job of the outputs and that of the comparison
  # with golem.wasm
  # root ADR 0883 adds the job of the module of golem import latex
  printf 'needs\t%s\n' build-outputs wasm-compare native-deps latex-import-wasm parser-fmt-proofs parser-fmt-manuscripts sample-papers line-breaking-proof manuscript-conversion-proof emet emet-sources
} | LC_ALL=C sort >"$WORK/before"
run sh "$HERE/ci-checks.sh" "$CI_YML"
# The plan and sdist checks, and the golem-color dependency check and suite,
# were added after this ADR (root ADR 0452, root ADR 0474).
# Root ADR 0481 changes only the rest invocation, retaining the original
# checks and environments. Normalize that adopted change for this old
# snapshot comparison; ci-checks.sh itself reports the real steps.
# Root ADR 0495 adds the wait for wat2wasm on the runners of the tests.
# Root ADR 0500 adds the check of the watchdog of the threaded suites of
# golem-driver. Root ADR 0523 adds golem-test-support-debug-rts-test, which
# checks root ADR 0520 I2 on the pull requests. Root ADR 0600 adds
# golem-evaluate-test, which checks its I3 on the pull requests.
# Golem-pdf ADR 0016 adds the checks of the written print PDFs.
# Root ADR 0585 adds the shaping test after generating the Japanese locales.
# Root ADR 0606 adds golem-markdown-test.
# Root ADR 0687 adds the Markdown parser suite for workspace rename plans.
# Root ADR 0642 adds the TikZ compiler suite.
# Root ADR 0702 adds the math parser suite.
# Root ADR 0795 adds the check of the shape of the grammar model and its Node.
# Root ADR 0829 adds the check of a new project for print.
# Root ADR 0832 adds the reference: its build and its artifact.
# Root ADR 0856 adds the check of the licenses and golem-highlight-test.
# Root ADR 0897 fetches shem for golem-cli-test.
grep -vF -e 'same-plan.sh' -e '(root ADR 0795)' -e '(root ADR 0829)' -e '(root ADR 0832)' -e '(root ADR 0856)' -e '(root ADR 0897)' -e 'golem-highlight:test:golem-highlight-test' -e 'cabal sdist all' -e 'color-deps.sh' -e 'golem-color:test:golem-color-test' -e 'golem-markdown:test:golem-markdown-test' -e 'golem-math:test:golem-math-test' -e 'golem-tikz:test:golem-tikz-test' -e 'bg.sh wait wabt' -e 'driver-watchdog.sh' -e 'golem-test-support:test:golem-test-support-debug-rts-test' -e 'golem-evaluate:test:golem-evaluate-test' -e 'Check the written print PDFs' -e 'Test shaping with Japanese locales' -e 'Japanese locales for tests-rest-b' "$WORK/out" |
  sed -e 's|The rest test suites of the runner (root ADR 0481)|The test suites of the runner (docs/adr/0140)|' \
      -e 's#\\n    JOBS: \${{ matrix\.suites == '\''driver-b'\'' && '\''2'\'' || '\''1'\'' }}##' \
      -e 's#cabal test --jobs="\$JOBS" #cabal test #' \
      -e 's#\\n    GOLEM_REQUIRE_LOCALES: \${{ matrix\.suites == '\''rest-b'\'' && '\''1'\'' || '\'''\'' }}##' \
      -e 's|sh scripts/ci/run-rest-suites.sh "\$SUITES"|cabal test $(sh scripts/ci/test-suites.sh "$SUITES")|' |
  LC_ALL=C sort -u >"$WORK/a1"
if [ "$CODE" = 0 ] && diff "$WORK/before" "$WORK/a1" >"$WORK/a1.diff"; then ok; else
  ng "ADR 0395 A1: the checks of a pull request are those of the commit before the ADR, on the same architectures"
  sed 's/^/  /' "$WORK/a1.diff" 2>/dev/null | head -40
fi
run sh "$HERE/ci-checks.sh" "$CC/small.yml" "$TS"
expect "ADR 0395 A1: a step is listed with the runners whose row of the matrix meets its if" 0 "$(cat "$CC/small.txt")"
run sh "$HERE/ci-checks.sh" "$CC/unknown.yml" "$TS"
if [ "$CODE" = 1 ] && grep -qF 'steps.x.outputs.y' "$WORK/err"; then ok; else ng "ADR 0395 A1: an if with a term that the list cannot decide fails"; fi

# ---------------------------------------------------------------- root ADR 0457
# (docs/adr/0457-split-the-tests-rest-runner-in-two.md)

# tests-rest is split in three runners on each architecture: rest-a runs the
# suites of REST_A of test-suites.sh and builds peg-hs, rest-c a group of measured suites, and rest-b the rest and the executables but golem. R57 is a tree of modules with
# a suite of each part, a suite of golem-driver and executables
R57=$WORK/r57/modules
mkdir -p "$R57/golem-emet" "$R57/golem-parser" "$R57/golem-pdf" "$R57/golem-driver" "$R57/golem-plain"
printf 'cabal-version: 3.0\nname: golem-emet\n\nlibrary\n\ntest-suite golem-emet-test\n  type: exitcode-stdio-1.0\n' >"$R57/golem-emet/golem-emet.cabal"
printf 'cabal-version: 3.0\nname: golem-parser\n\nlibrary\n\ntest-suite golem-parser-test\n  type: exitcode-stdio-1.0\n' >"$R57/golem-parser/golem-parser.cabal"
printf 'cabal-version: 3.0\nname: golem-pdf\n\nlibrary\n\ntest-suite golem-pdf-test\n  type: exitcode-stdio-1.0\n' >"$R57/golem-pdf/golem-pdf.cabal"
printf 'cabal-version: 3.0\nname: golem-driver\n\nlibrary\n\ntest-suite golem-driver-pdf-test\n  type: exitcode-stdio-1.0\n' >"$R57/golem-driver/golem-driver.cabal"
printf 'cabal-version: 3.0\nname: golem-plain\n\nlibrary\n\nexecutable plain-tool\n  main-is: M.hs\n\nexecutable wasm-only\n  main-is: W.hs\n  if !arch(wasm32)\n    buildable: False\n\nexecutable golem\n  main-is: G.hs\n' >"$R57/golem-plain/golem-plain.cabal"
: >"$WORK/in"
# split_rest SCRIPTS MODULES fails, with the reason on stderr, unless
# SCRIPTS/test-suites.sh puts each suite of rest of MODULES in exactly one
# rest part, and the parts together are rest (I1, I2)
split_rest() {
  sh "$1/test-suites.sh" rest "$2" | LC_ALL=C sort >"$WORK/r57-rest" || return 1
  sh "$1/test-suites.sh" rest-a "$2" >"$WORK/r57-a" || return 1
  sh "$1/test-suites.sh" rest-b "$2" >"$WORK/r57-b" || return 1
  sh "$1/test-suites.sh" rest-c "$2" >"$WORK/r57-c" || return 1
  sh "$1/test-suites.sh" rest-d "$2" >"$WORK/r57-d" || return 1
  [ -s "$WORK/r57-rest" ] || { echo "rest is empty" >&2; return 1; }
  d=$(LC_ALL=C sort "$WORK/r57-a" "$WORK/r57-b" "$WORK/r57-c" "$WORK/r57-d" | uniq -d)
  [ -z "$d" ] || { echo "in more than one rest part: $d" >&2; return 1; }
  [ "$(cat "$WORK/r57-a" "$WORK/r57-b" "$WORK/r57-c" "$WORK/r57-d" | LC_ALL=C sort)" = "$(cat "$WORK/r57-rest")" ] || { echo "the rest parts are not rest" >&2; return 1; }
}
run test_suites rest-c
expect "root ADR 0536 I1: rest-c contains the three suites selected from the timings" 0 "golem-layout:test:golem-layout-test
golem-pdf:test:golem-pdf-test
golem-test-support:test:golem-test-support-test"
run split_rest "$HERE" "$R57"
expect "root ADR 0536 I1: test-suites: each suite of rest is in exactly one rest part" 0
run test_suites rest-a "$R57"
expect "root ADR 0457 I1: test-suites: rest-a has the suites of REST_A" 0 "golem-emet:test:golem-emet-test
golem-parser:test:golem-parser-test"
run test_suites rest-b "$R57"
expect "root ADR 0536 I1: test-suites: rest-b is empty when its other suites are absent" 0 ""
run split_rest "$HERE" "$HERE/../../modules"
expect "root ADR 0457 I2: test-suites: the three parts of modules/ are rest, split without overlap" 0
run test_suites rest-a
expect "root ADR 0457 I1: tests-rest-a runs golem-emet-test, golem-parser-test and golem-typeset-test" 0 "golem-emet:test:golem-emet-test
golem-parser:test:golem-parser-test
golem-typeset:test:golem-typeset-test"
# I3: a new suite that REST_A does not list is in rest-b
printf '\ntest-suite golem-pdf-new-test\n  type: exitcode-stdio-1.0\n' >>"$R57/golem-pdf/golem-pdf.cabal"
run test_suites rest-b "$R57"
expect "root ADR 0457 I3: test-suites: a new suite not in REST_A is in rest-b" 0 "golem-pdf:test:golem-pdf-new-test"
# copies of the scripts with another REST_A: with a name in no module, and
# with a suite of golem-driver
mkdir -p "$WORK/r57/none" "$WORK/r57/driver"
sed 's/^REST_A="\(.*\)"$/REST_A="\1 golem-no-such-test"/' "$HERE/test-suites.sh" >"$WORK/r57/none/test-suites.sh"
cp "$HERE/build-targets.sh" "$WORK/r57/none/build-targets.sh"
sed 's/^REST_A="\(.*\)"$/REST_A="\1 golem-driver-pdf-test"/' "$HERE/test-suites.sh" >"$WORK/r57/driver/test-suites.sh"
if grep -q '^REST_A=".* golem-no-such-test"$' "$WORK/r57/none/test-suites.sh" &&
  grep -q '^REST_A=".* golem-driver-pdf-test"$' "$WORK/r57/driver/test-suites.sh"; then ok; else
  ng "root ADR 0457 I2: test-suites.sh has a line REST_A=\"...\""
fi
run split_rest "$WORK/r57/none" "$R57"
expect "root ADR 0457 I2: test-suites: a name of REST_A in no module leaves the three rest parts rest" 0
run split_rest "$WORK/r57/driver" "$R57"
if [ "$CODE" = 0 ] && ! grep -q '^golem-driver:' "$WORK/r57-a" "$WORK/r57-b" "$WORK/r57-c"; then ok; else
  ng "root ADR 0457 I1: test-suites: a suite of golem-driver in REST_A is in neither rest-a nor rest-b"
fi
# build_rest SCRIPTS MODULES fails, with the reason on stderr, unless the
# targets of the three rest parts of SCRIPTS/build-targets.sh together are
# those of rest, each has the suites of its part, and rest-a has peg-hs
# (I4, I5)
build_rest() {
  sh "$1/build-targets.sh" rest "$2" | LC_ALL=C sort >"$WORK/r57-brest" || return 1
  sh "$1/build-targets.sh" rest-a "$2" | LC_ALL=C sort >"$WORK/r57-ba" || return 1
  sh "$1/build-targets.sh" rest-b "$2" | LC_ALL=C sort >"$WORK/r57-bb" || return 1
  sh "$1/build-targets.sh" rest-c "$2" | LC_ALL=C sort >"$WORK/r57-bc" || return 1
  sh "$1/build-targets.sh" rest-d "$2" | LC_ALL=C sort >"$WORK/r57-bd" || return 1
  [ -s "$WORK/r57-brest" ] || { echo "rest builds nothing" >&2; return 1; }
  [ "$(LC_ALL=C sort -u "$WORK/r57-ba" "$WORK/r57-bb" "$WORK/r57-bc" "$WORK/r57-bd")" = "$(cat "$WORK/r57-brest")" ] || { echo "the four rest parts do not build what rest builds" >&2; return 1; }
  for p in a b c d; do
    sh "$1/test-suites.sh" "rest-$p" "$2" | LC_ALL=C sort >"$WORK/r57-s$p" || return 1
    [ -z "$(LC_ALL=C comm -23 "$WORK/r57-s$p" "$WORK/r57-b$p")" ] || { echo "rest-$p does not build its suites" >&2; return 1; }
  done
  grep -qx 'peg-cli:exe:peg-hs' "$WORK/r57-ba" || { echo "rest-a does not build peg-hs" >&2; return 1; }
}
run build_rest "$HERE" "$R57"
expect "root ADR 0536 I1: build-targets: the three rest parts build what rest builds" 0
run build_rest "$HERE" "$HERE/../../modules"
expect "root ADR 0457 I5: build-targets: the three rest parts of modules/ build their suites, and rest-a builds peg-hs" 0
run bt rest-a "$R57"
expect "root ADR 0457 I5: build-targets: rest-a builds the suites of rest-a and peg-hs" 0 "$(test_suites rest-a "$R57")
peg-cli:exe:peg-hs"
run bt rest-b "$R57"
expect "root ADR 0457 I4: build-targets: rest-b builds the suites of rest-b and the executables but golem and those not buildable" 0 "$(test_suites rest-b "$R57")
golem-plain:exe:plain-tool"
printf '\nexecutable plain-new-tool\n  main-is: N.hs\n' >>"$R57/golem-plain/golem-plain.cabal"
run bt rest-b "$R57"
if [ "$CODE" = 0 ] && grep -qx 'golem-plain:exe:plain-new-tool' "$WORK/out"; then ok; else ng "root ADR 0457 I4: build-targets: a new executable is built on rest-b"; fi
run bt rest-a "$R57"
if [ "$CODE" = 0 ] && ! grep -q ':exe:plain' "$WORK/out"; then ok; else ng "root ADR 0457 I4: build-targets: rest-a builds no executable but peg-hs"; fi
run build_rest "$WORK/r57/none" "$R57"
expect "root ADR 0457 I4: build-targets: a name of REST_A in no module leaves the three rest parts what rest builds" 0
# I6: the two checks of the generated modules run on tests-rest-a alone,
# which runs the suites of rest-a and builds peg-hs, on each architecture
if step_if "name: Generated parser matches the grammar" "if: matrix.tests && matrix.suites == 'rest-a'" &&
  step_if "name: Generated modules match VERSION and docs/diagnostics/" "if: matrix.tests && matrix.suites == 'rest-a'"; then ok; else
  ng "root ADR 0457 I6: ci.yml: the checks of the generated parser and modules run where suites is rest-a"
fi
if [ "$(matrix_rows "$CI_YML" | awk '$7 == "rest-a" { print $1, $2, $8 }')" = "ubuntu-24.04 tests-rest-a rest-a
ubuntu-24.04-arm tests-rest-a rest-a" ]; then ok; else ng "root ADR 0457 I6: ci.yml: suites is rest-a on tests-rest-a of each architecture alone, which builds rest-a"; fi

# ---------------------------------------------------------------- the libraries of golem-html and golem-unicode
# (docs/adr/0411 I5)

# lib_deps CABAL: the packages of the build-depends of the library of a .cabal,
# one a line
lib_deps() {
  awk '/^[^ \t-]/ { lib = ($1 == "library") } lib' "$1" |
    awk '/^[ \t]*--/ { next }
      /^[ \t]*build-depends:/ { d = 1; sub(/^[ \t]*build-depends:/, "") }
      d && /^[ \t]*[a-z-]+:/ { d = 0 }
      d { gsub(/,/, " "); for (i = 1; i <= NF; i++) if ($i ~ /^[a-z][a-z0-9-]*$/) print $i }'
}
MODULES=$HERE/../../modules
for p in golem-html golem-unicode; do
  lib_deps "$MODULES/$p/$p.cabal" >"$WORK/deps"
  if grep -q '^base$' "$WORK/deps" && ! grep -qxE 'golem-layout|golem-project' "$WORK/deps"; then ok; else
    ng "root ADR 0411 I5: the library of $p depends on neither golem-layout nor golem-project"
    sed 's/^/  /' "$WORK/deps"
  fi
done
if [ "$(lib_deps "$MODULES/golem-unicode/golem-unicode.cabal" | sort | tr '\n' ' ')" = "base containers text " ]; then ok; else
  ng "root ADR 0411 I5: the library of golem-unicode depends on base, containers and text only"
fi
# the library of golem-geometry depends on base, text and golem-length only (root ADR 0437)
if [ "$(lib_deps "$MODULES/golem-geometry/golem-geometry.cabal" | sort | tr '\n' ' ')" = "base golem-length text " ]; then ok; else
  ng "root ADR 0437: the library of golem-geometry depends on base, text and golem-length only"
fi
# the check sees a dependency of the library, and not one of a test suite
cat >"$WORK/i5.cabal" <<'EOF'
cabal-version: 3.0
name: x
library
  build-depends:
    , base  >=4.20 && <4.21
    -- , golem-project
    , golem-layout
  default-language: GHC2021
test-suite t
  build-depends: base, golem-project
EOF
if [ "$(lib_deps "$WORK/i5.cabal" | tr '\n' ' ')" = "base golem-layout " ]; then ok; else
  ng "root ADR 0411 I5: lib_deps reads the build-depends of the library only"
fi

# ---------------------------------------------------------------- the numbers in the names of tests (root ADR 0424)
# test_names_0424 ROOT: prints each name, under ROOT, of a test of the
# invariants of root ADRs 0347, 0348, 0350 and 0387 that does not start with
# "root ADR NNNN I<n>" (two or more numbers parted by ", "): the tests of
# modules/*/test, scripts/*/test.sh and .github/workflows, this file left out
test_names_0424() {
  { find "$1/modules" -path '*/test/*' -type f; find "$1/scripts" -name test.sh -type f; find "$1/.github/workflows" -type f; } 2>/dev/null |
    grep -vxF "$1/scripts/ci/test.sh" >"$WORK/names-0424-files"
  tr '\n' '\0' <"$WORK/names-0424-files" | xargs -0 grep -IhoE '([A-Za-z]+ )?ADR (0347|0348|0350|0387) [A-Z][0-9][^:"]*:?' 2>/dev/null |
    grep -vxE 'root ADR (0347|0348|0350|0387) I[0-9]+(, I[0-9]+)*:'
  tr '\n' '\0' <"$WORK/names-0424-files" | xargs -0 grep -IhoE '(write-)?notes: S[0-9][^"]*' 2>/dev/null
  return 0
}
N24=$WORK/names-0424
mkdir -p "$N24/bad/modules/golem-x/test" "$N24/bad/scripts/release" "$N24/bad/.github/workflows" "$N24/good/modules/golem-x/test" "$N24/good/scripts/release" "$N24/good/scripts/ci"
printf '%s\n' '    testCase "ADR 0350 X1, X2: print links" $ do' '    testCase "Golem ADR 0348 R5: steps" $ do' >"$N24/bad/modules/golem-x/test/Main.hs"
printf '%s\n' 'expect "notes: S1 S2 S3 the canonical status lines" 0' >"$N24/bad/scripts/release/test.sh"
printf '%s\n' '      - name: "root ADR 0348 R4: the terminal"' >"$N24/bad/.github/workflows/race.yml"
printf '%s\n' '    testCase "root ADR 0350 I1, I2, I3, I4: print links" $ do' '  testGroup "Emet REPL (Golem ADR 0348)"' '    testCase "root ADR 0347 I2: expressions" $ do' >"$N24/good/modules/golem-x/test/Main.hs"
printf '%s\n' 'expect "root ADR 0387 I1, I2, I3: notes: the canonical status lines" 0' 'ng "notes: I4 I5 the ADRs whose status changed"' >"$N24/good/scripts/release/test.sh"
printf '%s\n' 'ng "notes: S1 the names of this file are not read"' >"$N24/good/scripts/ci/test.sh"
if [ "$(test_names_0424 "$N24/bad" | LC_ALL=C sort | tr '\n' '|')" = "ADR 0350 X1, X2:|Golem ADR 0348 R5:|notes: S1 S2 S3 the canonical status lines|root ADR 0348 R4:|" ]; then ok; else
  ng "root ADR 0424 I3: the names of the old numbers are found ($(test_names_0424 "$N24/bad" | tr '\n' '|'))"
fi
if [ -z "$(test_names_0424 "$N24/good")" ]; then ok; else
  ng "root ADR 0424 I3: names of the form root ADR NNNN I<n> pass ($(test_names_0424 "$N24/good" | tr '\n' '|'))"
fi
if [ -z "$(test_names_0424 "$HERE/../..")" ]; then ok; else
  ng "root ADR 0424 I3: the tests of root ADRs 0347, 0348, 0350 and 0387 are named root ADR NNNN I<n> ($(test_names_0424 "$HERE/../.." | tr '\n' '|'))"
fi

# ---------------------------------------------------------------- フォルダ in the text users see (root ADR 0430)
# folder_0430 ROOT: the Haskell sources of ROOT/modules/*/src and
# ROOT/modules/*/app that have フォルダー, one a line
folder_0430() {
  for d in "$1"/modules/*/src "$1"/modules/*/app; do
    if [ -d "$d" ]; then find "$d" -name '*.hs' -type f; fi
  done | LC_ALL=C sort >"$WORK/folder-0430-files"
  tr '\n' '\0' <"$WORK/folder-0430-files" | xargs -0 grep -lF 'フォルダー' 2>/dev/null
  return 0
}
F30=$WORK/folder-0430
mkdir -p "$F30/bad/modules/golem-x/src/Golem" "$F30/bad/modules/golem-y/app" "$F30/good/modules/golem-x/src" "$F30/good/modules/golem-x/test"
printf '%s\n' 'm = "画像を置くフォルダー"' >"$F30/bad/modules/golem-x/src/Golem/X.hs"
printf '%s\n' 'm = "フォルダー"' >"$F30/bad/modules/golem-y/app/Main.hs"
printf '%s\n' 'm = "画像を置くフォルダ"' >"$F30/good/modules/golem-x/src/X.hs"
printf '%s\n' 'm = "フォルダー"' >"$F30/good/modules/golem-x/test/Main.hs"
printf '%s\n' 'フォルダー' >"$F30/good/modules/golem-x/src/notes.md"
if [ "$(folder_0430 "$F30/bad" | sed "s|^$F30/bad/||" | tr '\n' '|')" = "modules/golem-x/src/Golem/X.hs|modules/golem-y/app/Main.hs|" ]; then ok; else
  ng "root ADR 0430 I4: the sources of src and app with フォルダー are found ($(folder_0430 "$F30/bad" | tr '\n' '|'))"
fi
if [ -z "$(folder_0430 "$F30/good")" ]; then ok; else
  ng "root ADR 0430 I4: フォルダ, tests and files other than Haskell pass ($(folder_0430 "$F30/good" | tr '\n' '|'))"
fi
if [ -z "$(folder_0430 "$HERE/../..")" ]; then ok; else
  ng "root ADR 0430 I4: no Haskell source of modules/*/src or modules/*/app has フォルダー ($(folder_0430 "$HERE/../.." | tr '\n' '|'))"
fi

# ---------------------------------------------------------------- unsafe FFI calls (root ADR 0435)
# unsafe_ffi_0435 ROOT: checks that the unsafe foreign imports of the
# Haskell sources under ROOT/modules, as (the path of the module, the name of
# the C function), are the lines of ROOT/scripts/ci/unsafe-ffi.tsv, and
# that every foreign import says safe or unsafe. The source is read by the
# approximation of the lexer of scripts/ci/unsafe-io.sh (root ADR 0069),
# with the strings kept: comments are not declarations. The word after the
# calling convention is the safety; the last word of the string after an
# unsafe one is the C function, and a word that starts with & (the address
# of a function) is not a call. A missing or extra line, or an import with
# neither safe nor unsafe, is written to stderr, and the exit code is 1. A
# line of the list is the path, the name, the number of the reason and the
# reason, split by tabs; blank lines and lines that start with # are
# skipped.
unsafe_ffi_0435() {
  uf_root=$1
  (cd "$uf_root" && find modules -name '*.hs' -type f) | LC_ALL=C sort | while read -r f; do
    LC_ALL=C awk -v file="$f" -v q="'" '
      BEGIN {
        ident = "[A-Za-z0-9_" q "]"
        special = "[-{\"" q "]"
        symbols = "!#$%&*+./<=>?@\\^|~:-"
        depth = 0; instr = 0
      }
      # the code of a line as in scripts/ci/unsafe-io.sh, but the text of
      # the strings is kept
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
            if (k > n) {
              instr = (k == n + 2)
              out = out s
              if (!instr) out = out "\""
              break
            }
            instr = 0; out = out substr(s, 1, k); s = substr(s, k + 1)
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
              if (k == 0) { out = out s; break }
              s = substr(s, k + 3)
            } else if (substr(s, 1, 2) == "{-") { depth++; s = substr(s, 3) }
            else { out = out "{"; s = substr(s, 2) }
          } else if (c == "-") {
            match(s, /^-+/); len = RLENGTH
            nc = substr(s, len + 1, 1)
            if (len >= 2 && (pc == "" || index(symbols, pc) == 0) && (nc == "" || index(symbols, nc) == 0)) break
            out = out substr(s, 1, len); s = substr(s, len + 1)
          } else if (c == "\"") {
            instr = 1; out = out "\""; s = substr(s, 2)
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
      {
        code = lex($0)
        if (code !~ /^foreign[ \t]+import([ \t]|$)/) next
        rest = code
        sub(/^foreign[ \t]+import[ \t]*/, "", rest)
        # the calling convention, then the safety
        sub(/^[^ \t]*[ \t]*/, "", rest)
        safety = rest
        sub(/[ \t].*$/, "", safety)
        if (safety ~ /^"wrapper"/) next
        if (safety != "safe" && safety != "unsafe") { print "B\t" file ":" FNR; next }
        if (safety == "safe") next
        if (!match(rest, /"[^"]*"/)) { print "B\t" file ":" FNR; next }
        entity = substr(rest, RSTART + 1, RLENGTH - 2)
        sub(/[ \t]+$/, "", entity)
        n = split(entity, words, /[ \t]+/)
        if (n == 0) { print "B\t" file ":" FNR; next }
        if (substr(words[n], 1, 1) == "&") next
        print "U\t" file "\t" words[n]
      }
    ' "$uf_root/$f"
  done >"$WORK/unsafe-ffi-scan"
  sed -n 's/^U	//p' "$WORK/unsafe-ffi-scan" | LC_ALL=C sort -u >"$WORK/unsafe-ffi-found"
  if [ -f "$uf_root/scripts/ci/unsafe-ffi.tsv" ]; then
    grep -v -e '^#' -e '^[[:space:]]*$' "$uf_root/scripts/ci/unsafe-ffi.tsv" | cut -f1,2 | LC_ALL=C sort -u >"$WORK/unsafe-ffi-listed" || :
  else
    : >"$WORK/unsafe-ffi-listed"
  fi
  uf_status=0
  if grep -q '^B	' "$WORK/unsafe-ffi-scan"; then
    sed -n 's/^B	/unsafe-ffi: a foreign import with neither safe nor unsafe: /p' "$WORK/unsafe-ffi-scan" >&2
    uf_status=1
  fi
  LC_ALL=C comm -23 "$WORK/unsafe-ffi-found" "$WORK/unsafe-ffi-listed" | sed 's/^/unsafe-ffi: not in scripts\/ci\/unsafe-ffi.tsv: /' >&2
  LC_ALL=C comm -13 "$WORK/unsafe-ffi-found" "$WORK/unsafe-ffi-listed" | sed 's/^/unsafe-ffi: listed but not in the sources: /' >&2
  if ! cmp -s "$WORK/unsafe-ffi-found" "$WORK/unsafe-ffi-listed"; then uf_status=1; fi
  return "$uf_status"
}
: >"$WORK/in"
: >"$WORK/out"
: >"$WORK/err"
for uf_call in "golem-plugin/src/Golem/Plugin.hs golem_plugin.h golem_plugin_load" "golem-font/src/Golem/Font.hs golem_font.h golem_font_open" "golem-font/src/Golem/Font.hs golem_font.h golem_font_subset"; do
  uf_file=${uf_call%% *} uf_entity=${uf_call#* }
  if grep -qF "foreign import capi safe \"$uf_entity\"" "$HERE/../../modules/$uf_file"; then ok; else
    ng "root ADR 0435 I1: $uf_entity is a safe foreign import of modules/$uf_file"
  fi
done
run unsafe_ffi_0435 "$HERE/../.."
expect "root ADR 0435 I2, I3: the unsafe foreign imports of the repository are the lines of scripts/ci/unsafe-ffi.tsv" 0
UF=$WORK/unsafe-ffi
# uf_case SOURCE LIST: modules/x/src/X/A.hs is SOURCE and the list is LIST
uf_case() {
  rm -rf "$UF"
  mkdir -p "$UF/modules/x/src/X" "$UF/scripts/ci"
  printf '%s\n' "$1" >"$UF/modules/x/src/X/A.hs"
  printf '%s' "$2" >"$UF/scripts/ci/unsafe-ffi.tsv"
  run unsafe_ffi_0435 "$UF"
}
UF_KEPT='module X.A where

foreign import capi unsafe "x.h x_kept" c_kept :: IO ()'
UF_LINE='modules/x/src/X/A.hs	x_kept	1	it reads a value
'
uf_case "$UF_KEPT" "$UF_LINE"
expect "root ADR 0435 I2: a listed unsafe import passes" 0
uf_case "$UF_KEPT
foreign import ccall unsafe \"x.h x_added\"
  c_added :: IO ()" "$UF_LINE"
expect "root ADR 0435 I2: an unsafe import not in the list fails" 1
if grep -qxF "unsafe-ffi: not in scripts/ci/unsafe-ffi.tsv: modules/x/src/X/A.hs	x_added" "$WORK/err"; then ok; else ng "root ADR 0435 I2: the missing line is written"; fi
uf_case "$UF_KEPT" "$UF_LINE# a comment

modules/x/src/X/A.hs	x_gone	2	it is called often
"
expect "root ADR 0435 I2: a line of the list not in the sources fails" 1
if grep -qxF "unsafe-ffi: listed but not in the sources: modules/x/src/X/A.hs	x_gone" "$WORK/err"; then ok; else ng "root ADR 0435 I2: the extra line is written"; fi
if [ "$(grep -c '^unsafe-ffi:' "$WORK/err")" = 1 ]; then ok; else ng "root ADR 0435 I2: comments and blank lines of the list are skipped"; fi
uf_case 'module X.A where

foreign import ccall safe "x.h x_safe" c_safe :: IO ()' ''
expect "root ADR 0435 I2: an empty list and no unsafe import pass" 0 ""
uf_case 'module X.A where

foreign import capi unsafe "x.h &x_close" c_close :: FunPtr (Ptr X -> IO ())' ''
expect "root ADR 0435 I2: an unsafe import of the address of a function is not counted" 0 ""
uf_case 'module X.A where

-- foreign import capi unsafe "x.h x_line" c_line :: IO ()
{- foreign import capi unsafe "x.h x_block" c_block :: IO ()
foreign import capi unsafe "x.h x_nested" c_nested :: IO ()
-}
other :: String
other = "foreign import capi unsafe \"x.h x_string\""' ''
expect "root ADR 0435 I2: foreign imports in comments and strings are not counted" 0 ""
uf_case 'module X.A where

foreign import capi safe "unsafe.h unsafe_get" c_unsafeGet :: IO ()' ''
expect "root ADR 0435 I2: a safe import whose names have unsafe is not counted" 0 ""
uf_case 'module X.A where

foreign import capi "x.h x_plain" c_plain :: IO ()' ''
expect "root ADR 0435 I3: an import with neither safe nor unsafe fails" 1
if grep -qxF "unsafe-ffi: a foreign import with neither safe nor unsafe: modules/x/src/X/A.hs:3" "$WORK/err"; then ok; else ng "root ADR 0435 I3: the import is written with its line"; fi
uf_case 'module X.A where

foreign import ccall interruptible "x.h x_wait" c_wait :: IO ()' ''
expect "root ADR 0435 I3: an interruptible import fails" 1
uf_case "$UF_KEPT" "$UF_LINE"
mkdir -p "$UF/modules/x/test"
printf '%s\n' 'module Main where' '' 'foreign import capi unsafe "unistd.h sleep" c_sleep :: CUInt -> IO CUInt' >"$UF/modules/x/test/Main.hs"
run unsafe_ffi_0435 "$UF"
expect "root ADR 0435 I2: an unsafe import of a test is counted" 1
if grep -qxF "unsafe-ffi: not in scripts/ci/unsafe-ffi.tsv: modules/x/test/Main.hs	sleep" "$WORK/err"; then ok; else ng "root ADR 0435 I2: the import of the test is written"; fi

# ---------------------------------------------------------------- github-api-read.sh (root ADR 0333, root ADR 0814)
# W3, W4 and the side of the reader in W6, on a simulated clock: sleep
# moves it and never past 3600 seconds, where the timeout around a step
# would end it with 124. The fake gh answers the rate limit of CASE until
# the clock reaches its end.
RL=$WORK/rate-limits
mkdir -p "$RL/bin"
cat >"$RL/bin/sleep" <<'FAKE'
#!/bin/sh
n=$(($(cat "$RL/clock") + $1))
if [ "$n" -ge 3600 ]; then echo 3600 >"$RL/clock"; exit 124; fi
echo "$n" >"$RL/clock"
FAKE
cat >"$RL/bin/date" <<'FAKE'
#!/bin/sh
[ "$*" = +%s ] || exit 80
cat "$RL/clock"
FAKE
cat >"$RL/bin/gh" <<'FAKE'
#!/bin/sh
now=$(cat "$RL/clock")
echo "$now" >>"$RL/calls"
err() {
  code=$1 message=$2
  shift 2
  printf 'HTTP/2.0 %s failure\n' "$code"
  for h in "$@"; do printf '%s\n' "$h"; done
  printf '\n{"message":"%s"}\n' "$message"
  echo "gh: $message (HTTP $code)" >&2
  exit 1
}
case "$CASE" in
  primary) [ "$now" -ge 125 ] || err 403 'API rate limit exceeded for installation' 'X-Ratelimit-Remaining: 0' 'X-Ratelimit-Reset: 125' ;;
  retry-after) [ "$now" -ge 65 ] || err 429 'Too many requests' 'Retry-After: 65' ;;
  headerless) [ "$now" -ge 170 ] || err 403 'You have exceeded a secondary rate limit' ;;
  permanent) err 403 'Resource not accessible by integration' 'X-Ratelimit-Reset: 1000' ;;
  credentials) err 401 'Bad credentials' ;;
  missing-run) err 404 'Not Found' ;;
  long) err 403 'API rate limit exceeded for installation' 'X-Ratelimit-Remaining: 0' 'X-Ratelimit-Reset: 4000' ;;
esac
printf 'HTTP/2.0 200 OK\nContent-Type: application/json\n\nanswer\n'
FAKE
chmod +x "$RL/bin/"*
# rate_limit NAME CASE START CODE STDOUT CALLS END [SECONDS]: the reader
# started at START, with the budget SECONDS when it is given, ends with
# CODE and STDOUT at END, after calls at the times CALLS
rate_limit() {
  echo "$3" >"$RL/clock"
  : >"$RL/calls"
  : >"$WORK/in"
  run env PATH="$RL/bin:$PATH" RL="$RL" CASE="$2" GITHUB_API_READ_SECONDS="${8:-}" sh "$HERE/github-api-read.sh" repos/o/r/x
  if [ "$CODE" = "$4" ] && [ "$(cat "$WORK/out")" = "$5" ] && [ "$(tr '\n' ' ' <"$RL/calls")" = "$6 " ] && [ "$(cat "$RL/clock")" = "$7" ]; then ok; else
    ng "$1 (exit code $CODE, calls at $(tr '\n' ' ' <"$RL/calls"), ended at $(cat "$RL/clock"))"
  fi
}
rate_limit "root ADR 0333 W3: no call before the reset of the primary rate limit" primary 120 0 answer "120 126" 126
rate_limit "root ADR 0333 W3: no call before the end of Retry-After" retry-after 0 0 answer "0 65" 65
rate_limit "root ADR 0333 W3: a rate limit without headers is waited out from 60 seconds, doubled" headerless 0 0 answer "0 60 180" 180
rate_limit "root ADR 0333 W4: a 403 that is no rate limit is not asked again" permanent 0 1 "" 0 0
rate_limit "root ADR 0333 W4: a 401 is not asked again" credentials 0 1 "" 0 0
rate_limit "root ADR 0333 W4: a 404 is not asked again" missing-run 0 1 "" 0 0
rate_limit "root ADR 0333 W6: a wait that is ended from outside ends the reader" long 0 124 "" 0 3600
rate_limit "root ADR 0333 W6: a wait past the budget of the reader is not started" long 0 1 "" 0 0 3600

# ---------------------------------------------------------------- root ADR 0481
# The rest runner obtains a complete list before testing, waits for each
# cabal command and aggregates failures without changing its environment.
R481=$WORK/r481
mkdir -p "$R481/ci" "$R481/bin" "$R481/project"
if [ -f "$HERE/run-rest-suites.sh" ]; then cp "$HERE/run-rest-suites.sh" "$R481/ci/run-rest-suites.sh"; fi
printf 'test-wrapper: sentinel-wrapper\n' >"$R481/project/cabal.project.local"
cp "$R481/project/cabal.project.local" "$R481/local-before"
cat >"$R481/ci/test-suites.sh" <<'LIST'
#!/bin/sh
printf 'list %s\n' "$*" >>"$R481_DIR/events"
printf '%s' "$R481_TARGETS"
exit "$R481_LIST_STATUS"
LIST
cat >"$R481/bin/cabal" <<'CABAL'
#!/bin/sh
target=${3-}
printf 'start %s\n' "$target" >>"$R481_DIR/events"
printf 'args %s|%s|%s|%s|%s|%s|%s|%s\n' "$#" "${1-}" "${2-}" "$target" "${GOLEM_REQUIRE_EXTERNAL_TOOLS-unset}" "${GOLEM_PD_BOOKS-unset}" "${TASTY_NO_CREATE-unset}" "$PWD" >>"$R481_DIR/events"
if ! mkdir "$R481_DIR/active" 2>/dev/null; then
  echo overlap >>"$R481_DIR/events"
  exit 99
fi
if [ "$R481_DELAY" = 1 ]; then sleep 0.05; fi
rmdir "$R481_DIR/active"
printf 'end %s\n' "$target" >>"$R481_DIR/events"
[ "$#" = 3 ] && [ "${1-}" = test ] && [ "${2-}" = --jobs=1 ] || exit 98
case " $R481_FAIL_TARGETS " in *" $target "*) exit 7 ;; esac
exit 0
CABAL
chmod +x "$R481/bin/cabal" "$R481/ci/test-suites.sh"
r481_run() {
  : >"$R481/events"
  run env R481_DIR="$R481" R481_TARGETS="$R481_TARGETS" R481_LIST_STATUS="$R481_LIST_STATUS" \
    R481_DELAY="$R481_DELAY" R481_FAIL_TARGETS="$R481_FAIL_TARGETS" \
    PATH="$R481/bin:$PATH" GOLEM_REQUIRE_EXTERNAL_TOOLS=sentinel-external \
    GOLEM_PD_BOOKS=sentinel-books TASTY_NO_CREATE=sentinel-golden \
    sh -c 'cd "$R481_DIR/project" && exec sh "$R481_DIR/ci/run-rest-suites.sh" "$@"' sh "$@"
}
r481_events() {
  part=$1
  shift
  printf 'list %s\n' "$part"
  for target in "$@"; do
    printf 'start %s\nargs 3|test|--jobs=1|%s|sentinel-external|sentinel-books|sentinel-golden|%s/project\nend %s\n' "$target" "$target" "$R481" "$target"
  done
}
r481_expect() {
  if [ "$CODE" = "$2" ] && [ "$(cat "$R481/events")" = "$3" ]; then ok; else
    ng "$1"
    sed 's/^/  event: /' "$R481/events"
  fi
}
R481_LIST_STATUS=0 R481_DELAY=0 R481_FAIL_TARGETS=
R481_TARGETS=
r481_run rest-a
r481_expect "root ADR 0481 I1: an empty list runs no suite and succeeds" 0 "list rest-a"
for part in rest-a rest-b; do
  R481_TARGETS=golem-a:test:one
  r481_run "$part"
  r481_expect "root ADR 0481 I1, I5: $part runs one exact target with jobs one and its inherited environment" 0 "$(r481_events "$part" golem-a:test:one)"
done
R481_TARGETS="golem-a:test:one
golem-b:test:two"
R481_DELAY=1
r481_run rest-a
r481_expect "root ADR 0481 I1, I2: each end precedes the next start in list order" 0 "$(r481_events rest-a golem-a:test:one golem-b:test:two)"
R481_DELAY=0
R481_TARGETS="golem-a:test:one
golem-b:test:two
golem-c:test:three"
for failed in golem-a:test:one golem-b:test:two golem-c:test:three; do
  R481_FAIL_TARGETS=$failed
  r481_run rest-b
  r481_expect "root ADR 0481 I1, I3: failure of $failed retains every target and returns one" 1 "$(r481_events rest-b golem-a:test:one golem-b:test:two golem-c:test:three)"
done
R481_FAIL_TARGETS="golem-a:test:one golem-c:test:three"
r481_run rest-a
r481_expect "root ADR 0481 I3: more than one failure still runs all targets and returns one" 1 "$(r481_events rest-a golem-a:test:one golem-b:test:two golem-c:test:three)"
R481_FAIL_TARGETS=
R481_LIST_STATUS=7
r481_run rest-a
r481_expect "root ADR 0481 I4: a failing list after partial output runs no suite" 1 "list rest-a"
R481_LIST_STATUS=0
r481_run
r481_expect "root ADR 0481 I4: no argument is rejected before listing or testing" 2 ""
r481_run rest-a extra
r481_expect "root ADR 0481 I4: an extra argument is rejected before listing or testing" 2 ""
for part in driver driver-a driver-b rest all unknown ""; do
  r481_run "$part"
  r481_expect "root ADR 0481 I4: unsupported part [$part] is rejected before listing or testing" 2 ""
done
if cmp "$R481/local-before" "$R481/project/cabal.project.local" >/dev/null; then ok; else
  ng "root ADR 0481 I5: the configured test wrapper is not rewritten"
fi
R481_TARGETS="golem-a:test:one
golem-b:test:two"
R481_FAIL_TARGETS=golem-a:test:one
r481_run rest-c
r481_expect "root ADR 0536 I1: rest-c reports a failure after still running the remaining suite" 1 "$(r481_events rest-c golem-a:test:one golem-b:test:two)"
R481_FAIL_TARGETS=
R481_REST_STEP="name: The rest test suites of the runner"
R481_REST_IF="if: matrix.tests && (matrix.suites == 'rest-a' || matrix.suites == 'rest-b' || matrix.suites == 'rest-c' || matrix.suites == 'rest-d')"
R481_DRIVER_IF="if: matrix.tests && (matrix.suites == 'driver-a' || matrix.suites == 'driver-b' || matrix.suites == 'driver-c')"
if step_if "$R481_REST_STEP" "$R481_REST_IF" && step_has "$R481_REST_STEP" 'sh scripts/ci/run-rest-suites.sh "$SUITES"' &&
  step_if "$TEST_STEP" "$R481_DRIVER_IF" && step_has "$TEST_STEP" 'cabal test --jobs="$JOBS" $(sh scripts/ci/test-suites.sh "$SUITES")'; then ok; else
  ng "root ADR 0481 I6: only rest uses the serial helper and driver retains its original cabal command"
fi
for setting in 'timeout-minutes: 20' 'SUITES: ${{ matrix.suites }}' 'GOLEM_REQUIRE_EXTERNAL_TOOLS: "1"' 'GOLEM_PD_BOOKS: "1"' 'TASTY_NO_CREATE: "true"'; do
  if step_has "$R481_REST_STEP" "$setting" && step_has "$TEST_STEP" "$setting"; then ok; else
    ng "root ADR 0481 I5, I6: both test steps retain $setting"
  fi
done
if step_has "name: Rest tests keep the build plan" 'sh scripts/ci/same-plan.sh "$RUNNER_TEMP/plan.json" dist-newstyle/cache/plan.json'; then ok; else
  ng "root ADR 0481 A3: the rest test step is followed by the existing plan comparison"
fi

# A rest-only workflow proves that static coverage does not rely on a
# legacy cabal command in the driver branch to enumerate rest suites.
mkdir -p "$R481/modules/golem-emet" "$R481/modules/golem-fmt" "$R481/modules/golem-pdf"
printf 'name: golem-emet\ntest-suite golem-emet-test\n  type: exitcode-stdio-1.0\n' >"$R481/modules/golem-emet/golem-emet.cabal"
printf 'name: golem-fmt\ntest-suite golem-fmt-test\n  type: exitcode-stdio-1.0\n' >"$R481/modules/golem-fmt/golem-fmt.cabal"
printf 'name: golem-pdf\ntest-suite golem-pdf-test\n  type: exitcode-stdio-1.0\n' >"$R481/modules/golem-pdf/golem-pdf.cabal"
cat >"$R481/rest.yml" <<'YAML'
jobs:
  build:
    strategy:
      matrix:
        include:
          - runner: x
            tests: true
            suites: rest-a
          - runner: x
            tests: true
            suites: rest-b
          - runner: x
            tests: true
            suites: rest-c
          - runner: arm
            tests: true
            suites: rest-a
          - runner: arm
            tests: true
            suites: rest-b
          - runner: arm
            tests: true
            suites: rest-c
    steps:
      - id: build
        run: cabal build
      - name: Rest
        if: matrix.tests
        env:
          SUITES: ${{ matrix.suites }}
        run: sh scripts/ci/run-rest-suites.sh "$SUITES"
  ci:
    needs: [build]
YAML
run sh "$HERE/ci-checks.sh" "$R481/rest.yml" "$R481/modules"
if [ "$CODE" = 0 ] && [ "$(grep '^suites' "$WORK/out")" = "suites	arm	golem-emet:test:golem-emet-test
suites	arm	golem-fmt:test:golem-fmt-test
suites	arm	golem-pdf:test:golem-pdf-test
suites	x	golem-emet:test:golem-emet-test
suites	x	golem-fmt:test:golem-fmt-test
suites	x	golem-pdf:test:golem-pdf-test" ]; then ok; else
  ng "root ADR 0481 I6: static coverage follows a rest-only helper on both architectures"
fi
sed 's/suites: rest-a/suites: driver-a/' "$R481/rest.yml" >"$R481/driver.yml"
run sh "$HERE/ci-checks.sh" "$R481/driver.yml" "$R481/modules"
expect "root ADR 0481 I6: static coverage rejects the rest helper on a driver row" 1
sed 's|run-rest-suites.sh "$SUITES"|run-rest-suites.sh "rest-a"|' "$R481/rest.yml" >"$R481/hardcoded.yml"
run sh "$HERE/ci-checks.sh" "$R481/hardcoded.yml" "$R481/modules"
expect "root ADR 0481 I6: static coverage rejects a hardcoded rest part" 1


# ---------------------------------------------------------------- test-only-code.sh

# root ADR 0495: the public names that only the tests use (I1) and the
# modules named Internal (I5)
toc() { sh "$HERE/test-only-code.sh" "$@"; }
: >"$WORK/in"
run toc --report "$HERE/../.."
expect "root ADR 0495 I1: the report of the repository exits 0" 0
# the first list of root ADR 0502 takes its seven pairs out of the report,
# and root ADR 0504 adds fontCoordinatesFor
cat >"$WORK/toc-allowed" <<'EOF'
modules/golem-plugin/src/Golem/Plugin.hs: filterRequest
modules/golem-color/src/Golem/Color.hs: rgbToCmyk
modules/golem-color/src/Golem/Color.hs: rgb8ToCmyk8
modules/golem-color/src/Golem/Color.hs: rgb16ToCmyk16
modules/golem-evaluate/src/Golem/Evaluate/Explain.hs: lookupExplanation
modules/golem-project/src/Golem/Project.hs: loadProject
modules/golem-syntax/src/Golem/Syntax/Diagnostic.hs: preflightCodes
modules/golem-font/src/Golem/Font.hs: fontCoordinatesFor
EOF
if [ "$CODE" = 0 ] && ! grep -Fxq -f "$WORK/toc-allowed" "$WORK/out"; then ok; else
  ng "root ADR 0502 I1, root ADR 0504 I2: the report of the repository has none of the seven pairs of the first list nor fontCoordinatesFor"
fi
# root ADR 0504 I1: the list has exactly one row of Font.hs and
# fontCoordinatesFor, and its ADR is root ADR 0504
tab=$(printf '\t')
fcf="modules/golem-font/src/Golem/Font.hs${tab}fontCoordinatesFor${tab}"
if [ "$(grep -c -F "$fcf" "$HERE/test-only-code-allow.tsv")" = 1 ] &&
  [ "$(grep -c -Fx "${fcf}docs/adr/0504-keep-fontcoordinatesfor-to-check-the-instance-coordinates.md" "$HERE/test-only-code-allow.tsv")" = 1 ]; then ok; else
  ng "root ADR 0504 I1: test-only-code-allow.tsv has one row of fontCoordinatesFor, decided by root ADR 0504"
fi
# root ADR 0503 I1: no src, src-* nor app of modules/ names noFontProvider,
# but the embedded explanations made from docs/diagnostics/*.md
run git -C "$HERE/../.." grep -n noFontProvider -- 'modules/*/src*/*' 'modules/*/app/*'
if [ -z "$(grep -v '^[^:]*/Golem/Evaluate/Explain/Embedded\.hs:' "$WORK/out")" ]; then ok; else
  ng "root ADR 0503 I1: no src, src-* nor app of modules/ names noFontProvider but Embedded.hs"
fi
TC=$WORK/toc
# tc_pkg NAME DEPS MODULES: modules/NAME/NAME.cabal with a library of
# MODULES under src that depends on DEPS (lines of build-depends), and a
# test suite under test that depends on it
tc_pkg() {
  mkdir -p "$TC/modules/$1/src" "$TC/modules/$1/test"
  printf 'cabal-version: 3.0\nname: %s\nversion: 0.1.0\n\nlibrary\n  hs-source-dirs: src\n  exposed-modules: %s\n  build-depends:\n    , base\n%s\n\ntest-suite %s-test\n  hs-source-dirs: test\n  main-is: Main.hs\n  build-depends:\n    , base\n    , %s\n' \
    "$1" "$3" "$2" "$1" "$1" >"$TC/modules/$1/$1.cabal"
}
mkdir -p "$TC/modules/a/src/A"
tc_pkg a "" "A A.Internal"
tc_pkg b "    , a" "B"
tc_pkg c "" "C"
cat >"$TC/modules/a/src/A.hs" <<'EOF'
module A
  ( usedInside,
    usedByB,
    onlyRecursive,
    onlyTests,
    T (..),
    (<+>),
  )
where

-- | onlyTests in a comment is not a use
usedInside :: Int -> Int
usedInside n = n

helper :: Int -> Int
helper = usedInside

usedByB :: Int
usedByB = helper 1

onlyRecursive :: Int -> Int
onlyRecursive 0 = 0
onlyRecursive n = onlyRecursive (n - 1)

onlyTests :: String
onlyTests = "onlyRecursive in a string is not a use"

data T = T Int

(<+>) :: Int -> Int -> Int
a <+> b = a + b
EOF
printf 'module A.Internal (usedInside) where\n\nimport A (usedInside)\n' >"$TC/modules/a/src/A/Internal.hs"
printf 'module B (b) where\n\nimport A (usedByB)\n\nb :: Int\nb = usedByB\n' >"$TC/modules/b/src/B.hs"
printf 'module C (c) where\n\nc :: Int\nc = onlyTests\n\nonlyTests :: Int\nonlyTests = 0\n' >"$TC/modules/c/src/C.hs"
printf 'main = print (onlyTests, onlyRecursive 1, T 1, 1 <+> 2, b, c)\n' >"$TC/modules/a/test/Main.hs"
run toc "$TC"
expect "root ADR 0495 I1: a public name that only the tests use fails the check" 1
toc_want='modules/a/src/A.hs: <+>
modules/a/src/A.hs: T
modules/a/src/A.hs: onlyRecursive
modules/a/src/A.hs: onlyTests
modules/a/src/A/Internal.hs: module A.Internal
modules/b/src/B.hs: b
modules/c/src/C.hs: c'
if [ "$(sed -n 's/^test-only-code: //p' "$WORK/err")" = "$toc_want" ]; then ok; else
  ng "root ADR 0495 I1, I5: the names that only the tests use, the name used by a package that does not depend on it, and the module Internal are named"
fi
run toc --report "$TC"
expect "root ADR 0495 I1: --report writes the list to stdout and exits 0" 0 "$toc_want"
# the names are used inside their module, by a package that depends on
# the package, and by an executable
rm "$TC/modules/a/src/A/Internal.hs"
tc_pkg a "" "A"
cat >"$TC/modules/a/src/A.hs" <<'EOF'
module A (usedInside, usedByB, T (..), (<+>)) where

usedInside :: Int -> Int
usedInside n = n

usedByB :: Int
usedByB = usedInside 1 <+> 2

data T = T Int

(<+>) :: Int -> Int -> Int
a <+> b = a + b
EOF
printf 'module B (b, tee) where\n\nimport A (T (..), usedByB)\n\nb :: Int\nb = usedByB\n\ntee :: T\ntee = T b\n' >"$TC/modules/b/src/B.hs"
mkdir -p "$TC/modules/b/app" "$TC/modules/c/app"
printf '\nexecutable b\n  hs-source-dirs: app\n  main-is: Main.hs\n  build-depends: b\n' >>"$TC/modules/b/b.cabal"
printf 'module Main (main) where\n\nimport B (tee)\n\nmain :: IO ()\nmain = tee `seq` pure ()\n' >"$TC/modules/b/app/Main.hs"
printf '\nexecutable c\n  hs-source-dirs: app\n  main-is: Main.hs\n  build-depends: c\n' >>"$TC/modules/c/c.cabal"
printf 'module Main (main) where\n\nimport C (c)\n\nmain :: IO ()\nmain = print c\n' >"$TC/modules/c/app/Main.hs"
run toc "$TC"
expect "root ADR 0495 I1: names used inside their module, by a dependent package and by an executable pass" 0
printf 'module B (b) where\n\nimport A (usedByB)\n\nb :: Int\nb = usedByB\n' >"$TC/modules/b/src/B.hs"
printf 'module Main (main) where\n\nimport B (b)\n\nmain :: IO ()\nmain = print b\n' >"$TC/modules/b/app/Main.hs"
run toc "$TC"
expect "root ADR 0495 I1: a type that only the module that defines it uses as a constructor is named" 1
if [ "$(sed -n 's/^test-only-code: //p' "$WORK/err")" = "modules/a/src/A.hs: T" ]; then ok; else
  ng "root ADR 0495 I1: the constructor of the declaration is not a use of the type"
fi
# the module of the package name re-exports a name of another package: the
# name is not a name of this package (root ADR 0495, 実装しないこと)
printf 'module B (b, usedInside, T (..)) where\n\nimport A (T (..), usedByB, usedInside)\n\nb :: Int\nb = usedByB\n' >"$TC/modules/b/src/B.hs"
run toc "$TC"
if [ "$(sed -n 's/^test-only-code: //p' "$WORK/err")" = "modules/a/src/A.hs: T" ]; then ok; else
  ng "root ADR 0495 I1: a re-export of the names of another package is not a name of the package"
fi

# root ADR 0502: the list scripts/ci/test-only-code-allow.tsv takes the
# pairs (file, name) that an ADR made public out of the I1 report. The
# repository $TA has the package a and two ADRs.
TA=$WORK/toa
TA_LIST=$TA/scripts/ci/test-only-code-allow.tsv
mkdir -p "$TA/modules/a/src/A" "$TA/modules/a/test" "$TA/scripts/ci" "$TA/docs/adr"
: >"$TA/docs/adr/0001-one.md"
: >"$TA/docs/adr/0002-two.md"
printf 'cabal-version: 3.0\nname: a\nversion: 0.1.0\n\nlibrary\n  hs-source-dirs: src\n  exposed-modules: A\n  build-depends:\n    , base\n\ntest-suite a-test\n  hs-source-dirs: test\n  main-is: Main.hs\n  build-depends:\n    , base\n    , a\n' >"$TA/modules/a/a.cabal"
printf 'main = print unusedOne\n' >"$TA/modules/a/test/Main.hs"
printf 'module A (used, unusedOne) where\n\nused :: Int\nused = 1\n\nunusedOne :: Int\nunusedOne = used\n' >"$TA/modules/a/src/A.hs"
# ta_list ROW...: the list holds these rows, one per line
ta_list() { printf '%s\n' "$@" >"$TA_LIST"; }
T=$(printf '\t')
ta_list "modules/a/src/A.hs${T}unusedOne${T}docs/adr/0001-one.md"
run toc "$TA"
expect "root ADR 0502 I1: one unused name, its pair listed: no line and exit code 0" 0
if [ ! -s "$WORK/err" ]; then ok; else ng "root ADR 0502 I1: one unused name, its pair listed: nothing on stderr"; fi
run toc --report "$TA"
expect "root ADR 0502 I1: one unused name, its pair listed: --report writes nothing and exits 0" 0 ""
# two unused names, and the same name in two files
sed -i.bak 's/exposed-modules: A$/exposed-modules: A A.B/' "$TA/modules/a/a.cabal"
printf 'module A (used, unusedOne, unusedTwo, dup) where\n\nused :: Int\nused = 1\n\nunusedOne :: Int\nunusedOne = used\n\nunusedTwo :: Int\nunusedTwo = used\n\ndup :: Int\ndup = used\n' >"$TA/modules/a/src/A.hs"
printf 'module A.B (dup) where\n\ndup :: Int\ndup = 2\n' >"$TA/modules/a/src/A/B.hs"
ta_all='modules/a/src/A.hs: dup
modules/a/src/A.hs: unusedOne
modules/a/src/A.hs: unusedTwo
modules/a/src/A/B.hs: dup'
rm "$TA_LIST"
run toc --report "$TA"
expect "root ADR 0502 I2: without the list the report is that of root ADR 0495" 0 "$ta_all"
ta_list '# file	name	ADR' '' '# no row'
run toc --report "$TA"
expect "root ADR 0502 I2: a list of comments and empty lines leaves the report as it is" 0 "$ta_all"
run toc "$TA"
expect "root ADR 0502 I2: a list of comments only: the check fails on the four lines" 1
if [ "$(sed -n 's/^test-only-code: //p' "$WORK/err")" = "$ta_all" ]; then ok; else
  ng "root ADR 0502 I2: a list of comments only: the four lines on stderr"
fi
ta_list "modules/a/src/A.hs${T}unusedOne${T}docs/adr/0001-one.md"
run toc --report "$TA"
expect "root ADR 0502 I1, I2: two unused names, one listed: the other stays" 0 'modules/a/src/A.hs: dup
modules/a/src/A.hs: unusedTwo
modules/a/src/A/B.hs: dup'
ta_list "modules/a/src/A/B.hs${T}dup${T}docs/adr/0001-one.md"
run toc --report "$TA"
expect "root ADR 0502 I1, I2: the same name in two files, one file listed: the other file stays" 0 'modules/a/src/A.hs: dup
modules/a/src/A.hs: unusedOne
modules/a/src/A.hs: unusedTwo'
ta_list "modules/a/src/A.hs${T}unusedOne${T}docs/adr/0001-one.md,docs/adr/0002-two.md" \
  "modules/a/src/A.hs${T}unusedTwo${T}docs/adr/0002-two.md" \
  "modules/a/src/A.hs${T}dup${T}docs/adr/0001-one.md" \
  "modules/a/src/A/B.hs${T}dup${T}docs/adr/0002-two.md"
run toc --report "$TA"
expect "root ADR 0502 I3: two ADRs that both exist are no error" 0 ""
if [ ! -s "$WORK/err" ]; then ok; else ng "root ADR 0502 I3: two ADRs that both exist: nothing on stderr"; fi
run toc "$TA"
expect "root ADR 0502 I1: every unused name listed: the check passes" 0
# ta_bad NAME LINE ROW: the row at LINE of the list is wrong: with and
# without --report the check writes it, and only it, and exits 1
ta_bad() {
  for ta_mode in report check; do
    if [ "$ta_mode" = report ]; then run toc --report "$TA"; else run toc "$TA"; fi
    expect "root ADR 0502 I3: $1 ($ta_mode)" 1
    if [ "$(sed -n 's/^test-only-code: scripts\/ci\/test-only-code-allow\.tsv://p' "$WORK/err")" = "$2: $3" ]; then ok; else
      ng "root ADR 0502 I3: $1 ($ta_mode): the row on stderr"
    fi
  done
}
ta_row="modules/a/src/A.hs${T}unusedOne${T}docs/adr/0001-one.md,docs/adr/0003-none.md"
ta_list '# file	name	ADR' "$ta_row" "modules/a/src/A.hs${T}unusedTwo${T}docs/adr/0002-two.md"
ta_bad "two ADRs, one missing" 2 "$ta_row"
ta_row="modules/a/src/A.hs${T}unusedOne"
ta_list "modules/a/src/A.hs${T}unusedTwo${T}docs/adr/0002-two.md" "$ta_row"
ta_bad "a row of two columns" 2 "$ta_row"
ta_row="modules/a/src/A.hs${T}unusedOne${T}docs/adr/0001-one.md${T}more"
ta_list "$ta_row"
ta_bad "a row of four columns" 1 "$ta_row"
ta_row="modules/a/src/A.hs${T}used${T}docs/adr/0001-one.md"
ta_list "modules/a/src/A.hs${T}unusedOne${T}docs/adr/0001-one.md" "$ta_row"
ta_bad "a listed name that the product uses" 2 "$ta_row"
ta_row="modules/a/src/A.hs${T}gone${T}docs/adr/0001-one.md"
ta_list "$ta_row" "modules/a/src/A.hs${T}unusedOne${T}docs/adr/0001-one.md"
ta_bad "a listed name that the source no longer has" 1 "$ta_row"
ta_row="modules/a/src/A/C.hs${T}dup${T}docs/adr/0001-one.md"
ta_list "$ta_row"
ta_bad "a listed file that does not exist" 1 "$ta_row"

# ---------------------------------------------------------------- root ADR 0496
# The fill rules, caps, joins and colours of paths have one type each, and
# golem-typeset sees one type named Anchor (the type of golem-layout).
R496=$HERE/../../modules
R496_DRAWING=$R496/golem-pdf/src/Golem/Pdf/Drawing.hs
if [ -z "$(grep -rnE --include='*.hs' '^data (FillRule|LineCap|LineJoin)( |$)' "$R496" | grep -v '^[^:]*/golem-geometry/src/')" ]; then ok; else
  ng "root ADR 0496 I1: FillRule, LineCap and LineJoin are defined only in golem-geometry"
fi
if [ -z "$(grep -rnwE --include='*.hs' 'CapButt|CapRound|CapSquare|JoinMiter|JoinRound|JoinBevel|ppEvenOdd' "$R496")" ]; then ok; else
  ng "root ADR 0496 I1: the constructors of golem-svg and the Bool and Int fields of golem-pdf are gone"
fi
if grep -qF 'ppFillRule :: !FillRule,' "$R496_DRAWING" && grep -qF 'psCap :: !LineCap,' "$R496_DRAWING" && grep -qF 'psJoin :: !LineJoin,' "$R496_DRAWING"; then ok; else
  ng "root ADR 0496 I1: the drawing of golem-pdf holds the types of golem-geometry"
fi
if [ -z "$(grep -rnE --include='*.hs' '^data Color( |$)' "$R496/golem-svg/src")" ] && ! grep -qF '(Int, Int, Int)' "$R496_DRAWING" &&
  grep -qF 'ppFill :: !(Maybe Rgb8),' "$R496_DRAWING" && grep -qF 'psColor :: !Rgb8,' "$R496_DRAWING"; then ok; else
  ng "root ADR 0496 I2: the colours of golem-svg and of the drawing of golem-pdf are Rgb8"
fi
if [ -z "$(grep -rnE --include='*.hs' '^data Anchor( |$)' "$R496/golem-layout-spec/src")" ] &&
  [ -z "$(grep -rnE --include='*.hs' 'import Golem\.LayoutSpec.*[(,] *Anchor' "$R496/golem-typeset")" ]; then ok; else
  ng "root ADR 0496 I5: golem-layout-spec names its anchor PageAnchor and golem-typeset imports no other Anchor"
fi

# ---------------------------------------------------------------- root ADR 0500
# driver-watchdog.sh: every suite of golem-driver that imports driver-suite
# runs under watchTests 300. Each tree of testdata/driver-watchdog has a
# golem-driver.cabal with the four suites and golem-driver-global-test,
# which does not import driver-suite and is never named.
DW=$HERE/testdata/driver-watchdog
driver_watchdog() { sh "$HERE/driver-watchdog.sh" "$@"; }
# watchdog NAME CODE CABAL [SUITE...]: the exit code, and the suites on
# stderr, exactly these one per line
watchdog() {
  name=$1 code=$2 cabal=$3
  shift 3
  : >"$WORK/in"
  run driver_watchdog "$cabal"
  if [ "$CODE" != "$code" ]; then
    ng "$name (exit code $CODE, expected $code)"
    return 0
  fi
  if [ "$code" = 2 ]; then
    ok
    return 0
  fi
  printf '%s\n' "$@" | sed '/^$/d' >"$WORK/expected"
  if cmp -s "$WORK/expected" "$WORK/err"; then ok; else ng "$name (stderr is not the expected suites)"; fi
}

watchdog "root ADR 0500 I1, I2: none of the four is watched: four lines" 1 "$DW/unwatched/golem-driver.cabal" \
  golem-driver-pdf-test golem-driver-page-test golem-driver-output-test golem-driver-cli-test
watchdog "root ADR 0500 I1, I2: all four under watchTests 300: no line, and the global suite is not checked" 0 "$DW/watched/golem-driver.cabal"
watchdog "root ADR 0500 I1, I2: one suite does not call watchTests: one line" 1 "$DW/one-unwatched/golem-driver.cabal" golem-driver-output-test
watchdog "root ADR 0500 I1, I2: watchTests 60: one line" 1 "$DW/limit-60/golem-driver.cabal" golem-driver-page-test
watchdog "root ADR 0500 I1, I2: watchTests 3000 is not watchTests 300: one line" 1 "$DW/limit-3000/golem-driver.cabal" golem-driver-cli-test
watchdog "root ADR 0500 I1, I2: watchTests 300 on a line other than main =: one line" 1 "$DW/other-line/golem-driver.cabal" golem-driver-output-test
watchdog "root ADR 0500 I2: no such cabal file" 2 "$WORK/no-such.cabal"
watchdog "root ADR 0500 I1: the four suites of the repository are watched" 0 "$HERE/../../modules/golem-driver/golem-driver.cabal"
if ci_step "name: The threaded suites of golem-driver are under the watchdog (root ADR 0500)" | grep -qF 'run: sh scripts/ci/driver-watchdog.sh' &&
  [ "$(grep -n 'run: sh scripts/ci/driver-watchdog.sh' "$CI_YML" | head -1 | cut -d: -f1)" -gt "$(grep -n 'run: sh scripts/ci/test-only-deps.sh' "$CI_YML" | head -1 | cut -d: -f1)" ]; then ok; else
  ng "root ADR 0500: ci.yml runs driver-watchdog.sh in the job of test-only-deps.sh"
fi

# ---------------------------------------------------------------- root ADR 0497

# split_modules ROOT: the modules split from Golem.Eval.File,
# Golem.Project.Style and Golem.Typeset.Flow (root ADR 0497 I3). Once a
# package has a module PREFIX.X, the module PREFIX is gone from its .cabal
# and its source; every PREFIX.X declares something and re-exports no
# module; and every PREFIX.X in exposed-modules is imported by a Haskell file
# under ROOT/modules outside the source of the library (another package, or
# a test suite of the package). Each finding goes to stdout; exit code 1
# when there is one.
split_modules() {
  sm_root=$1 sm_bad=0
  for sm_pair in golem-eval:Golem.Eval.File golem-project:Golem.Project.Style golem-typeset:Golem.Typeset.Flow; do
    sm_pkg=${sm_pair%%:*} sm_prefix=${sm_pair#*:}
    sm_cabal=$sm_root/modules/$sm_pkg/$sm_pkg.cabal
    [ -f "$sm_cabal" ] || continue
    # "exposed|other MODULE" and "src DIR" of the library stanza
    awk '
      /^[^ \t-]/ { lib = ($1 == "library") ; field = ""; next }
      !lib { next }
      {
        line = $0
        if (match(line, /^[ \t]+[A-Za-z-]+:/)) {
          name = substr(line, RSTART, RLENGTH); gsub(/[ \t:]/, "", name)
          field = name; line = substr(line, RSTART + RLENGTH)
        }
        n = split(line, w, /[ \t,]+/)
        for (i = 1; i <= n; i++) {
          if (w[i] == "") continue
          if (field == "exposed-modules") print "exposed " w[i]
          else if (field == "other-modules") print "other " w[i]
          else if (field == "hs-source-dirs") print "src " w[i]
        }
      }' "$sm_cabal" >"$WORK/sm-fields"
    grep -q "^[a-z]* $sm_prefix\\." "$WORK/sm-fields" || continue
    sm_src=$(awk '$1 == "src" { print $2; exit }' "$WORK/sm-fields")
    sm_dir=$sm_root/modules/$sm_pkg/$sm_src
    sm_path=$(printf '%s' "$sm_prefix" | tr . /)
    if grep -q "^[a-z]* $sm_prefix\$" "$WORK/sm-fields" || [ -f "$sm_dir/$sm_path.hs" ]; then
      echo "root ADR 0497 I3: $sm_pkg still has $sm_prefix"
      sm_bad=1
    fi
    for sm_m in $(awk -v p="$sm_prefix." '($1 == "exposed" || $1 == "other") && index($2, p) == 1 { print $2 }' "$WORK/sm-fields"); do
      sm_file=$sm_dir/$(printf '%s' "$sm_m" | tr . /).hs
      if [ ! -f "$sm_file" ]; then
        echo "root ADR 0497 I3: $sm_m has no source"
        sm_bad=1
        continue
      fi
      # the export list, and whether a line at column 0 declares something
      awk '
        /^\{-/ && !/-\}/ { c = 1; next }
        c { if (/-\}/) c = 0; next }
        /^module / { h = 1 }
        h { print "H " $0; if ($0 ~ /^where/ || $0 ~ /[ \t)]where[ \t]*$/) h = 0; next }
        /^(import |--|\{-|[ \t]|$)/ { next }
        { print "D"; exit }' "$sm_file" >"$WORK/sm-module"
      if ! grep -q '^D$' "$WORK/sm-module"; then
        echo "root ADR 0497 I3: $sm_m declares nothing"
        sm_bad=1
      fi
      if grep '^H ' "$WORK/sm-module" | sed 's/^H //' | sed '1s/^module [^ (]*//' | grep -Eq '(^|[(,[:space:]])module[[:space:]]'; then
        echo "root ADR 0497 I3: $sm_m re-exports a module"
        sm_bad=1
      fi
      if grep -q "^exposed $sm_m\$" "$WORK/sm-fields"; then
        sm_found=$(find "$sm_root/modules" -name '*.hs' ! -path "$sm_dir/*" -exec grep -lE "^import[[:space:]]+(qualified[[:space:]]+)?$sm_m([[:space:]]|\$|\\()" {} + 2>/dev/null | head -1)
        if [ -z "$sm_found" ]; then
          echo "root ADR 0497 I3: $sm_m is exposed but only its library imports it"
          sm_bad=1
        fi
      fi
    done
  done
  return "$sm_bad"
}

: >"$WORK/in"
run split_modules "$HERE/../.."
expect "root ADR 0497 I3: the split modules of the repository" 0

# a fixture: golem-eval with Golem.Eval.File.A (exposed, imported by a test)
# and Golem.Eval.File.B (internal); sm_cabal EXPOSED OTHER writes the .cabal
# with those modules (separated by spaces)
SM=$WORK/split-modules
sm_cabal() {
  {
    printf 'cabal-version: 3.0\nname:          golem-eval\n\nlibrary\n  hs-source-dirs:   src\n  exposed-modules:\n'
    for m in $1; do printf '    %s\n' "$m"; done
    if [ -n "$2" ]; then
      printf '  other-modules:\n'
      for m in $2; do printf '    %s\n' "$m"; done
    fi
    printf '\ntest-suite golem-eval-test\n  hs-source-dirs: test\n  main-is:        Main.hs\n'
  } >"$SM/modules/golem-eval/golem-eval.cabal"
}
sm_fixture() {
  rm -rf "$SM"
  mkdir -p "$SM/modules/golem-eval/src/Golem/Eval/File" "$SM/modules/golem-eval/test"
  sm_cabal Golem.Eval.File.A Golem.Eval.File.B
  printf 'module Golem.Eval.File.A\n  ( a,\n  )\nwhere\n\nimport Golem.Eval.File.B\n\na :: Int\na = b\n' >"$SM/modules/golem-eval/src/Golem/Eval/File/A.hs"
  printf '{- | B.\n-}\nmodule Golem.Eval.File.B (b) where\n\nb :: Int\nb = 1\n' >"$SM/modules/golem-eval/src/Golem/Eval/File/B.hs"
  printf 'module Main (main) where\n\nimport Golem.Eval.File.A (a)\n\nmain :: IO ()\nmain = print a\n' >"$SM/modules/golem-eval/test/Main.hs"
}
sm_fixture
run split_modules "$SM"
expect "root ADR 0497 I3: an exposed module a test imports and an internal module pass" 0
sm_fixture
printf 'module Golem.Eval.File where\n\nx :: Int\nx = 1\n' >"$SM/modules/golem-eval/src/Golem/Eval/File.hs"
run split_modules "$SM"
expect "root ADR 0497 I3: the source of the original module is left" 1 "root ADR 0497 I3: golem-eval still has Golem.Eval.File"
sm_fixture
sm_cabal "Golem.Eval.File Golem.Eval.File.A" Golem.Eval.File.B
run split_modules "$SM"
expect "root ADR 0497 I3: the original module is left in the .cabal" 1 "root ADR 0497 I3: golem-eval still has Golem.Eval.File"
sm_fixture
printf 'module Golem.Eval.File.A\n  ( module Golem.Eval.File.B,\n  )\nwhere\n\nimport Golem.Eval.File.B\n' >"$SM/modules/golem-eval/src/Golem/Eval/File/A.hs"
run split_modules "$SM"
expect "root ADR 0497 I3: a module that only re-exports a module" 1 "root ADR 0497 I3: Golem.Eval.File.A declares nothing
root ADR 0497 I3: Golem.Eval.File.A re-exports a module"
sm_fixture
printf 'module Golem.Eval.File.A (a, module Golem.Eval.File.B) where\n\nimport Golem.Eval.File.B\n\na :: Int\na = b\n' >"$SM/modules/golem-eval/src/Golem/Eval/File/A.hs"
run split_modules "$SM"
expect "root ADR 0497 I3: a module that declares a name and re-exports a module" 1 "root ADR 0497 I3: Golem.Eval.File.A re-exports a module"
sm_fixture
rm "$SM/modules/golem-eval/test/Main.hs"
run split_modules "$SM"
expect "root ADR 0497 I3: an exposed module that only its library imports" 1 "root ADR 0497 I3: Golem.Eval.File.A is exposed but only its library imports it"
sm_fixture
sm_cabal "Golem.Eval.File.A Golem.Eval.File.B" ""
run split_modules "$SM"
expect "root ADR 0497 I3: an exposed module imported only inside its library" 1 "root ADR 0497 I3: Golem.Eval.File.B is exposed but only its library imports it"
sm_fixture
rm "$SM/modules/golem-eval/src/Golem/Eval/File/B.hs"
run split_modules "$SM"
expect "root ADR 0497 I3: a module of the .cabal without its source" 1 "root ADR 0497 I3: Golem.Eval.File.B has no source"

# ---------------------------------------------------------------- root ADR 0615

# "module NAME" and "src DIR" of the library stanza of a .cabal; an if or
# an else line ends the field before it
vc_fields() {
  awk '
    /^[^ \t-]/ { lib = ($1 == "library"); field = ""; next }
    !lib { next }
    /^[ \t]*--/ { next }
    /^[ \t]+(if|else)([ \t]|$)/ { field = ""; next }
    {
      line = $0
      if (match(line, /^[ \t]+[A-Za-z-]+:/)) {
        name = substr(line, RSTART, RLENGTH); gsub(/[ \t:]/, "", name)
        field = name; line = substr(line, RSTART + RLENGTH)
      }
      n = split(line, w, /[ \t,]+/)
      for (i = 1; i <= n; i++) {
        if (w[i] == "") continue
        if (field == "exposed-modules" || field == "other-modules") print "module " w[i]
        else if (field == "hs-source-dirs") print "src " w[i]
      }
    }' "$1"
}

# the Golem.Eval. modules a Haskell file imports, one a line, sorted
vc_imports() {
  grep -E '^import[[:space:]]+(qualified[[:space:]]+)?Golem\.Eval\.' "$1" |
    sed -E 's/^import[[:space:]]+(qualified[[:space:]]+)?//; s/[^A-Za-z0-9_.].*$//' | LC_ALL=C sort -u
}

# vc_check INVARIANT FILE: one line for each import of FILE outside the list
vc_check() {
  for vc_i in $(vc_imports "$2"); do
    case " $vc_list " in
      *" $vc_i "*) ;;
      *)
        echo "root ADR 0615 $1: ${2#"$vc_root"/} imports $vc_i"
        vc_bad=1
        ;;
    esac
  done
}

# eval_value_core ROOT: the value core of golem-eval stays fenced (root ADR
# 0615). Every module of the list is in the library of golem-eval.cabal and
# has a source (I1); the sources of the list import no other Golem.Eval.
# module (I2); the sources of every hs-source-dirs of the libraries of
# golem-emet and golem-plugin, those under an if included, import no
# Golem.Eval. module outside the list (I3). Each finding is one line on
# stdout; exit code 1 when there is one (I4).
eval_value_core() {
  vc_root=$1 vc_bad=0
  vc_list="Golem.Eval.Value Golem.Eval.Builtin Golem.Eval.LiteralChecks Golem.Eval.Number Golem.Eval.Functions Golem.Eval.Expr Golem.Eval.Analysis"
  vc_eval=$vc_root/modules/golem-eval/golem-eval.cabal
  vc_fields "$vc_eval" >"$WORK/vc-eval"
  for vc_m in $vc_list; do
    if ! grep -qxF "module $vc_m" "$WORK/vc-eval"; then
      echo "root ADR 0615 I1: $vc_m is not in golem-eval.cabal"
      vc_bad=1
    fi
    vc_file=
    for vc_d in $(awk '$1 == "src" { print $2 }' "$WORK/vc-eval"); do
      vc_f=$vc_root/modules/golem-eval/$vc_d/$(printf '%s' "$vc_m" | tr . /).hs
      if [ -f "$vc_f" ]; then vc_file=$vc_f; break; fi
    done
    if [ -z "$vc_file" ]; then
      echo "root ADR 0615 I1: $vc_m has no source"
      vc_bad=1
      continue
    fi
    vc_check I2 "$vc_file"
  done
  for vc_pkg in golem-emet golem-plugin; do
    vc_cabal=$vc_root/modules/$vc_pkg/$vc_pkg.cabal
    [ -f "$vc_cabal" ] || continue
    for vc_d in $(vc_fields "$vc_cabal" | awk '$1 == "src" { print $2 }' | sort -u); do
      [ -d "$vc_root/modules/$vc_pkg/$vc_d" ] || continue
      for vc_f in $(find "$vc_root/modules/$vc_pkg/$vc_d" -name '*.hs' | LC_ALL=C sort); do
        vc_check I3 "$vc_f"
      done
    done
  done
  return "$vc_bad"
}

# tests of eval_value_core (root ADR 0615): the repository, then a fixture
# with the seven modules of the value core, four modules outside it,
# golem-emet (a library and a test suite) and golem-plugin (a
# library with a directory under a flag)
: >"$WORK/in"
run eval_value_core "$HERE/../.."
expect "root ADR 0615 I1, I2, I3, I4: the repository keeps the value core fenced" 0 ""
VC=$WORK/value-core
vc_core="Golem.Eval.Value Golem.Eval.Builtin Golem.Eval.LiteralChecks Golem.Eval.Number Golem.Eval.Functions Golem.Eval.Expr Golem.Eval.Analysis"
vc_cabal() { # MODULES: the .cabal of golem-eval with MODULES in its library
  {
    printf 'cabal-version: 3.0\nname:          golem-eval\n\nlibrary\n  hs-source-dirs:   src\n  exposed-modules:\n'
    for m in $1; do printf '    %s\n' "$m"; done
    printf '  other-modules:    Golem.Eval.Settings\n  build-depends:    base\n\ntest-suite golem-eval-test\n  hs-source-dirs: test\n  main-is:        Main.hs\n'
  } >"$VC/modules/golem-eval/golem-eval.cabal"
}
vc_module() { # DIR MODULE IMPORTS...: a source of MODULE under DIR
  vc_dir=$1 vc_m=$2
  shift 2
  vc_file=$vc_dir/$(printf '%s' "$vc_m" | tr . /).hs
  mkdir -p "$(dirname "$vc_file")"
  {
    printf 'module %s (x) where\n\n' "$vc_m"
    for i in "$@"; do printf '%s\n' "$i"; done
    printf '\nx :: Int\nx = 1\n'
  } >"$vc_file"
}
vc_fixture() {
  rm -rf "$VC"
  mkdir -p "$VC/modules/golem-eval" "$VC/modules/golem-emet" "$VC/modules/golem-plugin"
  vc_cabal "$vc_core Golem.Eval.File.Context Golem.Eval.File.Block Golem.Eval.PdfStatic"
  for m in $vc_core; do vc_module "$VC/modules/golem-eval/src" "$m" 'import Data.Text (Text)'; done
  vc_module "$VC/modules/golem-eval/src" Golem.Eval.Expr 'import Golem.Eval.Value' 'import qualified Golem.Eval.Number as N' 'import Golem.Eval.Builtin qualified as B'
  for m in Golem.Eval.File.Context Golem.Eval.File.Block Golem.Eval.PdfStatic Golem.Eval.Settings; do
    vc_module "$VC/modules/golem-eval/src" "$m" 'import Golem.Eval.Expr'
  done
  printf 'cabal-version: 3.0\nname:          golem-emet\n\nlibrary\n  hs-source-dirs:   src\n  exposed-modules:  Golem.Emet\n  build-depends:    golem-eval\n\ntest-suite golem-emet-test\n  hs-source-dirs: test\n  main-is:        Main.hs\n' >"$VC/modules/golem-emet/golem-emet.cabal"
  vc_module "$VC/modules/golem-emet/src" Golem.Emet 'import Golem.Eval.Expr (evalExpr)' 'import qualified Golem.Eval.Functions'
  vc_module "$VC/modules/golem-emet/test" Main 'import Golem.Eval.Analysis'
  printf 'cabal-version: 3.0\nname:          golem-plugin\n\nflag wasm\n  default: False\n\nlibrary\n  hs-source-dirs:   src\n  exposed-modules:  Golem.Plugin\n                    Golem.Plugin.Lock\n  build-depends:    golem-eval\n  if flag(wasm)\n    hs-source-dirs: wasm\n    other-modules:  Golem.Plugin.Wasm\n  else\n    cpp-options:    -DNO_WASM\n\ntest-suite golem-plugin-test\n  hs-source-dirs: test\n  main-is:        Main.hs\n' >"$VC/modules/golem-plugin/golem-plugin.cabal"
  vc_module "$VC/modules/golem-plugin/src" Golem.Plugin 'import Golem.Eval.Value (Value (..))'
  vc_module "$VC/modules/golem-plugin/src" Golem.Plugin.Lock
  vc_module "$VC/modules/golem-plugin/wasm" Golem.Plugin.Wasm 'import Golem.Eval.Number'
}
vc_fixture
run eval_value_core "$VC"
expect "root ADR 0615 I1, I2, I3, I4: a fixture whose value core is fenced" 0 ""
vc_fixture
vc_module "$VC/modules/golem-emet/src" Golem.Emet
vc_module "$VC/modules/golem-plugin/src" Golem.Plugin
vc_module "$VC/modules/golem-plugin/wasm" Golem.Plugin.Wasm
run eval_value_core "$VC"
expect "root ADR 0615 I3, I4: golem-emet and golem-plugin import no Golem.Eval module" 0 ""
vc_fixture
vc_module "$VC/modules/golem-eval/src" Golem.Eval.Value 'import Golem.Eval.File.Context (Ctx)'
run eval_value_core "$VC"
expect "root ADR 0615 I2, I4: Golem.Eval.Value imports Golem.Eval.File.Context" 1 "root ADR 0615 I2: modules/golem-eval/src/Golem/Eval/Value.hs imports Golem.Eval.File.Context"
vc_fixture
vc_module "$VC/modules/golem-eval/src" Golem.Eval.Expr 'import Golem.Eval.Value' 'import qualified Golem.Eval.Settings as S'
run eval_value_core "$VC"
expect "root ADR 0615 I2, I4: Golem.Eval.Expr imports qualified Golem.Eval.Settings" 1 "root ADR 0615 I2: modules/golem-eval/src/Golem/Eval/Expr.hs imports Golem.Eval.Settings"
vc_fixture
vc_module "$VC/modules/golem-emet/src" Golem.Emet 'import Golem.Eval.File.Block qualified'
run eval_value_core "$VC"
expect "root ADR 0615 I3, I4: golem-emet imports Golem.Eval.File.Block qualified after the name" 1 "root ADR 0615 I3: modules/golem-emet/src/Golem/Emet.hs imports Golem.Eval.File.Block"
vc_fixture
vc_module "$VC/modules/golem-plugin/wasm" Golem.Plugin.Wasm 'import Golem.Eval.PdfStatic'
run eval_value_core "$VC"
expect "root ADR 0615 I3, I4: a source directory of golem-plugin under a flag imports Golem.Eval.PdfStatic" 1 "root ADR 0615 I3: modules/golem-plugin/wasm/Golem/Plugin/Wasm.hs imports Golem.Eval.PdfStatic"
vc_fixture
vc_cabal "Golem.Eval.Value Golem.Eval.Builtin Golem.Eval.LiteralChecks Golem.Eval.Number Golem.Eval.Functions Golem.Eval.Expr Golem.Eval.File.Context Golem.Eval.File.Block Golem.Eval.PdfStatic"
run eval_value_core "$VC"
expect "root ADR 0615 I1, I4: Golem.Eval.Analysis is only taken out of the .cabal" 1 "root ADR 0615 I1: Golem.Eval.Analysis is not in golem-eval.cabal"
vc_fixture
rm "$VC/modules/golem-eval/src/Golem/Eval/Analysis.hs"
run eval_value_core "$VC"
expect "root ADR 0615 I1, I4: only the source of Golem.Eval.Analysis is removed" 1 "root ADR 0615 I1: Golem.Eval.Analysis has no source"
vc_fixture
vc_module "$VC/modules/golem-eval/src" Golem.Eval.Value 'import Golem.Eval.File.Context (Ctx)'
vc_module "$VC/modules/golem-emet/src" Golem.Emet 'import Golem.Eval.File.Block qualified'
run eval_value_core "$VC"
expect "root ADR 0615 I2, I3, I4: one finding of I2 and one of I3" 1 "root ADR 0615 I2: modules/golem-eval/src/Golem/Eval/Value.hs imports Golem.Eval.File.Context
root ADR 0615 I3: modules/golem-emet/src/Golem/Emet.hs imports Golem.Eval.File.Block"
vc_fixture
vc_module "$VC/modules/golem-emet/test" Main 'import Golem.Eval.File.Context'
run eval_value_core "$VC"
expect "root ADR 0615 I3, I4: a test of golem-emet imports Golem.Eval.File.Context" 0 ""

# ---------------------------------------------------------------- root ADR 0521
# golem-cli-test and golem-driver-pdf-test run their whole tree one test at
# a time, under the watchdog, as golem-emet-test does (root ADR 0207)
for nt in modules/golem-cli/test/Main.hs modules/golem-driver/test/PdfMain.hs; do
  if grep -qF 'watchTests 300 (localOption (NumThreads 1) tests)' "$HERE/../../$nt"; then ok; else
    ng "root ADR 0521 I1: $nt runs watchTests 300 (localOption (NumThreads 1) tests)"
  fi
done

# ---------------------------------------------------------------- root ADR 0523
# debug-rts.sh: the suites under the watchdog, linked with the debug RTS in
# debug-rts-nightly.yml alone, and golem without it (root ADR 0520, root
# ADR 0523)
D523=$WORK/d523
mkdir -p "$D523"
: >"$WORK/in"
run sh "$HERE/debug-rts.sh" suites
expect "root ADR 0523: the suites under the watchdog and the suite of root ADR 0520 I1" 0 "golem-cli:test:golem-cli-test
golem-driver:test:golem-driver-cli-test
golem-driver:test:golem-driver-output-test
golem-driver:test:golem-driver-page-test
golem-driver:test:golem-driver-parallel-test
golem-driver:test:golem-driver-pdf-test
golem-emet:test:golem-emet-test
golem-test-support:test:golem-test-support-debug-rts-test
golem-test-support:test:golem-test-support-test"
run sh "$HERE/debug-rts.sh" config
expect "root ADR 0523: the flag debug-rts of the four packages in cabal.project.local" 0 "-- written by scripts/ci/debug-rts.sh (root ADR 0523)
package golem-cli
  flags: +debug-rts
package golem-driver
  flags: +debug-rts
package golem-emet
  flags: +debug-rts
package golem-test-support
  flags: +debug-rts"
# Each Cabal test-suite has its own entry point. Resolve its source dirs
# from the suite and its common stanzas before checking that entry point.
watchdog_targets() {
  for cabal_file in "$1"/*/*.cabal; do
    cabal_dir=${cabal_file%/*}
    entries=$(awk '
      function source_dirs(stanza,   fields, i, n, dirs) {
        dirs = sources[stanza]
        n = split(imports[stanza], fields, /[ ,\t]+/)
        for (i = 1; i <= n; i++)
          if (fields[i] != "") dirs = dirs " " source_dirs("common " fields[i])
        return dirs
      }
      { sub(/[ \t]+--.*/, "") }
      /^[ \t]*(--|$)/ { next }
      /^[^ \t]/ {
        stanza = tolower($1) " " $2
        if (tolower($1) == "name:") package = $2
        if (tolower($1) == "test-suite") suites[++count] = $2
        next
      }
      {
        line = $0
        sub(/^[ \t]+/, "", line)
        colon = index(line, ":")
        if (!colon) next
        field = tolower(substr(line, 1, colon - 1))
        value = substr(line, colon + 1)
        sub(/^[ \t]+/, "", value)
        sub(/[ \t]+$/, "", value)
        if (field == "main-is") {
          gsub(/^"|"$/, "", value)
          main[stanza] = value
        }
        if (field == "hs-source-dirs") sources[stanza] = sources[stanza] " " value
        if (field == "import") imports[stanza] = imports[stanza] " " value
      }
      END {
        for (i = 1; i <= count; i++) {
          test = "test-suite " suites[i]
          if (main[test] == "") continue
          dirs = source_dirs(test)
          gsub(/[,\t]/, " ", dirs)
          print package ":test:" suites[i] "|" main[test] "|" dirs
        }
      }
    ' "$cabal_file") || return 1
    printf '%s\n' "$entries" | while IFS='|' read -r target entry dirs; do
      [ -n "$entry" ] || continue
      # Cabal defaults to the package directory without hs-source-dirs.
      set -- $dirs
      [ "$#" -gt 0 ] || set -- .
      for dir do
        source=$cabal_dir/$dir/$entry
        [ -f "$source" ] || continue
        # Consume the entire stream so that sed never writes to a closed pipe.
        if grep -vE '^[[:space:]]*(--|import[[:space:]])' "$source" |
          sed -E 's/"([^"\\]|\\.)*"//g; s/[[:space:]]+--.*$//' |
          grep -E '(^|[^[:alnum:]_])watchTests([[:space:]($]|$)' >/dev/null; then
          printf '%s\n' "$target"
        fi
        break
      done
    done
  done
}

# The debug-RTS test suite runs the watchdog only in its child process.
# Its inclusion is explicit, independently of how that child is built.
nightly_targets() {
  watched=$(watchdog_targets "$1") || return 1
  printf '%s\n' "$watched" 'golem-test-support:test:golem-test-support-debug-rts-test' | LC_ALL=C sort -u
}

fixture "root ADR 0529 I1: find the nightly suites by their Cabal entry points" nightly_targets "$HERE/../../modules"
run sh "$HERE/debug-rts.sh" suites
expect "root ADR 0529 I1: the nightly list equals the watched suites and the thread-list suite" 0 "$(cat "$WORK/fixture.log")"

mkdir -p "$D523/modules/p/tests"
cat >"$D523/modules/p/p.cabal" <<'EOF'
name: p
common tests
  hs-source-dirs: tests
test-suite watched
  import: tests
  main-is: Main.hs
test-suite import-only
  import: tests
  main-is: ImportOnly.hs
test-suite new-watched
  hs-source-dirs: tests
  main-is: Main.hs
EOF
printf '%s\n' 'main = defaultMain (watchTests 300 tests)' >"$D523/modules/p/tests/Main.hs"
printf '%s\n' 'import Golem.TestSupport.Watchdog (watchTests)' 'main = putStrLn "watchTests does not run"' >"$D523/modules/p/tests/ImportOnly.hs"
run watchdog_targets "$D523/modules"
expect "root ADR 0529 I1: an extra watched suite in the same package has its own target" 0 "p:test:watched
p:test:new-watched"
run sh "$HERE/debug-rts.sh" other
expect "root ADR 0523: an unknown command" 2
# stanzas: -debug of a component, of a common section that it imports, and
# the if lines around it
printf '%s\n' 'name: p' 'flag debug-rts' '  default: False' 'common w' '  ghc-options: -Wall' 'common s' '  if flag(debug-rts)' '    ghc-options: -debug' 'library' '  import: w' '  ghc-options: -Wall' 'executable e' '  import: w' '  if !arch(wasm32)' '    ghc-options: -threaded' '  -- -debug in a comment' 'test-suite a' '  import: w' '  import: s' 'test-suite b' '  import: w, s' 'test-suite c' '  if !arch(wasm32)' '    ghc-options: -threaded' '  if flag(debug-rts)' '    ghc-options: -debug' '  else' '    ghc-options: -debugger' 'test-suite d' '  ghc-options: -threaded -debug' >"$D523/p.cabal"
run sh "$HERE/debug-rts.sh" stanzas "$D523/p.cabal"
expect "root ADR 0523: the components with -debug and their conditions" 0 "test-suite a|flag(debug-rts)
test-suite b|flag(debug-rts)
test-suite c|flag(debug-rts)
test-suite d|"
printf '%s\n' 'name: q' 'executable golem' '  ghc-options: -threaded' '  if flag(debug-rts)' '    ghc-options: -debug' >"$D523/q.cabal"
run sh "$HERE/debug-rts.sh" stanzas "$D523/q.cabal"
expect "root ADR 0523: an executable with -debug under the flag" 0 "executable golem|flag(debug-rts)"
run sh "$HERE/debug-rts.sh" stanzas "$D523/none.cabal"
expect "root ADR 0523: no .cabal file" 1
# the .cabal files of the repository: no library nor executable has
# -debug, whatever the flags (I1); the test-suite sections of the suites of
# debug-rts.sh have it under the flag debug-rts, and no other has it (I2)
fixture "root ADR 0523: the components with -debug in modules/" sh -c 'sh "$1/debug-rts.sh" stanzas "$1"/../../modules/*/*.cabal >"$2"' sh "$HERE" "$D523/stanzas"
if grep -qE '^(library|executable|foreign-library)' "$D523/stanzas"; then
  ng "root ADR 0523 I1: no library nor executable of modules/ has -debug"
  sed 's/^/  /' "$D523/stanzas"
else ok; fi
if [ "$(sort "$D523/stanzas")" = "$(sh "$HERE/debug-rts.sh" suites | sed 's/^.*:test:\(.*\)$/test-suite \1|flag(debug-rts)/' | sort)" ]; then ok; else
  ng "root ADR 0523 I2: the suites of debug-rts.sh, and they alone, have -debug under the flag debug-rts"
  sed 's/^/  /' "$D523/stanzas"
fi
# check: the RTS way of +RTS --info, of a fake golem and fake suites
fake_rts() { # fake_rts NAME WAY
  {
    echo '#!/bin/sh'
    echo '[ "$*" = "+RTS --info -RTS" ] || exit 9'
    echo "echo ' [(\"GHC RTS\", \"YES\")'"
    echo "echo ' ,(\"RTS way\", \"$2\")'"
    echo "echo ' ,(\"Host platform\", \"x86_64-unknown-linux\")]'"
  } >"$D523/$1"
  chmod +x "$D523/$1"
}
fake_rts golem rts_thr
fake_rts suite-a rts_thr_debug
fake_rts suite-b rts_debug
fake_rts golem-debug rts_thr_debug
fake_rts suite-c rts_thr
printf '#!/bin/sh\necho no info\n' >"$D523/noinfo"
chmod +x "$D523/noinfo"
run sh "$HERE/debug-rts.sh" way "$D523/suite-a"
expect "root ADR 0523: the RTS way of +RTS --info" 0 "rts_thr_debug"
run sh "$HERE/debug-rts.sh" way "$D523/noinfo"
expect "root ADR 0523: a program without the RTS way" 1
run sh "$HERE/debug-rts.sh" check "$D523/golem" "$D523/suite-a" "$D523/suite-b"
expect "root ADR 0523 I1, I2: golem without the debug RTS and the suites with it" 0 "$D523/golem: rts_thr
$D523/suite-a: rts_thr_debug
$D523/suite-b: rts_debug"
run sh "$HERE/debug-rts.sh" check "$D523/golem-debug" "$D523/suite-a"
expect "root ADR 0523 I1: golem linked with the debug RTS fails" 1
if grep -qxF "root ADR 0523 I1: $D523/golem-debug is linked with the debug RTS (rts_thr_debug)" "$WORK/err"; then ok; else ng "root ADR 0523 I1: the check names golem linked with the debug RTS"; fi
run sh "$HERE/debug-rts.sh" check "$D523/golem" "$D523/suite-a" "$D523/suite-c"
expect "root ADR 0523 I2: a suite linked without the debug RTS fails" 1
if grep -qxF "root ADR 0523 I2: $D523/suite-c is not linked with the debug RTS (rts_thr)" "$WORK/err"; then ok; else ng "root ADR 0523 I2: the check names the suite linked without the debug RTS"; fi
run sh "$HERE/debug-rts.sh" check "$D523/golem" "$D523/noinfo"
expect "root ADR 0523 I2: a suite without the RTS way fails" 1
run sh "$HERE/debug-rts.sh" check "$D523/golem"
expect "root ADR 0523: check needs a suite" 2
# the pull requests never build with the flag (I3): ci.yml has neither
# debug-rts nor -debug, and the nightly workflow does not run on them
if grep -nE 'debug-rts|(^|[ :"])-debug([ "]|$)' "$CI_YML"; then
  ng "root ADR 0523 I3: ci.yml builds nothing with the flag debug-rts nor -debug"
else ok; fi
NIGHTLY=$HERE/../../.github/workflows/debug-rts-nightly.yml
if [ -f "$NIGHTLY" ] && [ "$(awk '/^on:/ { on = 1; next } on && /^[^ #]/ { on = 0 } on && /^  [a-z_]+:/ { sub(/^  /, ""); sub(/:.*/, ""); print }' "$NIGHTLY" | sort | tr '\n' ' ')" = "schedule workflow_dispatch " ]; then ok; else
  ng "root ADR 0523 I3: debug-rts-nightly.yml runs on schedule and workflow_dispatch alone"
fi
run grep -F 'cabal test --jobs=1 $(sh scripts/ci/debug-rts.sh suites)' "$NIGHTLY"
expect "root ADR 0523: all debug RTS suites run one at a time" 0
# the nightly workflow: the flag of debug-rts.sh, the check of the RTS
# ways, no limit of the suites, both architectures, and the logs kept
for want in 'sh scripts/ci/debug-rts.sh config >> cabal.project.local' 'sh scripts/ci/debug-rts.sh check' 'SUITE_LIMITS: ""' 'runner: ubuntu-24.04' 'runner: ubuntu-24.04-arm' 'actions/upload-artifact@'; do
  if [ -f "$NIGHTLY" ] && grep -qF -- "$want" "$NIGHTLY"; then ok; else
    ng "root ADR 0523: debug-rts-nightly.yml has $want"
  fi
done
# the stop of a suite: 1200 seconds in the step of the debug suites of the
# nightly workflow (root ADR 0705 I1), the default 600 seconds in ci.yml,
# which never passes SUITE_TIMEOUT (I2). nightly_timeout FILE prints the
# SUITE_TIMEOUT of the step "The suites with the debug RTS"
nightly_timeout() {
  awk '/^      - name: / { step = index($0, "The suites with the debug RTS") > 0; next }
    step && /^          SUITE_TIMEOUT:/ { v = $2; gsub(/"/, "", v); print v }' "$1"
}
D705=$WORK/adr0705
mkdir -p "$D705"
if [ -f "$NIGHTLY" ] && [ "$(nightly_timeout "$NIGHTLY")" = 1200 ]; then ok; else
  ng "root_adr0705_i1_nightly_timeout: debug-rts-nightly.yml passes SUITE_TIMEOUT 1200 to the debug suites"
fi
grep -v '^          SUITE_TIMEOUT:' "$NIGHTLY" >"$D705/none.yml"
if [ -z "$(nightly_timeout "$D705/none.yml")" ]; then ok; else
  ng "root_adr0705_i1_nightly_timeout: a workflow without SUITE_TIMEOUT fails the check"
fi
sed 's/^\(          SUITE_TIMEOUT:\).*/\1 "600"/' "$NIGHTLY" >"$D705/600.yml"
if [ "$(nightly_timeout "$D705/600.yml")" != 1200 ]; then ok; else
  ng "root_adr0705_i1_nightly_timeout: a workflow with SUITE_TIMEOUT 600 fails the check"
fi
if grep -n 'SUITE_TIMEOUT' "$CI_YML"; then
  ng "root_adr0705_i2_pr_timeout: ci.yml does not pass SUITE_TIMEOUT"
else ok; fi
{ cat "$CI_YML"; printf '          SUITE_TIMEOUT: "1200"\n'; } >"$D705/ci.yml"
if grep -q 'SUITE_TIMEOUT' "$D705/ci.yml"; then ok; else
  ng "root_adr0705_i2_pr_timeout: a ci.yml that passes SUITE_TIMEOUT fails the check"
fi

# root ADR 0604: the samples of Emet and the plugins are in extensions/.
# I6: no path points at the old functions/ and plugins/ of the root; the
# records that are never changed (ADRs, audits, benchmarks, CI timings and
# testdata) and the test plugins of golem-plugin keep theirs. A path of a
# project (its functions/ or plugins/) is not one of them: the patterns
# name the files of the old directories, the paths from the root and the
# links to them. The [p] and [f] keep this file out of its own search.
R604=$HERE/../..
if git -C "$R604" grep -nE \
  -e '(^|[^A-Za-z0-9_-])[p]lugins/(wasm|target|auto-tcy|bar-chart|first-ruby|glossary|kansuji|lookup|sou-ruby|tsv-table|ruby-common|golem-plugin-sdk)([/ "'"'"'`)]|$)' \
  -e '(^|[^A-Za-z0-9_-])[p]lugins/(build\.sh|rustc-wrapper(-test)?\.sh|Cargo\.(toml|lock)|rust-toolchain\.toml)' \
  -e '[f]unctions/README' \
  -e '(\.\./|\]\(\./|\$[A-Za-z_{}]+/|"\.\." </> "\.\." </> ")"?([p]lugins|[f]unctions)([/"]|$)' \
  -e 'working-directory: *([p]lugins|[f]unctions) *$' \
  -e '/(blob|tree)/main/([p]lugins|[f]unctions)(/|$)' \
  -- . ':!docs/adr' ':!docs/*/adr' ':!docs/audits' ':!docs/audit' ':!docs/benchmarks' ':!docs/benchmark' ':!docs/ci-timings' ':!scripts/ci/testdata' ':!modules/golem-plugin/test/plugins' >"$WORK/out" 2>"$WORK/err"; then
  ng "root ADR 0604 I6: no path points at functions/ or plugins/ of the root"
else ok; fi
if [ -z "$(git -C "$R604" ls-files -- functions plugins)" ]; then ok; else
  ng "root ADR 0604 I6: functions/ and plugins/ of the root are gone"
fi
: >"$WORK/out"; : >"$WORK/err"
# I7: the two READMEs have the same levels of headings in the same order,
# and the list of samples (the second section of level 2) of each names
# every .emet and .wasm at the top of extensions/
E604=$R604/extensions
heading_levels() { awk '/^```/ { code = !code; next } !code && /^#+ / { match($0, /^#+/); print RLENGTH }' "$1"; }
if [ -f "$E604/README.md" ] && [ -f "$E604/README.en.md" ] &&
  [ "$(heading_levels "$E604/README.md")" = "$(heading_levels "$E604/README.en.md")" ] &&
  [ -n "$(heading_levels "$E604/README.md")" ]; then ok; else
  ng "root ADR 0604 I7: README.md and README.en.md of extensions/ have the same headings"
fi
sample_list() { awk '/^```/ { code = !code } !code && /^## / { n++ } n == 2' "$1"; }
for readme in README.md README.en.md; do
  missing=
  for f in "$E604"/*.emet "$E604"/*.wasm; do
    [ -e "$f" ] || continue
    name=$(basename "$f")
    sample_list "$E604/$readme" | grep -qF "\`$name\`" || missing="$missing $name"
  done
  if [ -f "$E604/README.md" ] && [ -z "$missing" ] && ls "$E604"/*.wasm >/dev/null 2>&1; then ok; else
    ng "root ADR 0604 I7: the list of samples of extensions/$readme names every .emet and .wasm (missing:$missing)"
  fi
done

# ---------------------------------------------------------------- x4-ledger.sh
# golem-pdf ADR 0017 A1: the rule ledger is closed, the clause-rule index has
# no sentence without a row, and the 86 decisions map to rows
XL=$WORK/x4l
x4l_fresh() {
  rm -rf "$XL"
  mkdir -p "$XL/docs/golem-pdf/x4-ledger" "$XL/docs/golem-pdf/research"
  h='識別子	根拠	種類	字句の規則	適用の条件	合格の条件	失敗の例	実装の規則名	状態	正の行	備考'
  {
    printf '%s\n' "$h"
    printf 'X4-A-01\tISO 6.1\tファイルの規則\tいいえ\ta\tb\tc\t未実装\t確定\t-\t-\n'
    printf 'PDF16-A-01\tPDF 3.1\tファイルの規則\tはい\ta\t-\t-\t未実装\t参照\tX4-A-01\t-\n'
    printf 'X4-R-01\tISO 5\t読み手の義務\tいいえ\ta\tb\tc\t未実装\t対象外\t-\t-\n'
    printf 'X4-U-01\tISO 6.2\tファイルの規則\tいいえ\ta\tb\tc\t未実装\t判定不能:鍵が要る\t-\t-\n'
  } >"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
  {
    printf '決定\t判定\t台帳の行\t合わせ方\t判定根拠\t従来との差\t根拠の詳細\t保留する行\n'
    i=1
    while [ $i -le 86 ]; do printf 'D-%03d\t違反\tX4-A-01\tok\t規格\t維持\tISO 6.1\t-\n' $i; i=$((i + 1)); done
  } >"$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
  for f in limits spot-name-patterns process-color-words; do printf 'a\tb\nc\td\n' >"$XL/docs/golem-pdf/x4-ledger/$f.tsv"; done
  printf '参照名\t確かめた日付\nJC200103\t未確認\nFOGRA39\t2026-12-08\n' >"$XL/docs/golem-pdf/x4-ledger/icc-registry-names.tsv"
  printf 'Clause\tSentenceNo\tCoverage\tLedgerRows\n5\t1\tfull\tX4-A-01,@rules.tsv\n' >"$XL/docs/golem-pdf/research/pdf-x-4-clause-rule-index.tsv"
}
x4l_fresh
: >"$WORK/in"
run sh "$HERE/x4-ledger.sh" "$XL"
expect "golem-pdf ADR 0017 A1: a closed ledger passes" 0
x4l_bad() { # NAME: the check fails and names the problem
  run sh "$HERE/x4-ledger.sh" "$XL"
  if [ "$CODE" = 1 ] && [ -s "$WORK/err" ]; then ok; else ng "golem-pdf ADR 0017 A1: $1 fails"; fi
  x4l_fresh
}
printf 'X4-B-01\tISO 6.1\tファイルの規則\tいいえ\ta\tb\tc\t未実装\t未定\t-\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
x4l_bad "a row that is not closed"
printf 'X4-B-01\tISO 6.1\tファイルの規則\tいいえ\ta\tb\tc\t未実装\t判定不能:未実装\t-\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
x4l_bad "a reason that is not one of the four"
printf 'X4-A-01\tISO 6.1\tファイルの規則\tいいえ\ta\tb\tc\t未実装\t確定\t-\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
x4l_bad "an identifier twice"
printf 'X4-B-01\tISO 6.1\tファイルの規則\tいいえ\ta\tb\tc\t未実装\t対象外\t-\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
x4l_bad "a file rule that is 対象外"
printf 'X4-B-01\tISO 6.1\tファイルの規則\tいいえ\ta\t-\tc\t未実装\t確定\t-\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
x4l_bad "a rule without 合格の条件"
printf 'PDF16-B-01\tPDF 3\tファイルの規則\tいいえ\ta\t-\t-\t未実装\t参照\tPDF16-A-01\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
x4l_bad "a row that points to a 参照 row"
printf 'X4-B-01\tISO 6.1\tファイルの規則\tいいえ\ta\tb\tc\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
x4l_bad "a row of 7 columns"
printf '5\t2\tnone\tX4-A-01\n' >>"$XL/docs/golem-pdf/research/pdf-x-4-clause-rule-index.tsv"
x4l_bad "an index row of none coverage"
printf '5\t2\tfull\tX4-Z-99\n' >>"$XL/docs/golem-pdf/research/pdf-x-4-clause-rule-index.tsv"
x4l_bad "an index row that names no ledger row"
# golem-pdf ADR 0024 A1: every changed decision needs a ground and a scope.
for edit in 's/ISO 6.1/-/' 's/規格/不明/' 's/維持/保留/' 's/規格/Acrobat/' 's/-$/X4-A-01/' 's/規格/保留/;s/維持/保留/;s/-$/X4-U-01/'; do
  sed -i.bak "2{ $edit; }" "$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
  run sh "$HERE/x4-ledger.sh" "$XL"
  expect "golem-pdf ADR 0024 A1: reject invalid decision $edit" 1
  x4l_fresh
done
sed -i.bak '2{s/規格/保留/;s/維持/保留/;s/-$/X4-A-01/;}' "$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
run sh "$HERE/x4-ledger.sh" "$XL"
expect "golem-pdf ADR 0024 A1: a scoped hold is recorded" 0
run sh "$HERE/x4-ledger.sh" --require-resolved "$XL"
expect "golem-pdf ADR 0024 A1: a scoped hold blocks closure" 1
x4l_fresh
run sh "$HERE/x4-ledger.sh" --require-resolved "$XL"
expect "golem-pdf ADR 0024 A1: all conditions resolved" 0
x4l_fresh
# golem-pdf ADR 0024 A2: synthetic, never an observation about Acrobat.
x4l_record="$XL/docs/golem-pdf/x4-ledger/evidence/control.md"
mkdir -p "$(dirname "$x4l_record")"
cat >"$x4l_record" <<'RECORD'
# Synthetic D-001

| 項目 | 値 |
| --- | --- |
| 決定 | D-001 |
| OS | Test |
| Acrobat | Test build |
| プロファイル | PDF/X-4 への準拠を確認 |
| プロファイルの版 | 2026-12-13 |
| 解析設定 | テスト |
| 条件 | X4-A-01 |
| 変更点 | 値だけを変更 |

| 試料 | SHA-256 | 1 回目 | 2 回目 |
| --- | --- | --- | --- |
| 陽性対照 | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | エラー p1 item | エラー p1 item |
| 陰性対照 | bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb | 指摘なし | 指摘なし |
| 対象 | cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc | エラー p3 item | エラー p3 item |
RECORD
x4l_pin() {
  if command -v sha256sum >/dev/null 2>&1; then
    digest=$(sha256sum "$x4l_record")
  else
    digest=$(shasum -a 256 "$x4l_record")
  fi
  sed -i.bak "2s@規格.*@Acrobat	維持	矛盾:Test evidence/control.md ${digest%% *}	-@" "$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
}
x4l_pin
run sh "$HERE/x4-ledger.sh" "$XL"
expect "golem-pdf ADR 0024 A2: a pinned comparison is traceable" 0
sed -i.bak 's/エラー p3 item |$/指摘なし |/' "$x4l_record"
run sh "$HERE/x4-ledger.sh" "$XL"
expect "golem-pdf ADR 0024 A2: a changed record fails its hash" 1
sed -i.bak '2s/Acrobat/規格/' "$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
x4l_pin
run sh "$HERE/x4-ledger.sh" "$XL"
expect "golem-pdf ADR 0024 A2: inconsistent repetitions fail with a current hash" 1
x4l_fresh
sed -i.bak '/^D-050/d' "$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
x4l_bad "a decision that is missing"
printf 'D-087\t違反\tX4-A-01\tok\t規格\t維持\tISO 6.1\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
x4l_bad "a decision that is not one of the 86"
printf 'D-001\t違反\tX4-Z-99\tok\t規格\t維持\tISO 6.1\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/decisions.tsv"
x4l_bad "a decision row twice or naming no ledger row"
printf 'X4-B-01\tISO 6.1\tファイルの規則\tいいえ\ta\tb\tc\t未実装\t判定不能:登録簿の一覧に無い\t-\t-\n' >>"$XL/docs/golem-pdf/x4-ledger/rules.tsv"
run sh "$HERE/x4-ledger.sh" "$XL"
expect "golem-pdf ADR 0021: the reason 登録簿の一覧に無い is one of the reasons of the ledger" 0
x4l_fresh
printf 'CGATS TR 001\t2026/12/08\n' >>"$XL/docs/golem-pdf/x4-ledger/icc-registry-names.tsv"
x4l_bad "a registry name whose date is neither 未確認 nor YYYY-MM-DD"
printf 'JC200103\t未確認\n' >>"$XL/docs/golem-pdf/x4-ledger/icc-registry-names.tsv"
x4l_bad "a registry name twice"
printf '参照名\n' >"$XL/docs/golem-pdf/x4-ledger/icc-registry-names.tsv"
x4l_bad "a registry table of one column and no rows"
rm "$XL/docs/golem-pdf/x4-ledger/icc-registry-names.tsv"
run sh "$HERE/x4-ledger.sh" "$XL"
expect "golem-pdf ADR 0021: a ledger without icc-registry-names.tsv cannot be read" 2
x4l_fresh
run sh "$HERE/x4-ledger.sh" "$HERE/../.."
expect "golem-pdf ADR 0017 A1: the structure of the repository ledger is valid" 0
: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- x4-fixtures.sh
# golem-pdf ADR 0017 A2: the fixtures name file rules of the ledger, each
# with a fixture that conforms and one that violates
x4f_fresh() {
  x4l_fresh
  mkdir -p "$XL/modules/golem-pdf/test"
  printf '規則\tfixture\t期待\nX4-A-01\tminimal\t適合\nX4-A-01\tbroken\t違反\nX4-U-01\tminimal\t適合\nX4-U-01\tbroken\t違反\n' >"$XL/modules/golem-pdf/test/x4-fixtures.tsv"
}
x4f_fresh
run sh "$HERE/x4-fixtures.sh" "$XL"
expect "golem-pdf ADR 0017 A2: fixtures of every judged file rule pass" 0
run sh "$HERE/x4-fixtures.sh" --all "$XL"
expect "golem-pdf ADR 0017 A2: fixtures of every judged file rule pass --all" 0
x4f_bad() { # NAME ARGS...: the check fails and names the problem
  name=$1
  shift
  run sh "$HERE/x4-fixtures.sh" "$@" "$XL"
  if [ "$CODE" = 1 ] && [ -s "$WORK/err" ]; then ok; else ng "golem-pdf ADR 0017 A2: $name fails"; fi
  x4f_fresh
}
printf 'PDF16-A-01\tminimal\t適合\n' >>"$XL/modules/golem-pdf/test/x4-fixtures.tsv"
x4f_bad "a fixture of a 参照 row"
printf 'X4-R-01\tminimal\t適合\n' >>"$XL/modules/golem-pdf/test/x4-fixtures.tsv"
x4f_bad "a fixture of a row outside the file"
printf 'X4-A-01\tminimal\t判定不能\n' >>"$XL/modules/golem-pdf/test/x4-fixtures.tsv"
x4f_bad "a fixture that expects no state of the three"
sed -i.bak '/broken/d' "$XL/modules/golem-pdf/test/x4-fixtures.tsv"
x4f_bad "a rule without a fixture that violates"
sed -i.bak '/X4-U-01/d' "$XL/modules/golem-pdf/test/x4-fixtures.tsv"
x4f_bad "a judged file rule without fixtures under --all" --all
run sh "$HERE/x4-fixtures.sh" "$HERE/../.."
expect "golem-pdf ADR 0017 A2: the fixtures of the repository name file rules" 0
: >"$WORK/out"; : >"$WORK/err"

# root ADR 0716 I6: the two books moved from examples/driver/ to samples/;
# no file that git tracks names the old paths, but the records, the ADRs
# and this file. A path relative to examples/driver/ (../kanikosen/) is
# not looked for: it looks the same as one inside samples/.
REPO=$(cd "$HERE/../.." && pwd)
if git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1; then
  : >"$WORK/err"
  git -C "$REPO" grep -l -e 'driver/kanikosen' -e 'driver/tempest' -- . \
    ':(exclude)docs/audits' ':(exclude)docs/benchmarks' ':(exclude)docs/ci-timings' \
    ':(exclude)docs/adr' ':(glob,exclude)docs/*/adr/**' ':(exclude)scripts/ci/test.sh' >"$WORK/out" || :
  if [ ! -s "$WORK/out" ]; then ok; else ng "root ADR 0716 I6: no tracked file names driver/kanikosen or driver/tempest"; fi
  : >"$WORK/out"
else
  skip 1 "root ADR 0716 I6 (not a Git repository)"
fi

# ---------------------------------------------------------------- output-formats.sh
# (root ADR 0684 I4): the current output formats of the specification rest
# on accepted ADRs, and those left to check by hand say so
OF=$WORK/output-formats
of_fresh() { # a fake root whose table has one format of accepted ADRs
  rm -rf "$OF"
  mkdir -p "$OF/docs/adr" "$OF/docs/golem-x/adr"
  printf '# ADR 0001: a\n\nStatus: accepted\n' >"$OF/docs/adr/0001-a.md"
  printf '# ADR 0002: b\n\nStatus: proposed\n' >"$OF/docs/adr/0002-b.md"
  printf '# ADR 0003: c\n\nStatus: accepted-pending\n' >"$OF/docs/golem-x/adr/0003-c.md"
  printf '# ADR 0004: d\n\nStatus: superseded [{"by":["docs/adr/0001-a.md"],"part":"x"}]\n' >"$OF/docs/adr/0004-d.md"
  {
    printf '# spec\n\n### 出力形式と対応範囲\n\n'
    printf '| 形式 | 選び方 | 根拠 | 自動で確かめる範囲 | 手で確かめる事項 |\n| --- | --- | --- | --- | --- |\n'
    printf '| A | `--target a` | [root ADR 0001](adr/0001-a.md)、[root ADR 0004](adr/0004-d.md) | test | なし |\n'
  } >"$OF/docs/specifications.md"
}
of_row() { # ROW: the fake root with ROW added to the table, and a later table
  of_fresh
  printf '%s\n' "$1" >>"$OF/docs/specifications.md"
  printf '\n### next\n\n| x | y |\n| --- | --- |\n| [z](adr/0002-b.md) | w |\n' >>"$OF/docs/specifications.md"
}
: >"$WORK/in"
of_row '| B | `--target b` | [golem-x ADR 0003](golem-x/adr/0003-c.md) | test | the reader on a device |'
run sh "$HERE/output-formats.sh" "$OF"
expect "root ADR 0684 I4: formats of accepted ADRs and a pending one with a check by hand pass" 0
of_row '| B | `--target b` | [root ADR 0002](adr/0002-b.md) | none | なし |'
run sh "$HERE/output-formats.sh" "$OF"
if [ "$CODE" = 1 ] && grep -qF 'B: adr/0002-b.md is proposed' "$WORK/err"; then ok; else ng "root ADR 0684 I4: a format that rests on a proposal alone fails"; fi
of_row '| B | `--target b` | [golem-x ADR 0003](golem-x/adr/0003-c.md) | test | なし |'
run sh "$HERE/output-formats.sh" "$OF"
if [ "$CODE" = 1 ] && grep -qF 'B: an ADR of the column 根拠 is not implemented yet' "$WORK/err"; then ok; else ng "root ADR 0684 I4: a pending format without its check by hand fails"; fi
of_row '| B | `--target b` | the code | test | なし |'
run sh "$HERE/output-formats.sh" "$OF"
if [ "$CODE" = 1 ] && grep -qF 'B: the column 根拠 links no ADR' "$WORK/err"; then ok; else ng "root ADR 0684 I4: a format without an ADR fails"; fi
of_row '| B | `--target b` | [root ADR 0009](adr/0009-none.md) | test | なし |'
run sh "$HERE/output-formats.sh" "$OF"
if [ "$CODE" = 1 ] && grep -qF 'B: adr/0009-none.md does not exist' "$WORK/err"; then ok; else ng "root ADR 0684 I4: a missing ADR fails"; fi
of_fresh
printf '# spec\n' >"$OF/docs/specifications.md"
run sh "$HERE/output-formats.sh" "$OF"
expect "root ADR 0684 I4: a specification without the table exits with 2" 2
run sh "$HERE/output-formats.sh" "$HERE/../.."
expect "root ADR 0684 I4: the formats of the specification rest on accepted ADRs" 0
: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- test-skips.sh
# (root ADR 0735): the budget "テストの skip" (<= 0)
TS=$WORK/test-skips
mkdir -p "$TS/bin" "$TS/logs"
TS_NOGH=$TS/nogh
mkdir -p "$TS_NOGH"
cat >"$TS_NOGH/gh" <<FAKE
#!/bin/sh
echo "\$*" >>"$TS/nogh-called"
exit 97
FAKE
chmod +x "$TS_NOGH/gh"

run sh "$HERE/test-skips.sh" --help
expect "root ADR 0735: --help prints usage" 0 "usage: test-skips.sh [--collect FILE] [--help]"

# I2: GOLEM_CI_SKIPS_FILE reads the non-negative integer without calling gh
printf '5\n' >"$TS/skips-5.txt"
rm -f "$TS/nogh-called"
run env PATH="$TS_NOGH:$PATH" GOLEM_CI_SKIPS_FILE="$TS/skips-5.txt" sh "$HERE/test-skips.sh"
if [ "$CODE" = 0 ] && [ "$(cat "$WORK/out")" = "5" ] && [ ! -e "$TS/nogh-called" ]; then ok; else
  ng "root ADR 0735 I2: GOLEM_CI_SKIPS_FILE of 5 outputs 5 without gh"
fi

printf 'not-a-number\n' >"$TS/skips-bad.txt"
rm -f "$TS/nogh-called"
run env PATH="$TS_NOGH:$PATH" GOLEM_CI_SKIPS_FILE="$TS/skips-bad.txt" sh "$HERE/test-skips.sh"
if [ "$CODE" != 0 ] && [ ! -e "$TS/nogh-called" ]; then ok; else
  ng "root ADR 0735 I2: non-integer GOLEM_CI_SKIPS_FILE fails without gh"
fi

rm -f "$TS/nogh-called"
run env PATH="$TS_NOGH:$PATH" GOLEM_CI_SKIPS_FILE="$TS/missing.txt" sh "$HERE/test-skips.sh"
if [ "$CODE" != 0 ] && [ ! -e "$TS/nogh-called" ]; then ok; else
  ng "root ADR 0735 I2: missing GOLEM_CI_SKIPS_FILE fails without gh"
fi

# I1: fake gh with zero skips and with mixed skips (7 = 2 + 3 + 2, no double count)
cat >"$TS/bin/gh" <<'FAKE'
#!/bin/sh
case "$*" in
  *"run list"*)
    printf '%s\n' 202 201
    ;;
  *"actions/runs/202/jobs"*)
    printf '{"jobs":[{"id":2021,"name":"build (ubuntu-24.04, tests-rest-b)","conclusion":"skipped"},{"id":2022,"name":"scripts-linux","conclusion":"skipped"},{"id":2023,"name":"scripts-macos","conclusion":"skipped"}]}\n'
    ;;
  *"actions/runs/201/jobs"*)
    printf '{"jobs":[{"id":2011,"name":"build (ubuntu-24.04, tests-rest-b)","conclusion":"success"},{"id":2012,"name":"build (ubuntu-24.04-arm, tests-rest-b)","conclusion":"success"},{"id":2013,"name":"scripts-linux","conclusion":"success"},{"id":2014,"name":"scripts-macos","conclusion":"success"},{"id":2015,"name":"other","conclusion":"success"}]}\n'
    ;;
  *"actions/jobs/"*"/logs"*)
    id=$(printf '%s\n' "$*" | sed -n 's#.*actions/jobs/\([0-9]*\)/logs.*#\1#p')
    cat "$TS_LOG_DIR/$id.log"
    ;;
  *)
    echo "fake gh: unexpected: $*" >&2
    exit 1
    ;;
esac
FAKE
chmod +x "$TS/bin/gh"

# zero skips
: >"$TS/logs/2011.log"
: >"$TS/logs/2012.log"
printf '2026-12-17T21:38:37Z 1672 tests, 0 failures, 0 skipped\n' >"$TS/logs/2013.log"
: >"$TS/logs/2014.log"
run env PATH="$TS/bin:$PATH" TS_LOG_DIR="$TS/logs" GH_REPO=tett23/golem sh "$HERE/test-skips.sh"
expect "root ADR 0735 I1: zero skips outputs 0" 0 "0"

# 7 skips: 1+1 in build, 3 in scripts-linux (not 3+3), 2 in scripts-macos
printf '2026-12-17T21:40:41.8885310Z 1 tests skipped: no Japanese locale is installed\n' >"$TS/logs/2011.log"
printf '2026-12-17T21:40:42.1234567Z 1 tests skipped: no Japanese locale is installed\n' >"$TS/logs/2012.log"
cat >"$TS/logs/2013.log" <<'LOG'
2026-12-17T21:37:27.5319482Z SKIP 3 safari-versions: plutil is of macOS
2026-12-17T21:38:37.1919939Z 1672 tests, 0 failures, 3 skipped
LOG
cat >"$TS/logs/2014.log" <<'LOG'
2026-12-17T21:41:52.8819030Z ==> scripts/ci/test.sh: exit 0, 373 s
2026-12-17T21:41:52.8889650Z 1607 tests, 0 failures, 0 skipped
2026-12-17T21:41:52.8933820Z ==> scripts/release/test.sh: exit 0, 102 s
2026-12-17T21:41:52.8961410Z skip: Claude Code 2.1.322 is not installed
2026-12-17T21:41:52.8962160Z SKIP build-linux: no Docker
LOG
run env PATH="$TS/bin:$PATH" TS_LOG_DIR="$TS/logs" GH_REPO=tett23/golem sh "$HERE/test-skips.sh"
expect "root ADR 0735 I1: sums build, scripts-linux and scripts-macos without double counting" 0 "7"

run env PATH="$TS/bin:$PATH" TS_LOG_DIR="$TS/logs" GH_REPO=tett23/golem sh "$HERE/test-skips.sh" --collect "$TS/collected.txt"
if [ "$CODE" = 0 ] && [ "$(cat "$TS/collected.txt" 2>/dev/null)" = "7" ]; then ok; else
  ng "root ADR 0735 I1: --collect writes 7 to FILE"
fi

# I3: budget.yml collect uses --collect and measure uses GOLEM_CI_SKIPS_FILE
TS_BUDGET_YML=$HERE/../../.github/workflows/budget.yml
if awk '/^  collect:/{c=1} c && /^  [a-z]/ && !/^  collect:/{c=0} c' "$TS_BUDGET_YML" | grep -qF 'scripts/ci/test-skips.sh --collect "$RUNNER_TEMP/budget-inputs/ci-skips.txt"' &&
   awk '/^  measure:/{m=1} m && /^  [a-z]/ && !/^  measure:/{m=0} m' "$TS_BUDGET_YML" | grep -qF 'export GOLEM_CI_SKIPS_FILE="$RUNNER_TEMP/budget-inputs/ci-skips.txt"'; then
  ok
else
  ng "root ADR 0735 I3: budget.yml collect runs test-skips.sh --collect and measure sets GOLEM_CI_SKIPS_FILE"
fi
: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- root ADR 0748
# GOLEM_SCRIPT_TEST_SCOPE separates macOS-only and Linux-only/tool-dependent
# checks, and tests-rest-b enables Japanese locales with GOLEM_REQUIRE_LOCALES=1.

# I1: tests-rest-b on x86 and arm generates Japanese locales and sets GOLEM_REQUIRE_LOCALES=1
R748_BUILD=$WORK/r748-build.yml
job_lines build >"$R748_BUILD"
if grep -qE "if:.*matrix\.suites == 'rest-b'" "$R748_BUILD" &&
  awk '/name: Japanese locales for tests-rest-b/{f=1} f && /^      - name:/ && !/Japanese locales for tests-rest-b/{f=0} f' "$R748_BUILD" | grep -qF 'run: sudo locale-gen ja_JP.UTF-8 ja_JP.EUC-JP' &&
  awk '/name: The rest test suites of the runner/{f=1} f && /^      - name:/ && !/The rest test suites of the runner/{f=0} f' "$R748_BUILD" | grep -qE "GOLEM_REQUIRE_LOCALES:.*(matrix\.suites == 'rest-b'|\"1\")"; then
  ok
else
  ng "root ADR 0748 I1: tests-rest-b on x86 and arm generates Japanese locales and sets GOLEM_REQUIRE_LOCALES=1"
fi

# I2 / I4 / I5: GOLEM_SCRIPT_TEST_SCOPE helpers and rejection of unknown values
R748_HELPER=$WORK/r748-scope.sh
sed -n '/^# BEGIN_SCRIPT_TEST_SCOPE/,/^# END_SCRIPT_TEST_SCOPE/p' "$HERE/test.sh" >"$R748_HELPER"
if [ -s "$R748_HELPER" ]; then
  run env GOLEM_SCRIPT_TEST_SCOPE=unknown sh "$HERE/test.sh"
  if [ "$CODE" = 2 ] && [ -s "$WORK/err" ]; then
    ok
  else
    ng "root ADR 0748 I5: GOLEM_SCRIPT_TEST_SCOPE defaults to all and rejects unknown values with exit code 2"
  fi
  r748_eval() {
    run env GOLEM_SCRIPT_TEST_SCOPE="${1-}" sh -c '. "$1"; printf "%s\n" "$(script_scope_action "$2" "$3")"' _ "$R748_HELPER" "$2" "$3"
  }
  r748_eval "" linux-tool 1
  expect "root ADR 0748 I5: unset scope runs available linux-tool check" 0 "run"
  r748_eval all linux-tool 0
  expect "root ADR 0748 I5: all scope skips missing linux-tool check" 0 "skip"
  r748_eval macos linux-tool 0
  expect "root ADR 0748 I2: macos scope omits linux-tool check without skip output" 0 "omit"
  r748_eval macos linux-only 0
  expect "root ADR 0748 I2: macos scope omits linux-only check without skip output" 0 "omit"
  r748_eval macos macos-only 1
  expect "root ADR 0748 I2: macos scope runs macos-only check" 0 "run"
  r748_eval linux macos-only 0
  expect "root ADR 0748 I4: linux scope omits macos-only check without SKIP output" 0 "omit"
  r748_eval linux linux-tool 1
  expect "root ADR 0748 I4: linux scope runs available linux-tool check" 0 "run"
  r748_eval linux linux-tool 0
  expect "root ADR 0748 I4: linux scope fails when required linux-tool is missing" 0 "fail"
  r748_eval linux linux-only 0
  expect "root ADR 0748 I4: linux scope fails when linux-only prerequisite is missing" 0 "fail"
  # Verify fake PATH without qpdf/node causes linux scope to return fail
  R748_EMPTY=$WORK/r748-empty-bin
  mkdir -p "$R748_EMPTY"
  run env PATH="$R748_EMPTY" GOLEM_SCRIPT_TEST_SCOPE=linux /bin/sh -c '. "$1"; ok_tools=1; command -v qpdf >/dev/null 2>&1 && command -v node >/dev/null 2>&1 || ok_tools=0; script_scope_action linux-tool "$ok_tools"' _ "$R748_HELPER"
  expect "root ADR 0748 I4: linux scope without qpdf or node returns fail instead of skip" 0 "fail"
else
  ng "root ADR 0748 I2: GOLEM_SCRIPT_TEST_SCOPE=macos excludes Linux-only and tool-dependent checks without skip output"
  ng "root ADR 0748 I4: GOLEM_SCRIPT_TEST_SCOPE=linux excludes safari-versions without SKIP and fails when required tools are missing"
fi

# Verify actual skip/omit blocks use script_scope_action in scripts/ci/test.sh
for pat in 'suite-timeout (no timeout command)' 'apt-install (no timeout command)' 'pdf-fonts.sh: qpdf or jq is not installed' 'pdf-text.sh: pdftotext is not installed' 'legacy-eh: no node with --experimental-wasm-legacy-eh' 'run-tests: P2, P3 and P4 (no node)' 'the SHA-256 is checked on x86-64 Linux only' 'fetch-chromium, fetch-deno: the archives are of x86-64 Linux, and zip is needed' 'safari-versions: plutil is of macOS'; do
  if grep -qF "$pat" "$HERE/test.sh"; then ok; else ng "root ADR 0748: skip guard message preserved for $pat"; fi
done

# I6: ci.yml configures minimal PATH and test scopes for scripts-macos, scripts-linux, and release-scripts
if job_lines scripts-macos | grep -qx '      PATH: /usr/bin:/bin:/usr/sbin:/sbin' &&
  job_lines scripts-macos | grep -qx '      GOLEM_SCRIPT_TEST_SCOPE: macos' &&
  job_lines scripts-linux | grep -qx '      GOLEM_SCRIPT_TEST_SCOPE: linux' &&
  job_lines release-scripts | grep -qE '^[[:space:]]+GOLEM_SCRIPT_TEST_SCOPE: linux$'; then
  ok
else
  ng "root ADR 0748 I6: ci.yml configures minimal PATH and test scopes for scripts-macos, scripts-linux, and release-scripts"
fi

: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- root ADR 0749
# native-deps artifact sharing (with SHA256SUMS verification), driver/rest
# re-split (driver-c and rest-d), early outputs uploads, and root ADR 0243 I6.

# I1: actions/cache paths under third_party remain limited to allowed entries
R749_BAD_CACHE=0
for wf in "$HERE"/../../.github/workflows/*.yml; do
  bad=$(awk '
    /uses: actions\/cache(\/(restore|save))?@/ { in_c = 1; in_p = 0; next }
    in_c && /^      - / { in_c = 0; in_p = 0 }
    in_c && /^          path:/ {
      sub(/^          path:[[:space:]]*/, "")
      if ($0 == "|" || $0 == "") { in_p = 1; next }
      print $0; next
    }
    in_c && in_p && /^            / { sub(/^            /, ""); print; next }
    in_c && in_p { in_p = 0 }
  ' "$wf" | grep '^third_party/' | grep -vE '^third_party/(downloads|ghc-wasm|hosttools)(/|$)' || true)
  if [ -n "$bad" ]; then
    R749_BAD_CACHE=1
    printf 'disallowed third_party cache path in %s: %s\n' "$wf" "$bad" >>"$WORK/err"
  fi
done
if [ "$R749_BAD_CACHE" = 0 ]; then ok; else ng "root ADR 0749 I1: actions/cache paths under third_party remain limited to allowed entries"; fi

# I2: native-deps artifact extraction verifies SHA256SUMS and rejects tampered or missing checksums
if [ -f "$HERE/native-deps.sh" ]; then
  R749_ND=$WORK/r749-nd
  rm -rf "$R749_ND"
  mkdir -p "$R749_ND/src/third_party/emet/x86_64-unknown-linux-gnu/include" \
    "$R749_ND/src/third_party/emet/x86_64-unknown-linux-gnu/lib" \
    "$R749_ND/dst"
  printf 'header\n' >"$R749_ND/src/third_party/emet/x86_64-unknown-linux-gnu/include/emet.h"
  printf 'libdata\n' >"$R749_ND/src/third_party/emet/x86_64-unknown-linux-gnu/lib/libemet.a"
  printf 'lic\n' >"$R749_ND/src/third_party/emet/x86_64-unknown-linux-gnu/LICENSE"
  printf 'mlic\n' >"$R749_ND/src/third_party/emet/x86_64-unknown-linux-gnu/mimoid-LICENSE"
  printf 'v1\n' >"$R749_ND/src/third_party/emet/x86_64-unknown-linux-gnu/VERSION"
  # pack takes sofel too (root ADR 0815 I1)
  mkdir -p "$R749_ND/src/third_party/sofel/x86_64-unknown-linux-gnu"
  printf 'v1\n' >"$R749_ND/src/third_party/sofel/x86_64-unknown-linux-gnu/VERSION"
  run env GOLEM_ROOT="$R749_ND/src" sh "$HERE/native-deps.sh" pack "$R749_ND/art" x86_64-unknown-linux-gnu
  expect "root ADR 0749 I2: native-deps pack creates SHA256SUMS artifact" 0
  run env GOLEM_ROOT="$R749_ND/dst" sh "$HERE/native-deps.sh" unpack "$R749_ND/art"
  if [ "$CODE" = 0 ] && [ -f "$R749_ND/dst/third_party/emet/x86_64-unknown-linux-gnu/lib/libemet.a" ]; then
    ok
  else
    ng "root ADR 0749 I2: valid native-deps artifact unpacks to third_party/emet/<target>"
  fi
  # tampered file must fail without unpacking
  rm -rf "$R749_ND/dst2" "$R749_ND/art-tampered"
  mkdir -p "$R749_ND/dst2"
  cp -r "$R749_ND/art" "$R749_ND/art-tampered"
  printf 'tampered\n' >"$R749_ND/art-tampered/emet/x86_64-unknown-linux-gnu/lib/libemet.a"
  run env GOLEM_ROOT="$R749_ND/dst2" sh "$HERE/native-deps.sh" unpack "$R749_ND/art-tampered"
  if [ "$CODE" != 0 ] && [ ! -e "$R749_ND/dst2/third_party/emet/x86_64-unknown-linux-gnu/lib/libemet.a" ]; then
    ok
  else
    ng "root ADR 0749 I2: tampered native-deps artifact is rejected without unpacking"
  fi
  # missing SHA256SUMS must fail without unpacking
  rm -rf "$R749_ND/dst3" "$R749_ND/art-nosum"
  mkdir -p "$R749_ND/dst3"
  cp -r "$R749_ND/art" "$R749_ND/art-nosum"
  rm "$R749_ND/art-nosum/SHA256SUMS"
  run env GOLEM_ROOT="$R749_ND/dst3" sh "$HERE/native-deps.sh" unpack "$R749_ND/art-nosum"
  if [ "$CODE" != 0 ] && [ ! -e "$R749_ND/dst3/third_party/emet/x86_64-unknown-linux-gnu/lib/libemet.a" ]; then
    ok
  else
    ng "root ADR 0749 I2: native-deps artifact without SHA256SUMS is rejected without unpacking"
  fi
else
  ng "root ADR 0749 I2: native-deps artifact extraction verifies SHA256SUMS and rejects tampered or missing checksums"
fi

# I3: driver and rest splits partition all suites disjointly and route new suites to driver-b and rest-b
R749_PART_OK=1
if sh "$HERE/test-suites.sh" driver-c >"$WORK/r749-dc" 2>/dev/null &&
  sh "$HERE/test-suites.sh" rest-d >"$WORK/r749-rd" 2>/dev/null; then
  sh "$HERE/test-suites.sh" driver-a >"$WORK/r749-da"
  sh "$HERE/test-suites.sh" driver-b >"$WORK/r749-db"
  sh "$HERE/test-suites.sh" driver | LC_ALL=C sort >"$WORK/r749-d"
  sh "$HERE/test-suites.sh" rest-a >"$WORK/r749-ra"
  sh "$HERE/test-suites.sh" rest-b >"$WORK/r749-rb"
  sh "$HERE/test-suites.sh" rest-c >"$WORK/r749-rc"
  sh "$HERE/test-suites.sh" rest | LC_ALL=C sort >"$WORK/r749-r"
  if [ "$(cat "$WORK/r749-da" "$WORK/r749-db" "$WORK/r749-dc" | LC_ALL=C sort)" != "$(cat "$WORK/r749-d")" ] ||
    [ -n "$(LC_ALL=C sort "$WORK/r749-da" "$WORK/r749-db" "$WORK/r749-dc" | uniq -d)" ] ||
    [ "$(cat "$WORK/r749-ra" "$WORK/r749-rb" "$WORK/r749-rc" "$WORK/r749-rd" | LC_ALL=C sort)" != "$(cat "$WORK/r749-r")" ] ||
    [ -n "$(LC_ALL=C sort "$WORK/r749-ra" "$WORK/r749-rb" "$WORK/r749-rc" "$WORK/r749-rd" | uniq -d)" ]; then
    R749_PART_OK=0
  fi
  R749_MODS=$WORK/r749-mods
  rm -rf "$R749_MODS"
  mkdir -p "$R749_MODS/golem-driver" "$R749_MODS/golem-extra"
  printf 'name: golem-driver\ntest-suite golem-driver-pdf-test\n  type: exitcode-stdio-1.0\ntest-suite golem-driver-cli-test\n  type: exitcode-stdio-1.0\ntest-suite golem-driver-new-test\n  type: exitcode-stdio-1.0\n' >"$R749_MODS/golem-driver/golem-driver.cabal"
  printf 'name: golem-extra\ntest-suite golem-cli-test\n  type: exitcode-stdio-1.0\ntest-suite golem-extra-new-test\n  type: exitcode-stdio-1.0\n' >"$R749_MODS/golem-extra/golem-extra.cabal"
  if [ "$(sh "$HERE/test-suites.sh" driver-b "$R749_MODS")" != "golem-driver:test:golem-driver-new-test" ] ||
    [ "$(sh "$HERE/test-suites.sh" rest-b "$R749_MODS")" != "golem-extra:test:golem-extra-new-test" ]; then
    R749_PART_OK=0
  fi
else
  R749_PART_OK=0
fi
if [ "$R749_PART_OK" = 1 ]; then ok; else ng "root ADR 0749 I3: driver and rest splits partition all suites disjointly and route new suites to driver-b and rest-b"; fi

# I4: outputs uploads golem, wasm-native-list, and conformance-pdfs before visual PDFs
R749_GOLEM_AT=$(grep -n 'name: Upload golem for the job editors-lsp' "$CI_YML" | head -1 | cut -d: -f1)
R749_WASM_AT=$(grep -n 'name: Upload the native list of the comparison with golem.wasm' "$CI_YML" | head -1 | cut -d: -f1)
R749_CONF_AT=$(grep -n 'name: Upload the PDFs that declare PDF/A-2a and PDF/UA-1' "$CI_YML" | head -1 | cut -d: -f1)
R749_VIS_AT=$(grep -n 'name: The PDFs of the visual regression test' "$CI_YML" | head -1 | cut -d: -f1)
if [ -n "$R749_GOLEM_AT" ] && [ -n "$R749_WASM_AT" ] && [ -n "$R749_CONF_AT" ] && [ -n "$R749_VIS_AT" ] &&
  [ "$R749_GOLEM_AT" -lt "$R749_VIS_AT" ] &&
  [ "$R749_WASM_AT" -lt "$R749_VIS_AT" ] &&
  [ "$R749_CONF_AT" -lt "$R749_VIS_AT" ]; then
  ok
else
  ng "root ADR 0749 I4: outputs uploads golem, wasm-native-list, and conformance-pdfs before visual PDFs"
fi

# I5: cache-dist remains excluded from ci.needs
if job_lines ci | grep '^    needs: ' | grep -q 'cache-dist'; then
  ng "root ADR 0749 I5: cache-dist remains excluded from ci.needs"
else
  ok
fi

# ---------------------------------------------------------------- root ADR 0750
# 4-runner measure-enum in budget.yml, GOLEM_ENUM_MEDIAN_FILE support in
# enum-timings.sh, cache-breakdown.sh totals, test-skips.sh failed-job
# exclusion, and token separation across budget.yml jobs.

# I1: budget.yml runs measure-enum in 4 parallel jobs and aggregates via --median
R750_BYML=$HERE/../../.github/workflows/budget.yml
if awk '/^  measure-enum:/{f=1} f && /^  [a-z]/ && !/^  measure-enum:/{f=0} f' "$R750_BYML" | grep -qF '[1, 2, 3, 4]' &&
  awk '/^  measure-enum:/{f=1} f && /^  [a-z]/ && !/^  measure-enum:/{f=0} f' "$R750_BYML" | grep -qF 'scripts/ci/enum-timings.sh' &&
  awk '/^  measure:/{f=1} f && /^  [a-z]/ && !/^  measure:/{f=0} f' "$R750_BYML" | grep -qF 'scripts/ci/enum-timings.sh --median' &&
  awk '/^  measure:/{f=1} f && /^  [a-z]/ && !/^  measure:/{f=0} f' "$R750_BYML" | grep -qF 'GOLEM_ENUM_MEDIAN_FILE='; then
  ok
else
  ng "root ADR 0750 I1: budget.yml runs measure-enum in 4 parallel jobs and aggregates via --median"
fi
# I1: the steps of measure, run with a budget-check that writes its results as
# --measure-to does, leave the medians and the results in the artifact, and
# report reads the results where download-artifact puts them
r750_run_of() { # r750_run_of JOB STEP: the script of the first step whose name starts with STEP
  job_of "$R750_BYML" "$1" | awk -v n="      - name: $2" '
    index($0, n) == 1 { on = 1; next }
    on && /^        run: \|$/ { body = 1; next }
    body && /^          / { print substr($0, 11); next }
    body { exit }'
}
r750_path_of() { # r750_path_of JOB: the path: of the artifact budget-results in the job
  job_of "$R750_BYML" "$1" | awk '$0 == "          name: budget-results" { on = 1; next } on && sub(/^          path: /, "") { print; exit }'
}
R750_BR=$WORK/r750-budget-results
mkdir -p "$R750_BR/tree/.ci-tools/bin" "$R750_BR/tree/scripts/ci" "$R750_BR/measure" "$R750_BR/report"
for i in 1 2 3 4; do
  mkdir -p "$R750_BR/measure/enum-tables/enum-timings-$i"
  : >"$R750_BR/measure/enum-tables/enum-timings-$i/enum-timings.md"
done
printf 'echo medians\n' >"$R750_BR/tree/scripts/ci/enum-timings.sh"
cat >"$R750_BR/tree/.ci-tools/bin/budget-check" <<'EOF'
[ "$1" = --measure-to ] || exit 9
[ "$(cat "$GOLEM_ENUM_MEDIAN_FILE")" = medians ] || exit 8
mkdir -p "$(dirname "$2")" && echo results >"$2"
EOF
r750_run_of measure 'Aggregate 4-runner enumeration medians' >"$R750_BR/aggregate.sh"
r750_run_of measure 'Measure the budgets' >"$R750_BR/measure.sh"
r750_measure() (
  cd "$R750_BR/tree" || exit 1
  export RUNNER_TEMP="$R750_BR/measure" GITHUB_STEP_SUMMARY="$R750_BR/summary"
  sh -e "$R750_BR/aggregate.sh" && sh -e "$R750_BR/measure.sh"
)
run r750_measure
R750_UP=$(r750_path_of measure | sed 's/^\${{ runner\.temp }}//')
R750_DOWN=$(r750_path_of report | sed 's/^\${{ runner\.temp }}//')
R750_FROM=$(job_of "$R750_BYML" report | sed -n 's/.*--report-from "\$RUNNER_TEMP\(.*\)"$/\1/p')
# upload-artifact puts the contents of a directory at the root of the artifact
if [ "$CODE" = 0 ] && [ -s "$R750_BR/measure.sh" ] && [ -n "$R750_UP" ] && [ -d "$R750_BR/measure$R750_UP" ] && [ -n "$R750_DOWN" ] && [ -n "$R750_FROM" ] &&
  mkdir -p "$R750_BR/report$R750_DOWN" && cp -R "$R750_BR/measure$R750_UP/." "$R750_BR/report$R750_DOWN/" &&
  [ "$(cat "$R750_BR/report$R750_FROM" 2>/dev/null)" = results ] &&
  [ "$(cat "$R750_BR/report$R750_DOWN/enum-median.md" 2>/dev/null)" = medians ]; then ok; else
  ng "root ADR 0750 I1: measure writes the results and the medians, and report reads the results from the artifact"
  sed 's/^/  /' "$WORK/err"
fi

# I2: enum-timings.sh --max-area and --sum read GOLEM_ENUM_MEDIAN_FILE without cabal and fail on invalid input
R750_ET=$WORK/r750-et
mkdir -p "$R750_ET/bin"
cat >"$R750_ET/bin/cabal" <<EOF
#!/bin/sh
echo called >>"$R750_ET/cabal.called"
exit 99
EOF
chmod +x "$R750_ET/bin/cabal"
cat >"$R750_ET/median.md" <<'EOF'
| 範囲 | `-p` の式 | 1 | 2 | 3 | 4 | 中央値 | 予算 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `GOLEM_ENUM_A` | `/a/` | 3.00 | 4.00 | 5.00 | 6.00 | 4.50 | 10 秒以内 |
| `GOLEM_ENUM_B` | `/b/` | 7.00 | 8.00 | 9.00 | 10.00 | 8.50 | 10 秒以内 |
| 和 | | 10.00 | 12.00 | 14.00 | 16.00 | 13.00 | 30 秒以内 |
EOF
: >"$R750_ET/cabal.called"
run env PATH="$R750_ET/bin:$PATH" GOLEM_ENUM_MEDIAN_FILE="$R750_ET/median.md" sh "$HERE/enum-timings.sh" --max-area
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "8.50" ] && [ ! -s "$R750_ET/cabal.called" ]; then
  ok
else
  ng "root ADR 0750 I2: enum-timings.sh --max-area reads GOLEM_ENUM_MEDIAN_FILE without cabal"
fi
run env PATH="$R750_ET/bin:$PATH" GOLEM_ENUM_MEDIAN_FILE="$R750_ET/median.md" sh "$HERE/enum-timings.sh" --sum
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "13.00" ] && [ ! -s "$R750_ET/cabal.called" ]; then
  ok
else
  ng "root ADR 0750 I2: enum-timings.sh --sum reads GOLEM_ENUM_MEDIAN_FILE without cabal"
fi
run env PATH="$R750_ET/bin:$PATH" GOLEM_ENUM_MEDIAN_FILE="$R750_ET/missing.md" sh "$HERE/enum-timings.sh" --sum
if [ "$CODE" != 0 ] && [ ! -s "$R750_ET/cabal.called" ]; then
  ok
else
  ng "root ADR 0750 I2: enum-timings.sh --sum fails without calling cabal when file is missing"
fi
printf '| 範囲 | `-p` の式 | 1 | 中央値 | 予算 |\n| --- | --- | --- | --- | --- |\n| `A` | `/a/` | 1.00 | 1.00 | 10 秒以内 |\n' >"$R750_ET/nosum.md"
run env PATH="$R750_ET/bin:$PATH" GOLEM_ENUM_MEDIAN_FILE="$R750_ET/nosum.md" sh "$HERE/enum-timings.sh" --sum
if [ "$CODE" != 0 ] && [ ! -s "$R750_ET/cabal.called" ]; then
  ok
else
  ng "root ADR 0750 I2: enum-timings.sh --sum fails when total row is missing"
fi
run sh "$HERE/enum-timings.sh" --help
expect "root ADR 0750 I2: enum-timings.sh --help prints usage" 0 "usage: enum-timings.sh [--list] [WORKFLOW] | --median TABLE... | --max-area | --sum | --help"

# I3: cache-breakdown.sh sums by ref and prefix to match total size_in_bytes
if [ -f "$HERE/cache-breakdown.sh" ]; then
  run sh "$HERE/cache-breakdown.sh" --help
  expect "root ADR 0750 I3: cache-breakdown.sh --help prints usage" 0 "usage: cache-breakdown.sh [--help] < caches.json"
  printf '{"actions_caches": []}\n' >"$WORK/in"
  run sh "$HERE/cache-breakdown.sh"
  if [ "$CODE" = 0 ] && grep -qE '合計.*0|total.*0' "$WORK/out"; then
    ok
  else
    ng "root ADR 0750 I3: cache-breakdown.sh handles empty cache list with 0 bytes"
  fi
  cat >"$WORK/in" <<'JSON'
{"actions_caches":[
  {"ref":"refs/heads/main","key":"dist-Linux-X64-a","size_in_bytes":100},
  {"ref":"refs/heads/main","key":"ghc-wasm-a","size_in_bytes":200},
  {"ref":"refs/heads/main","key":"cabal-store-a","size_in_bytes":300},
  {"ref":"refs/pull/1/merge","key":"dist-Linux-X64-b","size_in_bytes":400},
  {"ref":"refs/pull/1/merge","key":"downloads-build-b","size_in_bytes":500}
]}
JSON
  run sh "$HERE/cache-breakdown.sh"
  if [ "$CODE" = 0 ] && grep -q '600' "$WORK/out" && grep -q '900' "$WORK/out" && grep -q '1500' "$WORK/out"; then
    ok
  else
    ng "root ADR 0750 I3: cache-breakdown.sh sums by ref and prefix to match total size_in_bytes"
  fi
  : >"$WORK/in"
else
  ng "root ADR 0750 I3: cache-breakdown.sh sums by ref and prefix to match total size_in_bytes"
fi

# I4: test-skips.sh skips runs with failed or cancelled target jobs and logs skipped run IDs
R750_TS=$WORK/r750-ts
mkdir -p "$R750_TS/bin" "$R750_TS/logs"
cat >"$R750_TS/bin/gh" <<'FAKE'
#!/bin/sh
if [ "$1" = run ] && [ "$2" = list ]; then
  printf '3003\n3002\n3001\n'
  exit 0
fi
if [ "$1" = api ]; then
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      repos/*/actions/runs/3003/jobs*)
        printf '{"jobs":[{"id":3031,"name":"build (ubuntu-24.04, tests-rest-b)","conclusion":"failure"},{"id":3032,"name":"scripts-linux","conclusion":"success"},{"id":3033,"name":"scripts-macos","conclusion":"success"}]}\n'; exit 0 ;;
      repos/*/actions/runs/3002/jobs*)
        printf '{"jobs":[{"id":3021,"name":"build (ubuntu-24.04, tests-rest-b)","conclusion":"success"},{"id":3022,"name":"scripts-linux","conclusion":"cancelled"},{"id":3023,"name":"scripts-macos","conclusion":"success"}]}\n'; exit 0 ;;
      repos/*/actions/runs/3001/jobs*)
        printf '{"jobs":[{"id":3011,"name":"build (ubuntu-24.04, tests-rest-b)","conclusion":"success"},{"id":3012,"name":"scripts-linux","conclusion":"success"},{"id":3013,"name":"scripts-macos","conclusion":"success"}]}\n'; exit 0 ;;
      repos/*/actions/jobs/*/logs)
        id=$(printf '%s\n' "$1" | sed 's|.*/jobs/\([0-9]*\)/logs|\1|')
        cat "$R750_TS_LOG_DIR/$id.log"; exit 0 ;;
    esac
    shift
  done
fi
exit 1
FAKE
chmod +x "$R750_TS/bin/gh"
printf '2026-12-19T00:00:00Z 0 tests skipped:\n' >"$R750_TS/logs/3011.log"
printf '2026-12-19T00:00:00Z 10 tests, 0 failures, 0 skipped\n' >"$R750_TS/logs/3012.log"
printf '2026-12-19T00:00:00Z 10 tests, 0 failures, 2 skipped\n' >"$R750_TS/logs/3013.log"
run env PATH="$R750_TS/bin:$PATH" R750_TS_LOG_DIR="$R750_TS/logs" GH_REPO=tett23/golem sh "$HERE/test-skips.sh"
if [ "$CODE" = 0 ] && [ "$(cat "$WORK/out")" = "2" ] && grep -q '3003' "$WORK/err" && grep -q '3002' "$WORK/err"; then
  ok
else
  ng "root ADR 0750 I4: test-skips.sh skips runs with failed or cancelled target jobs and logs skipped run IDs"
fi

# I5: budget.yml preserves token separation across collect, measure-enum, measure, and report
if awk '/^  measure-enum:/{f=1} f && /^  [a-z]/ && !/^  measure-enum:/{f=0} f' "$R750_BYML" | grep -qF 'contents: read' &&
  ! awk '/^  measure-enum:/{f=1} f && /^  [a-z]/ && !/^  measure-enum:/{f=0} f' "$R750_BYML" | grep -Eq 'actions: read|issues: write|GH_TOKEN|github\.token' &&
  ! awk '/^  measure:/{f=1} f && /^  [a-z]/ && !/^  measure:/{f=0} f' "$R750_BYML" | grep -Eq 'actions: read|issues: write|GH_TOKEN|github\.token' &&
  awk '/^  collect:/{f=1} f && /^  [a-z]/ && !/^  collect:/{f=0} f' "$R750_BYML" | grep -qF 'actions: read' &&
  ! awk '/^  collect:/{f=1} f && /^  [a-z]/ && !/^  collect:/{f=0} f' "$R750_BYML" | grep -qF 'issues: write' &&
  awk '/^  report:/{f=1} f && /^  [a-z]/ && !/^  report:/{f=0} f' "$R750_BYML" | grep -qF 'issues: write'; then
  ok
else
  ng "root ADR 0750 I5: budget.yml preserves token separation across collect, measure-enum, measure, and report"
fi

: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- root ADR 0766
# Long-paragraph typesetting budget script (long-paragraph-timings.sh) and
# token-separated measure-long-paragraph job in budget.yml.

R766=$WORK/r766
R766_LP=$HERE/long-paragraph-timings.sh
mkdir -p "$R766/bin"
cat >"$R766/bin/cabal" <<EOF
#!/bin/sh
echo cabal >>"$R766/forbidden.called"
exit 99
EOF
cat >"$R766/bin/golem" <<EOF
#!/bin/sh
echo golem >>"$R766/forbidden.called"
exit 99
EOF
chmod +x "$R766/bin/cabal" "$R766/bin/golem"
cat >"$R766/metrics.tsv" <<'EOF'
n	prepare_t1_s	prepare_t2_s	prepare_t3_s	prepare_median_s	alloc_t1_bytes	alloc_t2_bytes	alloc_t3_bytes	alloc_median_bytes
50	0.510	0.484	0.460	0.484	1500000000	1487943120	1470000000	1487943120
100	1.120	1.078	1.050	1.078	3100000000	3007850456	2990000000	3007850456
EOF
: >"$R766/forbidden.called"

# I1: GOLEM_LONG_PARAGRAPH_FILE mode without cabal or golem, and invalid inputs
run sh "$R766_LP" --help
expect "root ADR 0766 I1: long-paragraph-timings.sh --help prints usage" 0 "usage: long-paragraph-timings.sh --collect-file FILE | --prepare-n100 | --prepare-ratio | --alloc-ratio | --help"

run env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/metrics.tsv" sh "$R766_LP" --prepare-n100
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "1.078" ] && [ ! -s "$R766/forbidden.called" ]; then
  ok
else
  ng "root ADR 0766 I1: long-paragraph-timings.sh reads GOLEM_LONG_PARAGRAPH_FILE without cabal or golem (--prepare-n100)"
fi
run env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/metrics.tsv" sh "$R766_LP" --prepare-ratio
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "2.23" ] && [ ! -s "$R766/forbidden.called" ]; then
  ok
else
  ng "root ADR 0766 I1: long-paragraph-timings.sh reads GOLEM_LONG_PARAGRAPH_FILE without cabal or golem (--prepare-ratio)"
fi
run env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/metrics.tsv" sh "$R766_LP" --alloc-ratio
if [ "$CODE" = 0 ] && [ "$(tail -n 1 "$WORK/out")" = "2.02" ] && [ ! -s "$R766/forbidden.called" ]; then
  ok
else
  ng "root ADR 0766 I1: long-paragraph-timings.sh reads GOLEM_LONG_PARAGRAPH_FILE without cabal or golem (--alloc-ratio)"
fi

for R766_MODE in --prepare-n100 --prepare-ratio --alloc-ratio; do
  run env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/missing.tsv" sh "$R766_LP" "$R766_MODE"
  if [ "$CODE" != 0 ] && [ ! -s "$R766/forbidden.called" ]; then
    ok
  else
    ng "root ADR 0766 I1: long-paragraph-timings.sh reads GOLEM_LONG_PARAGRAPH_FILE without cabal or golem and fails on missing file ($R766_MODE)"
  fi
done

printf 'n\tprepare_t1_s\tprepare_t2_s\tprepare_t3_s\tprepare_median_s\talloc_t1_bytes\talloc_t2_bytes\talloc_t3_bytes\talloc_median_bytes\n50\t0.1\t0.1\t0.1\tabc\t10\t10\t10\t10\n100\t0.2\t0.2\t0.2\t0.2\t20\t20\t20\t20\n' >"$R766/nonnum.tsv"
printf 'n\tprepare_t1_s\tprepare_t2_s\tprepare_t3_s\tprepare_median_s\talloc_t1_bytes\talloc_t2_bytes\talloc_t3_bytes\talloc_median_bytes\n50\t0\t0\t0\t0\t10\t10\t10\t10\n100\t0.2\t0.2\t0.2\t0.2\t20\t20\t20\t20\n' >"$R766/zero-prepare.tsv"
printf 'n\tprepare_t1_s\tprepare_t2_s\tprepare_t3_s\tprepare_median_s\talloc_t1_bytes\talloc_t2_bytes\talloc_t3_bytes\talloc_median_bytes\n50\t0.1\t0.1\t0.1\t0.1\t0\t0\t0\t0\n100\t0.2\t0.2\t0.2\t0.2\t20\t20\t20\t20\n' >"$R766/zero-alloc.tsv"
printf 'n\tprepare_median_s\talloc_median_bytes\n50\t0.1\t10\n' >"$R766/missing-n100.tsv"

for R766_BAD in nonnum.tsv zero-prepare.tsv zero-alloc.tsv missing-n100.tsv; do
  run env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/$R766_BAD" sh "$R766_LP" --prepare-ratio
  if [ "$CODE" != 0 ] && [ ! -s "$R766/forbidden.called" ]; then
    ok
  else
    ng "root ADR 0766 I1: long-paragraph-timings.sh reads GOLEM_LONG_PARAGRAPH_FILE without cabal or golem and fails on invalid input ($R766_BAD)"
  fi
done
run env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/zero-alloc.tsv" sh "$R766_LP" --alloc-ratio
if [ "$CODE" != 0 ] && [ ! -s "$R766/forbidden.called" ]; then
  ok
else
  ng "root ADR 0766 I1: long-paragraph-timings.sh reads GOLEM_LONG_PARAGRAPH_FILE without cabal or golem and fails on zero alloc denominator"
fi

# I2: --collect-file runs warmup plus 3 trials for n=50 and n=100 and writes medians
cat >"$R766/bin/fake-golem" <<'EOF'
#!/bin/sh
set -eu
[ "$1" = build ] && [ "$2" = --target ] && [ "$3" = pdf ] && [ "$4" = --timings ] || exit 91
TIMINGS_OUT=$5
N=$(wc -l < languages.gm | tr -d ' ')
LEN=$(head -n 1 languages.gm | awk '{ print length($0) }')
[ "$LEN" = 1024 ] || exit 92
COUNT_FILE="$FAKE_LOG/count-$N"
c=0
if [ -f "$COUNT_FILE" ]; then c=$(cat "$COUNT_FILE"); fi
c=$((c + 1))
printf '%s\n' "$c" >"$COUNT_FILE"
printf '%s %s %s\n' "$N" "$c" "${XDG_CACHE_HOME:-}" >>"$FAKE_LOG/calls.log"
case "$N:$c" in
  50:1)  ns=9999000000; alloc="9,999,999,999" ;;
  50:2)  ns=510000000;  alloc="1,500,000,000" ;;
  50:3)  ns=460000000;  alloc="1,470,000,000" ;;
  50:4)  ns=484000000;  alloc="1,487,943,120" ;;
  100:1) ns=9999000000; alloc="9,999,999,999" ;;
  100:2) ns=1120000000; alloc="3,100,000,000" ;;
  100:3) ns=1050000000; alloc="2,990,000,000" ;;
  100:4) ns=1078000000; alloc="3,007,850,456" ;;
  *) exit 93 ;;
esac
printf '{"schema":"golem.build.timings.v1","golemVersion":"test","profile":"default","result":"ok","root":{"phase":"build","targets":["pdf"],"elapsedNs":%s,"selfNs":0,"children":[{"phase":"pdf.prepare","targets":["pdf"],"elapsedNs":%s,"selfNs":%s,"children":[]}]},"rts":null}\n' "$ns" "$ns" "$ns" >"$TIMINGS_OUT"
printf '   %s bytes allocated in the heap\n' "$alloc" >&2
EOF
chmod +x "$R766/bin/fake-golem"
mkdir -p "$R766/fake-log"
run env PATH="$R766/bin:$PATH" GOLEM_BIN="$R766/bin/fake-golem" FAKE_LOG="$R766/fake-log" sh "$R766_LP" --collect-file "$R766/collected/metrics.tsv"
if [ "$CODE" = 0 ] &&
  [ -f "$R766/collected/metrics.tsv" ] &&
  [ "$(wc -l < "$R766/fake-log/calls.log" | tr -d ' ')" = "8" ] &&
  [ "$(cat "$R766/fake-log/count-50")" = "4" ] &&
  [ "$(cat "$R766/fake-log/count-100")" = "4" ] &&
  [ "$(env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/collected/metrics.tsv" sh "$R766_LP" --prepare-n100 | tail -n 1)" = "1.078" ] &&
  [ "$(env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/collected/metrics.tsv" sh "$R766_LP" --prepare-ratio | tail -n 1)" = "2.23" ] &&
  [ "$(env PATH="$R766/bin:$PATH" GOLEM_LONG_PARAGRAPH_FILE="$R766/collected/metrics.tsv" sh "$R766_LP" --alloc-ratio | tail -n 1)" = "2.02" ]; then
  ok
else
  ng "root ADR 0766 I2: long-paragraph-timings.sh --collect-file runs warmup plus 3 trials for n=50 and n=100 and writes medians"
fi

# I3: budget.yml runs measure-long-paragraph without token and passes GOLEM_LONG_PARAGRAPH_FILE to measure
R766_BYML=$HERE/../../.github/workflows/budget.yml
R766_MLP=$(awk '/^  measure-long-paragraph:/{f=1} f && /^  [a-z]/ && !/^  measure-long-paragraph:/{f=0} f' "$R766_BYML")
R766_MEA=$(awk '/^  measure:/{f=1} f && /^  [a-z]/ && !/^  measure:/{f=0} f' "$R766_BYML")
if [ -n "$R766_MLP" ] &&
  printf '%s\n' "$R766_MLP" | grep -qF 'contents: read' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'persist-credentials: false' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'scripts/fetch-emet.sh' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'downloads-build-' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'downloads-native-' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'scripts/fetch-wasmtime.sh' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'scripts/fetch-sofel.sh' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'cabal build exe:golem' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'scripts/ci/long-paragraph-timings.sh --collect-file' &&
  printf '%s\n' "$R766_MLP" | grep -qF 'name: long-paragraph-timings' &&
  ! printf '%s\n' "$R766_MLP" | grep -Eq 'actions: read|issues: write|GH_TOKEN|github\.token' &&
  printf '%s\n' "$R766_MEA" | grep -qF 'measure-long-paragraph' &&
  printf '%s\n' "$R766_MEA" | grep -qF 'GOLEM_LONG_PARAGRAPH_FILE=' &&
  ! printf '%s\n' "$R766_MEA" | grep -Eq 'actions: read|issues: write|GH_TOKEN|github\.token'; then
  ok
else
  ng "root ADR 0766 I3: budget.yml runs measure-long-paragraph without token and passes GOLEM_LONG_PARAGRAPH_FILE to measure"
fi

# root ADR 0771 I4: scripts/samples/rip-inputs.sh puts every directory with
# plates.json and job.json through shem rip and ends with 1 when one RIP
# input is rejected. A fake shem rejects surface-rip.pdf as shem 0.1.0-rc13
# rejects the PDF without the PDF/X-4 identification, and accepts the others.
R771=$WORK/r771
R771_SAMPLES=$HERE/../../samples
mkdir -p "$R771/bin" "$R771/empty" "$R771/monet/catalog/rip" "$R771/mixed/body-rip" "$R771/two/rip"
cat >"$R771/bin/shem" <<'SH'
#!/bin/sh
[ "$1" = rip ] || exit 2
case $2 in
  */surface-rip.pdf)
    echo "shem: ${2##*/}: object 1: PDF/X-4 input violation: pdfx4-declaration: Catalog Metadata stream is missing" >&2
    exit 1
    ;;
esac
while [ $# -gt 0 ]; do
  case $1 in --output) mkdir "$2" || exit 1 ;; esac
  shift
done
SH
chmod +x "$R771/bin/shem"
cp "$R771_SAMPLES/monet-catalog/rip/monet-rip.pdf" "$R771_SAMPLES/monet-catalog/rip/plates.json" "$R771_SAMPLES/monet-catalog/rip/job.json" "$R771/monet/catalog/rip/"
cp -R "$R771/monet/catalog" "$R771/mixed/"
cp "$R771_SAMPLES/monet-catalog/rip/finish-proof/proof.pdf" "$R771/mixed/body-rip/surface-rip.pdf"
cp "$R771_SAMPLES/monet-catalog/rip/finish-proof/plates.json" "$R771_SAMPLES/monet-catalog/rip/finish-proof/job.json" "$R771/mixed/body-rip/"
cp "$R771/monet/catalog/rip/"* "$R771/two/rip/"
cp "$R771/mixed/body-rip/surface-rip.pdf" "$R771/two/rip/"
: >"$WORK/in"
run env SHEM="$R771/bin/shem" sh "$HERE/../samples/rip-inputs.sh" "$R771/empty"
expect "root ADR 0771 I1, I4: no RIP input" 0 "rip-inputs: 0 RIP inputs, 0 failed"
run env SHEM="$R771/bin/shem" sh "$HERE/../samples/rip-inputs.sh" "$R771/monet"
expect "root ADR 0771 I1: monet-rip.pdf only" 0 "rip-inputs: catalog/rip/monet-rip.pdf: accepted
rip-inputs: 1 RIP inputs, 0 failed"
run env SHEM="$R771/bin/shem" sh "$HERE/../samples/rip-inputs.sh" "$R771/mixed"
if [ "$CODE" = 1 ] &&
  grep -qx 'rip-inputs: body-rip/surface-rip.pdf: shem rip failed' "$WORK/err" &&
  grep -q 'pdfx4-declaration' "$WORK/err" &&
  grep -qx 'rip-inputs: catalog/rip/monet-rip.pdf: accepted' "$WORK/out" &&
  grep -qx 'rip-inputs: 2 RIP inputs, 1 failed' "$WORK/out"; then
  ok
else
  ng "root ADR 0771 I4: a rejected surface-rip.pdf among the RIP inputs"
fi
run env SHEM="$R771/bin/shem" sh "$HERE/../samples/rip-inputs.sh" "$R771/two"
if [ "$CODE" = 1 ] && grep -qx 'rip-inputs: rip: not one PDF beside plates.json and job.json' "$WORK/err"; then
  ok
else
  ng "root ADR 0771 I4: two PDFs beside plates.json and job.json"
fi

# root ADR 0799 A1, A2: scripts/samples/pdf-replace.sh ends with 1 when shem
# draws a page replaced by itself otherwise, and when shem rip rejects the
# PDF with a page replaced. A fake golem copies the PDF; the plates.json it
# writes is what the fake shem rip looks for.
R799=$WORK/r799
mkdir -p "$R799/rip"
cat >"$R799/golem" <<'SH'
#!/bin/sh
[ "$1 $2 $4 $6 $8" = "pdf replace --page --output --plates" ] || exit 2
cp "$3" "$7" && echo new >"$(dirname "$7")/plates.json"
SH
cat >"$R799/shem" <<'SH'
#!/bin/sh
case $1 in
  render) mkdir "$5" && echo page >"$5/page-0001.png" ;;
  diff) [ "${FAKE:-}" != diff ] ;;
  rip) [ "${FAKE:-}" != rip ] && [ "$(cat "$4")" = new ] ;;
  *) exit 2 ;;
esac
SH
chmod +x "$R799/golem" "$R799/shem"
echo pdf >"$R799/rip/book.pdf"
echo old >"$R799/rip/plates.json"
echo job >"$R799/rip/job.json"
: >"$WORK/in"
run env GOLEM="$R799/golem" SHEM="$R799/shem" sh "$HERE/../samples/pdf-replace.sh" "$R799/rip"
expect "root ADR 0799 A1, A2: both hold" 0 "pdf-replace: A1: 1 pages, no difference
pdf-replace: A2: shem rip accepts it with the new plates.json"
for fake in diff:A1 rip:A2; do
  run env FAKE="${fake%:*}" GOLEM="$R799/golem" SHEM="$R799/shem" sh "$HERE/../samples/pdf-replace.sh" "$R799/rip"
  if [ "$CODE" = 1 ] && grep -q "^pdf-replace: root ADR 0799 ${fake#*:}: " "$WORK/err"; then
    ok
  else
    ng "root ADR 0799 ${fake#*:}: a failure of shem ${fake%:*} ends the script with 1"
  fi
done

# root ADR 0798 A1, A2: scripts/samples/force-print.sh ends with 1 when
# golem writes the PDF without --force-print or not with it, and when shem
# separate fails, warns or leaves out a page. The fake golem takes the
# unitsPerEm of the Latin font, which the script must have set to 1536.
R798=$WORK/r798
mkdir -p "$R798"
cat >"$R798/golem" <<'SH'
#!/bin/sh
grep -q 'intent = "x.icc"' style.toml && [ "$(head -c 20 x.icc | tail -c 8)" = prtrCMYK ] || exit 2
od -An -v -tx1 fonts/latin.otf | tr -d ' \n' | grep -q '5f0f3cf5[0-9a-f]\{4\}0600' || exit 2
case "$*" in
  *"--force-print G08134"*)
    [ "${FAKE:-}" != unwritten ] || exit 1
    mkdir -p build/pdf-forced && echo pdf >build/pdf-forced/a.pdf && echo '{}' >build/pdf-forced/forced-print.json ;;
  *) [ "${FAKE:-}" = passes ] || { echo 'a.gm:1:1: error[G08134]: m' >&2; exit 1; } ;;
esac
SH
cat >"$R798/shem" <<'SH'
#!/bin/sh
[ "$1 $2 $3" = "separate --dpi 600" ] && [ "${FAKE:-}" != fails ] || exit 1
[ "${FAKE:-}" != warns ] || echo 'warning: a font is replaced' >&2
mkdir -p "$5/page-0001"
[ "${FAKE:-}" = short ] || mkdir "$5/page-0002"
SH
chmod +x "$R798/golem" "$R798/shem"
run env GOLEM="$R798/golem" SHEM="$R798/shem" sh "$HERE/../samples/force-print.sh"
expect "root ADR 0798 A1, A2: both hold" 0 "force-print: A1: no PDF without --force-print, the PDF and its record with it
force-print: A2: shem separate wrote 2 pages without a warning"
for fake in passes:A1 unwritten:A1 fails:A2 warns:A2 short:A2; do
  run env FAKE="${fake%:*}" GOLEM="$R798/golem" SHEM="$R798/shem" sh "$HERE/../samples/force-print.sh"
  if [ "$CODE" = 1 ] && grep -q "^force-print: root ADR 0798 ${fake#*:}: " "$WORK/err"; then
    ok
  else
    ng "root ADR 0798 ${fake#*:}: the script ends with 1 for ${fake%:*}"
  fi
done

# root ADR 0800 A1, A2: scripts/samples/kept-pdf.sh ends with 1 when the prod
# build that fails leaves build/pdf, prints no path or that of another PDF,
# and when shem rip rejects the PDF kept.
R800=$WORK/r800
mkdir -p "$R800"
cat >"$R800/golem" <<'SH'
#!/bin/sh
KEPT=.golem/kept-pdf/pdf/0001-dev
case "$*" in
  *"--profile prod"*)
    grep -q no-such-command a.gm || exit 2
    [ "${FAKE:-}" = left ] || rm -rf build/pdf
    [ "${FAKE:-}" != other ] || echo other >"$KEPT/a.pdf"
    [ "${FAKE:-}" = silent ] || printf 'manifest.toml:1:1: warning[G08157]: m\n  %s/a.pdf\n' "$KEPT" >&2
    exit 1 ;;
  *) mkdir -p build/pdf "$KEPT" && echo pdf >build/pdf/a.pdf && cp build/pdf/a.pdf "$KEPT/a.pdf" && echo '{}' >"$KEPT/plates.json" ;;
esac
SH
cat >"$R800/shem" <<'SH'
#!/bin/sh
[ "$1 $2 $3 $4" = "rip .golem/kept-pdf/pdf/0001-dev/a.pdf --plates .golem/kept-pdf/pdf/0001-dev/plates.json" ] && [ -f "$4" ] && [ "${FAKE:-}" != rejects ]
SH
chmod +x "$R800/golem" "$R800/shem"
run env GOLEM="$R800/golem" SHEM="$R800/shem" sh "$HERE/../samples/kept-pdf.sh"
expect "root ADR 0800 A1, A2: both hold" 0 "kept-pdf: A1: no build/pdf, and .golem/kept-pdf/pdf/0001-dev/a.pdf is the PDF of the dev build
kept-pdf: A2: shem rip accepts it with the plates.json next to it"
for fake in left:A1 other:A1 silent:A1 rejects:A2; do
  run env FAKE="${fake%:*}" GOLEM="$R800/golem" SHEM="$R800/shem" sh "$HERE/../samples/kept-pdf.sh"
  if [ "$CODE" = 1 ] && grep -q "^kept-pdf: root ADR 0800 ${fake#*:}: " "$WORK/err"; then
    ok
  else
    ng "root ADR 0800 ${fake#*:}: the script ends with 1 for ${fake%:*}"
  fi
done

# The release gives golem the commit of its source (root ADR 0800), which
# kept.json records.
for build in build-linux.sh build-macos.sh; do
  if grep -B2 'cabal build exe:golem' "$HERE/../release/$build" | grep -q '^GOLEM_COMMIT='; then
    ok
  else
    ng "root ADR 0800: $build builds golem without GOLEM_COMMIT"
  fi
done

# ---------------------------------------------------------------- root ADR 0781
# The release prepares what ci.yml prepares (I4), and the weekly run of
# release.yml neither calls ci.yml nor writes notes (I6).

# fetches: the scripts/fetch-*.sh that the lines of the input run, sorted
fetches() {
  awk '/^ *#/ { next }
    { for (i = 1; i <= NF; i++) if ($i ~ /^scripts\/fetch-[a-z0-9-]+\.sh$/ && (i == 1 || $(i - 1) == "sh" || $(i - 1) == "run:")) print $i }' |
    LC_ALL=C sort -u
}
# r781_i4 CI RELEASE MACOS LINUX: I4 on those files
r781_i4() {
  want=$(job_of "$1" build | fetches)
  [ -n "$want" ] && [ "$want" = "$(fetches <"$3")" ] && [ "$want" = "$(fetches <"$4")" ] || return 1
  want=$(job_of "$1" wasm | fetches)
  [ -n "$want" ] && [ "$want" = "$(job_of "$2" wasm | fetches)" ]
}
R781_MACOS=$HERE/../release/build-macos.sh
R781_LINUX=$HERE/../release/build-linux.sh
if r781_i4 "$CI_YML" "$RELEASE_YML" "$R781_MACOS" "$R781_LINUX"; then ok; else
  ng "root ADR 0781 I4: the release runs the scripts/fetch-*.sh that ci.yml runs"
  job_of "$CI_YML" build | fetches | sed 's/^/  build of ci.yml: /'
  fetches <"$R781_MACOS" | sed 's/^/  build-macos.sh: /'
  fetches <"$R781_LINUX" | sed 's/^/  build-linux.sh: /'
  job_of "$CI_YML" wasm | fetches | sed 's/^/  wasm of ci.yml: /'
  job_of "$RELEASE_YML" wasm | fetches | sed 's/^/  wasm of release.yml: /'
fi
R781=$WORK/r781
mkdir -p "$R781"
# r781_add JOB: ci.yml with a step in JOB that runs scripts/fetch-x.sh
r781_add() { awk -v j="  $1:" '{ print } $0 == j { inj = 1 } inj && /^    steps:( &[a-z-]+)?$/ { print "      - run: sh scripts/fetch-x.sh"; inj = 0 }' "$CI_YML"; }
for j in build wasm; do
  r781_add "$j" >"$R781/ci.yml"
  if job_of "$R781/ci.yml" "$j" | fetches | grep -qx scripts/fetch-x.sh && ! r781_i4 "$R781/ci.yml" "$RELEASE_YML" "$R781_MACOS" "$R781_LINUX"; then ok; else
    ng "root ADR 0781 I4: scripts/fetch-x.sh in the job $j of ci.yml alone fails"
  fi
done
grep -v 'fetch-emet\.sh' "$R781_MACOS" >"$R781/build-macos.sh"
if r781_i4 "$CI_YML" "$RELEASE_YML" "$R781/build-macos.sh" "$R781_LINUX"; then ng "root ADR 0781 I4: build-macos.sh without fetch-emet.sh fails"; else ok; fi
grep -v 'fetch-emet\.sh' "$R781_LINUX" >"$R781/build-linux.sh"
if r781_i4 "$CI_YML" "$RELEASE_YML" "$R781_MACOS" "$R781/build-linux.sh"; then ng "root ADR 0781 I4: build-linux.sh without fetch-emet.sh fails"; else ok; fi
# the container of build has no rustup: emet is made outside it, with the
# documents of the Rust standard library, as those of the wasm job are
if job_of "$RELEASE_YML" build | grep -qF 'GOLEM_EMET_LICENSES=1 sh scripts/fetch-emet.sh --target "$(uname -m)-unknown-linux-musl"' &&
  job_of "$RELEASE_YML" wasm | grep -qF 'GOLEM_EMET_LICENSES=1 sh scripts/fetch-emet.sh --wasm'; then ok; else
  ng "root ADR 0781: release.yml prepares emet and its licences for musl and for wasm"
fi

# if_of WORKFLOW JOB: the if of the job on one line, without its marks
if_of() {
  job_of "$1" "$2" | awk '/^    if:/ { on = 1; sub(/^    if: */, ""); sub(/^>-$/, ""); s = $0; next }
    on && /^      / { sub(/^ +/, ""); s = s (s == "" ? "" : " ") $0; next } { on = 0 } END { print s }'
}
# r781_i6 RELEASE: ci and notes do not run on schedule, and release runs on
# the push of a tag alone: its if is a conjunction (no || outside the
# parentheses) with both conditions
r781_i6() {
  [ "$(if_of "$1" ci)" = "github.event_name != 'schedule'" ] &&
    [ "$(if_of "$1" notes)" = "github.event_name != 'schedule'" ] || return 1
  top=$(if_of "$1" release | sed -e ':a' -e 's/([^()]*)//g' -e 'ta')
  case $top in *'||'*) return 1 ;; esac
  case " $top " in *" && github.event_name == 'push' && github.ref_type == 'tag' && "*) ;; *) return 1 ;; esac
}
if r781_i6 "$RELEASE_YML"; then ok; else
  ng "root ADR 0781 I6: ci and notes are skipped on schedule, and release runs on the push of a tag alone"
  for j in ci notes release; do printf '  %s: %s\n' "$j" "$(if_of "$RELEASE_YML" "$j")"; done
fi
for j in ci notes; do
  awk -v j="  $j:" '/^  [a-z]/ { inj = ($0 == j) } inj && /^    if:/ { next } { print }' "$RELEASE_YML" >"$R781/release.yml"
  if [ -z "$(if_of "$R781/release.yml" "$j")" ] && ! r781_i6 "$R781/release.yml"; then ok; else ng "root ADR 0781 I6: $j without its if fails"; fi
done
sed "s/ github\.event_name == 'push' &&//" "$RELEASE_YML" >"$R781/release.yml"
if r781_i6 "$R781/release.yml"; then ng "root ADR 0781 I6: release without the condition of the push fails"; else ok; fi
sed "s/!cancelled() \&\& /!cancelled() || /" "$RELEASE_YML" >"$R781/release.yml"
if r781_i6 "$R781/release.yml"; then ng "root ADR 0781 I6: release with an || at the top fails"; else ok; fi
if grep -qx '    - cron: "17 15 \* \* 1"' "$RELEASE_YML"; then ok; else ng "root ADR 0781: release.yml runs on Mondays at 15:17 UTC"; fi

# gh run download -n puts the files of the one artifact right under -D
if grep -qF 'gh run download "$RUN" -n golem-linux-x86_64 -D "$RUNNER_TEMP/ci/golem-linux-x86_64"' "$WORKFLOWS/samples-nightly.yml" &&
  grep -qF 'find "$RUNNER_TEMP/ci/golem-linux-x86_64" -type f -name golem' "$WORKFLOWS/samples-nightly.yml"; then ok; else
  ng "root ADR 0781 A5: samples-nightly.yml downloads golem where it looks for it"
fi

# ---------------------------------------------------------------- root ADR 0814
# The runners that make outputs are the job build-outputs, apart from the
# tests, and the jobs that use their artifacts need it.

R814=$WORK/r814
mkdir -p "$R814"
# r814_attr WORKFLOW JOB KEY: the value of KEY of the job
r814_attr() { job_of "$1" "$2" | sed -n "s/^    $3: *//p"; }
# r814_steps WORKFLOW JOB: the lines of the steps of the job but the
# comments, those of the job with the anchor when they are its alias
r814_steps() {
  r814_alias=$(job_of "$1" "$2" | sed -n 's/^    steps: \*\([a-z-]*\)$/\1/p')
  if [ -n "$r814_alias" ]; then
    awk -v a="    steps: &$r814_alias" '$0 == a { on = 1; next } on && /^ ? ? ? ?[^ #]/ { exit } on && !/^ *(#|$)/' "$1"
  else
    job_of "$1" "$2" | awk '/^    steps:/ { on = 1; next } on && /^    [^ #]/ { on = 0 } on && !/^ *(#|$)/'
  fi
}
# r814_i1 WORKFLOW: build-outputs has the three runners of the outputs
# alone, under its name and on the conditions of build, and build has none
r814_i1() {
  [ "$(matrix_rows "$1" build-outputs)" = "ubuntu-24.04 outputs false false true false none golem
ubuntu-24.04 outputs-checks false true false false none golem
ubuntu-24.04-arm outputs false true false false none golem" ] || { echo "the matrix of build-outputs is not the three runners of the outputs" >&2; return 1; }
  if matrix_rows "$1" | awk '$2 ~ /^outputs/ || $4 != "false" || $5 != "false"' | grep -q .; then echo "build has a runner of the outputs" >&2; return 1; fi
  [ "$(r814_attr "$1" build-outputs name)" = 'build-outputs (${{ matrix.runner }}, ${{ matrix.part }})' ] || { echo "the name of build-outputs" >&2; return 1; }
  for r814_key in needs if timeout-minutes runs-on; do
    [ -n "$(r814_attr "$1" build "$r814_key")" ] && [ "$(r814_attr "$1" build-outputs "$r814_key")" = "$(r814_attr "$1" build "$r814_key")" ] || { echo "$r814_key of build-outputs is not that of build" >&2; return 1; }
  done
}
# r814_i2 WORKFLOW: the steps of build and of build-outputs are equal
r814_i2() {
  r814_steps "$1" build >"$R814/steps-build"
  r814_steps "$1" build-outputs >"$R814/steps-outputs"
  [ -s "$R814/steps-build" ] && cmp -s "$R814/steps-build" "$R814/steps-outputs"
}
# r814_uses WORKFLOW JOB: "up NAME" of each artifact that the job uploads
# and "down NAME" of each that it downloads from its run, for each row of
# its matrix whose values meet the if of the step. An if is a conjunction
# (&&) of matrix.KEY and matrix.KEY == 'VALUE', or failure() at its start,
# which is taken for true; any other fails, so that nothing is guessed. A
# pattern of a download is written as it is, and an expression that is not
# of the row as *
# (the first awk reads to the end: the awk of macOS 15 writes an error when its
# reader has gone)
r814_uses() {
  { job_of "$1" "$2" | awk '/^    steps:/ { on = 1 } !on'; echo "    steps:"; r814_steps "$1" "$2"; } | awk '
    function flush(   r, i, n, t, w, k, v, met, a) {
      if (kind == "") return
      if (name == "") { print "an artifact without a name" >"/dev/stderr"; exit 3 }
      for (r = 1; r <= (nr ? nr : 1); r++) {
        met = 1
        n = cond == "" ? 0 : split(cond, t, " && ")
        for (i = 1; i <= n; i++) {
          if (i == 1 && t[i] == "failure()") break
          if (t[i] !~ /^matrix\.[a-z_]+( == \047[^\047]*\047)?$/) { print "an if that is not read: " cond >"/dev/stderr"; exit 3 }
          split(t[i], w, " == ")
          k = substr(w[1], 8)
          v = w[2]; gsub(/\047/, "", v)
          if (v == "" ? M[r, k] != "true" : M[r, k] != v) met = 0
        }
        if (!met) continue
        a = name
        for (k in K) gsub("[$][{][{] matrix[.]" k " [}][}]", M[r, k], a)
        gsub(/[$][{][{][^}]*[}][}]/, "*", a)
        print kind, a
      }
    }
    /^    steps:/ { steps = 1; next }
    !steps && /^          - [a-z_]+: / { nr++; k = $2; sub(/:$/, "", k); M[nr, k] = $3; K[k]; next }
    !steps && /^            [a-z_]+: / { k = $1; sub(/:$/, "", k); M[nr, k] = $2; K[k]; next }
    !steps { next }
    /^      - / { flush(); kind = ""; name = ""; cond = "" }
    /uses: actions\/upload-artifact@/ { kind = "up" }
    /uses: actions\/download-artifact@/ { kind = "down" }
    /^(      - |        )if: / { cond = $0; sub(/^.{8}if: /, "", cond) }
    /^          (name|pattern): / { name = $0; sub(/^ *(name|pattern): */, "", name) }
    END { flush() }' | LC_ALL=C sort -u
}
# r814_i3 WORKFLOW: a job that downloads an artifact of its run needs every
# job that uploads it, and there is one
r814_i3() {
  : >"$R814/up"
  : >"$R814/down"
  for r814_job in $(ci_jobs "$1"); do
    r814_called=$(job_of "$1" "$r814_job" | sed -n 's/^    uses: \.\/\.github\/workflows\///p')
    if [ -n "$r814_called" ]; then
      # what a workflow that the job calls uploads is of the job, with the
      # names that are for a call without inputs, and what it downloads is of
      # its own jobs (root ADR 0883)
      if job_of "$1" "$r814_job" | grep -q '^    with:'; then echo "$r814_job calls $r814_called with inputs" >&2; return 1; fi
      sed "s/[$]{{ inputs[.][a-z]* || '\([^']*\)' }}/\1/" "$HERE/../../.github/workflows/$r814_called" >"$R814/called.yml"
      for r814_inner in $(ci_jobs "$R814/called.yml"); do r814_uses "$R814/called.yml" "$r814_inner" | sed -n '/^up /p'; done
    else
      r814_uses "$1" "$r814_job"
    fi >"$R814/uses" 2>"$R814/uses-err" || return 1
    if [ -s "$R814/uses-err" ]; then cat "$R814/uses-err" >&2; return 1; fi
    sed -n "s/^up /$r814_job /p" "$R814/uses" >>"$R814/up"
    sed -n "s/^down /$r814_job /p" "$R814/uses" >>"$R814/down"
  done
  [ -s "$R814/down" ] || { echo "no job downloads an artifact" >&2; return 1; }
  r814_code=0
  while read -r r814_job r814_want; do
    r814_from=
    while read -r r814_by r814_name; do
      # shellcheck disable=SC2254 # the pattern of a download
      case "$r814_name" in $r814_want) ;; *) continue ;; esac
      r814_from=$r814_by
      case " $(r814_attr "$1" "$r814_job" needs | tr -d '[],' ) " in
        *" $r814_by "*) ;;
        *) echo "$r814_job downloads $r814_want of $r814_by without needing it" >&2; r814_code=1 ;;
      esac
    done <"$R814/up"
    [ -n "$r814_from" ] || { echo "no job uploads $r814_want, which $r814_job downloads" >&2; r814_code=1; }
  done <"$R814/down"
  return "$r814_code"
}
# r814_i4 WORKFLOW: no step asks for the artifacts of the run nor for the
# state of its jobs; ci reads the list of the jobs for their logs
# (docs/adr/0245)
r814_i4() {
  for r814_job in $(ci_jobs "$1"); do
    r814_steps "$1" "$r814_job" >"$R814/job"
    r814_asks='wait-pdfs|download-artifact\.sh|WAIT_FOR_JOB|actions/runs/[^ ]*/artifacts|gh run (view|watch|download)'
    [ "$r814_job" = ci ] || r814_asks="$r814_asks|actions/runs/[^ ]*/jobs"
    if grep -E "$r814_asks" "$R814/job" >&2; then return 1; fi
  done
}

run r814_i1 "$CI_YML"
expect "root ADR 0814 I1: build-outputs has the three runners of the outputs, and build has none" 0
awk '{ print } /^  build:$/ { on = 1 } on && /^        include:$/ { on = 0
  printf "          - runner: ubuntu-24.04\n            part: outputs\n            tests: false\n            outputs: false\n            artifacts: true\n            env: false\n            suites: none\n            build: golem\n" }' "$CI_YML" >"$R814/i1.yml"
run r814_i1 "$R814/i1.yml"
if [ "$CODE" = 1 ] && grep -qx 'build has a runner of the outputs' "$WORK/err"; then ok; else ng "root ADR 0814 I1: a runner of the outputs left in build is found"; fi

run r814_i2 "$CI_YML"
expect "root ADR 0814 I2: the steps of build and of build-outputs are equal" 0
# r814_copied CHANGE: ci.yml whose build-outputs has a copy of the steps of
# build, with CHANGE made by sed
r814_copied() {
  r814_steps "$CI_YML" build | sed "$1" >"$R814/copy"
  awk -v copy="$R814/copy" '$0 == "  build-outputs:" { on = 1 }
    on && /^    steps:/ { print "    steps:"; while ((getline line <copy) > 0) print line; on = 0; next } { print }' "$CI_YML"
}
r814_copied '' >"$R814/i2.yml"
run r814_i2 "$R814/i2.yml"
if [ "$CODE" = 0 ] && ! grep -q '^    steps: \*' "$R814/i2.yml"; then ok; else ng "root ADR 0814 I2: a copy of the steps is equal to them"; fi
r814_copied 's/^        run: sh scripts\/ci\/driver-watchdog\.sh$/        run: true/' >"$R814/i2.yml"
run r814_i2 "$R814/i2.yml"
if [ "$CODE" = 1 ] && [ -s "$R814/steps-outputs" ]; then ok; else ng "root ADR 0814 I2: a step of build-outputs that is changed is found"; fi

run r814_i3 "$CI_YML"
expect "root ADR 0814 I3: a job that downloads an artifact of its run needs the job that uploads it" 0
# the jobs and the artifacts that I3 reads, so that it does not hold for
# want of any
if [ "$(LC_ALL=C sort "$R814/down" | tr '\n' ';')" = "build latex-import-wasm;build native-deps-ubuntu-24.04;build native-deps-ubuntu-24.04-arm;build-outputs latex-import-wasm;build-outputs native-deps-ubuntu-24.04;build-outputs native-deps-ubuntu-24.04-arm;cache-dist latex-import-wasm;cache-dist native-deps-*;determinism determinism-*;editors-lsp golem-linux-x86_64;emet-sources native-deps-ubuntu-24.04;parser-fmt-manuscripts golem-linux-x86_64;sample-papers golem-linux-x86_64;verapdf conformance-pdfs;visual visual-pdfs;wasm-compare golem-wasm;wasm-compare wasm-native-list;" ]; then ok; else
  ng "root ADR 0814 I3: the artifacts that the jobs download"
  sed 's/^/  /' "$R814/down"
fi
for r814_user in determinism visual editors-lsp verapdf parser-fmt-manuscripts sample-papers; do
  if [ "$(r814_attr "$CI_YML" "$r814_user" needs)" = '[changes, build-outputs]' ]; then ok; else ng "root ADR 0814 I3: $r814_user needs changes and build-outputs"; fi
done
awk '$0 == "  verapdf:" { on = 1 } on && /^    needs:/ { print "    needs: [changes]"; on = 0; next } { print }' "$CI_YML" >"$R814/i3.yml"
run r814_i3 "$R814/i3.yml"
if [ "$CODE" = 1 ] && grep -qx 'verapdf downloads conformance-pdfs of build-outputs without needing it' "$WORK/err"; then ok; else ng "root ADR 0814 I3: verapdf without build-outputs in its needs is found"; fi
sed 's/^          name: conformance-pdfs$/          name: other-pdfs/' "$CI_YML" | awk '/name: other-pdfs$/ && !n++ { sub(/other/, "conformance") } { print }' >"$R814/i3.yml"
run r814_i3 "$R814/i3.yml"
if [ "$CODE" = 1 ] && grep -qx 'no job uploads other-pdfs, which verapdf downloads' "$WORK/err"; then ok; else ng "root ADR 0814 I3: an artifact that no job uploads is found"; fi

run r814_i4 "$CI_YML"
expect "root ADR 0814 I4: no step waits for the artifact of another job" 0
for r814_step in 'timeout -k 10 3600 sh scripts/visual/wait-pdfs.sh "$GITHUB_RUN_ID" 1 x' 'gh api "repos/x/y/actions/runs/$GITHUB_RUN_ID/artifacts?name=visual-pdfs"'; do
  # as an environment variable: awk -v would read its backslashes
  R814_STEP=$r814_step awk '{ print } $0 == "  verapdf:" { on = 1 } on && /^    steps:$/ { print "      - run: " ENVIRON["R814_STEP"]; on = 0 }' "$CI_YML" >"$R814/i4.yml"
  run r814_i4 "$R814/i4.yml"
  if [ "$CODE" = 1 ] && grep -qF "$r814_step" "$WORK/err"; then ok; else ng "root ADR 0814 I4: a step that runs $r814_step is found"; fi
done
if [ ! -e "$HERE/../visual/wait-pdfs.sh" ] && [ ! -e "$HERE/download-artifact.sh" ]; then ok; else ng "root ADR 0814 I4: the scripts that waited for artifacts are gone"; fi
# the limits of the jobs that waited
for r814_limit in visual:40 editors-lsp:40 verapdf:20; do
  if [ "$(r814_attr "$CI_YML" "${r814_limit%:*}" timeout-minutes)" = "${r814_limit#*:}" ]; then ok; else ng "root ADR 0814: ${r814_limit%:*} has a timeout of ${r814_limit#*:} minutes"; fi
done
if job_of "$CI_YML" wasm-compare | grep -qF 'sh scripts/wasm/compare.sh --check wasm-native-list.txt golem-wasm/wasm-list.txt' &&
  ! job_of "$CI_YML" wasm | grep -qF 'compare.sh --check' &&
  [ "$(r814_attr "$CI_YML" wasm-compare needs)" = '[changes, build-outputs, wasm]' ] &&
  [ "$(r814_attr "$CI_YML" wasm-compare if)" = "needs.changes.outputs.build == 'true'" ]; then ok; else
  ng "root ADR 0814: wasm-compare, not wasm, compares the lists of golem.wasm and of golem"
fi

# I5: three runs, newest first: 4003 with a build-outputs that failed, 4002
# with one that was cancelled, and 4001, whose jobs all succeeded
mkdir -p "$R814/bin" "$R814/logs"
cat >"$R814/bin/gh" <<'FAKE'
#!/bin/sh
jobs() {
  printf '{"jobs":[{"id":%s1,"name":"build (ubuntu-24.04, tests-rest-b)","conclusion":"success"},{"id":%s2,"name":"build-outputs (ubuntu-24.04, outputs)","conclusion":"%s"},{"id":%s3,"name":"scripts-linux","conclusion":"success"},{"id":%s4,"name":"scripts-macos","conclusion":"success"}]}\n' "$1" "$1" "$2" "$1" "$1"
}
case "$*" in
  *"run list"*) printf '%s\n' 4003 4002 4001 ;;
  *"actions/runs/4003/jobs"*) jobs 4003 failure ;;
  *"actions/runs/4002/jobs"*) jobs 4002 cancelled ;;
  *"actions/runs/4001/jobs"*) jobs 4001 success ;;
  *"actions/jobs/"*"/logs"*) cat "$R814_LOGS/$(printf '%s\n' "$*" | sed -n 's#.*actions/jobs/\([0-9]*\)/logs.*#\1#p')" ;;
  *) echo "fake gh: unexpected: $*" >&2; exit 1 ;;
esac
FAKE
chmod +x "$R814/bin/gh"
for r814_id in 40011 40012 40013 40014; do : >"$R814/logs/$r814_id"; done
run env PATH="$R814/bin:$PATH" R814_LOGS="$R814/logs" GH_REPO=tett23/golem sh "$HERE/test-skips.sh"
expect "root ADR 0814 I5: a run whose build-outputs alone failed or was cancelled is not counted" 0 0
if grep -q 4003 "$WORK/err" && grep -q 4002 "$WORK/err"; then ok; else ng "root ADR 0814 I5: the runs left out are written"; fi
printf '2026-12-26T00:00:00Z 1 tests skipped: no qpdf\n' >"$R814/logs/40012"
run env PATH="$R814/bin:$PATH" R814_LOGS="$R814/logs" GH_REPO=tett23/golem sh "$HERE/test-skips.sh"
expect "root ADR 0814 I5: the skips in the log of build-outputs are counted" 0 1

# I6: r814_gate BUILD [JOB=RESULT]...: the needs of ci with those results,
# and success for the other jobs
r814_gate() {
  r814_build=$1
  shift
  for r814_need in $(gate --names); do
    case " $* " in *" $r814_need="*) ;; *) set -- "$@" "$r814_need=success" ;; esac
  done
  needs "$r814_build" "$@"
}
r814_gate true build-outputs=failure determinism=skipped visual=skipped editors-lsp=skipped verapdf=skipped parser-fmt-manuscripts=skipped sample-papers=skipped wasm-compare=skipped >"$WORK/in"
run gate
if [ "$CODE" = 1 ] && grep -qx 'gate: build-outputs: failure' "$WORK/err" && grep -qx 'gate: visual: skipped' "$WORK/err"; then ok; else ng "root ADR 0814 I6: a build-outputs that failed, with its users skipped, fails"; fi
for r814_job in build-outputs wasm-compare; do
  for r814_result in failure cancelled skipped; do
    r814_gate true "$r814_job=$r814_result" >"$WORK/in"
    run gate
    if [ "$CODE" = 1 ] && grep -qx "gate: $r814_job: $r814_result" "$WORK/err"; then ok; else ng "root ADR 0814 I6: $r814_job that is $r814_result on a build fails"; fi
  done
done
r814_gate false build-outputs=skipped wasm-compare=skipped >"$WORK/in"
run gate
expect "root ADR 0814 I6: build-outputs and wasm-compare may be skipped on a docs-only change" 0
: >"$WORK/in"

if sh "$HERE/../bench/typesetting/test.sh"; then
  ok
else
  ng "root ADR 0824 I1 and I2: comparison thresholds and measurement validation"
fi

: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- root ADR 0815
# native-deps builds emet and sofel once for each architecture, for build,
# build-outputs and cache-dist, and keeps their archives in its own cache.

R815=$WORK/r815
R815_T=x86_64-unknown-linux-gnu
mkdir -p "$R815/src/third_party"
for r815_kind in emet sofel; do
  mkdir -p "$R815/src/third_party/$r815_kind/$R815_T/include" "$R815/src/third_party/$r815_kind/$R815_T/lib"
  printf 'v1\n' >"$R815/src/third_party/$r815_kind/$R815_T/VERSION"
  printf 'header\n' >"$R815/src/third_party/$r815_kind/$R815_T/include/$r815_kind.h"
  printf 'libdata\n' >"$R815/src/third_party/$r815_kind/$R815_T/lib/lib$r815_kind.a"
done
run env GOLEM_ROOT="$R815/src" sh "$HERE/native-deps.sh" pack "$R815/art" "$R815_T"
expect "root ADR 0815 I1: pack takes emet and sofel" 0
if [ -f "$R815/art/SHA256SUMS" ] &&
  [ "$(sed 's/^[0-9a-f]*  //' "$R815/art/SHA256SUMS")" = "$(cd "$R815/art" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort)" ] &&
  [ "$(wc -l <"$R815/art/SHA256SUMS" | tr -d ' ')" = 6 ] &&
  grep -q "  sofel/$R815_T/lib/libsofel.a\$" "$R815/art/SHA256SUMS" && grep -q "  emet/$R815_T/lib/libemet.a\$" "$R815/art/SHA256SUMS"; then ok; else
  ng "root ADR 0815 I1: SHA256SUMS lists every file of emet and of sofel"
fi
for r815_kind in emet sofel; do
  rm -rf "$R815/lack"
  cp -R "$R815/src" "$R815/lack"
  rm -r "$R815/lack/third_party/$r815_kind"
  run env GOLEM_ROOT="$R815/lack" sh "$HERE/native-deps.sh" pack "$R815/lack-art" "$R815_T"
  if [ "$CODE" = 1 ] && grep -q "missing .*/$r815_kind/" "$WORK/err"; then ok; else ng "root ADR 0815 I1: pack fails without $r815_kind"; fi
done
# r815_i1 WORKFLOW: every runner of native-deps builds both and packs them
r815_i1() {
  job_of "$1" native-deps >"$R815/job"
  if grep -Eq 'with[_-]sofel|WITH_SOFEL' "$R815/job"; then echo "native-deps chooses the runners that build sofel" >&2; return 1; fi
  for r815_f in fetch-sofel fetch-emet; do
    awk -v s="run: sh scripts/$r815_f.sh" '
      function flush() { if (found && !cond) good = 1; found = cond = 0 }
      /^      - / { flush() } /^(      - |        )if: / { cond = 1 }
      { l = $0; sub(/^ *(- )?/, "", l); if (l == s) found = 1 }
      END { flush(); exit !good }' "$R815/job" || { echo "native-deps does not run $r815_f.sh on every runner" >&2; return 1; }
  done
}
run r815_i1 "$CI_YML"
expect "root ADR 0815 I1: both runners of native-deps build emet and sofel" 0
awk '/^  native-deps:$/ { on = 1 } on && /fetch-sofel\.sh$/ { print "        if: matrix.with_sofel"; on = 0 } { print }' "$CI_YML" >"$R815/i1.yml"
run r815_i1 "$R815/i1.yml"
if [ "$CODE" = 1 ]; then ok; else ng "root ADR 0815 I1: a runner of native-deps without sofel is found"; fi

# r815_i2 WORKFLOW: a job that runs fetch-sofel.sh or fetch-emet.sh for the
# native target is native-deps, or emet, which tests the fetch, or needs
# native-deps and unpacks its artifact before; the jobs are left in
# $R815/users
r815_i2() {
  : >"$R815/users"
  r815_code=0
  for r815_job in $(ci_jobs "$1"); do
    r814_steps "$1" "$r815_job" >"$R815/steps"
    r815_fetch=$(grep -nE 'scripts/fetch-(sofel|emet)\.sh( |$)' "$R815/steps" | grep -v -e '--wasm' | sed -n '1s/:.*//p')
    [ -n "$r815_fetch" ] || continue
    echo "$r815_job" >>"$R815/users"
    case "$r815_job" in native-deps | emet) continue ;; esac
    case " $(r814_attr "$1" "$r815_job" needs | tr -d '[],') " in
      *" native-deps "*) ;;
      *) echo "$r815_job builds emet or sofel without needing native-deps" >&2; r815_code=1 ;;
    esac
    r815_unpack=$(grep -n 'scripts/ci/native-deps\.sh unpack' "$R815/steps" | sed -n '1s/:.*//p')
    [ -n "$r815_unpack" ] && [ "$r815_unpack" -lt "$r815_fetch" ] || { echo "$r815_job runs a fetch before native-deps.sh unpack" >&2; r815_code=1; }
  done
  return "$r815_code"
}
run r815_i2 "$CI_YML"
expect "root ADR 0815 I2: the jobs that use emet and sofel take them from native-deps" 0
if [ "$(LC_ALL=C sort "$R815/users" | tr '\n' ' ')" = "build build-outputs cache-dist emet-sources native-deps " ]; then ok; else ng "root ADR 0815 I2: the jobs that run fetch-sofel.sh or fetch-emet.sh"; sed 's/^/  /' "$R815/users"; fi
awk '/^  cache-dist:$/ { on = 1 } on && /^    needs:/ { print "    needs: changes"; on = 0; next } { print }' "$CI_YML" >"$R815/i2.yml"
run r815_i2 "$R815/i2.yml"
if [ "$CODE" = 1 ] && grep -qx 'cache-dist builds emet or sofel without needing native-deps' "$WORK/err"; then ok; else ng "root ADR 0815 I2: cache-dist that does not need native-deps is found"; fi
awk '/^  cache-dist:$/ { on = 1 } on && /name: Restore the archives|id: downloads$/ { print "      - run: sh scripts/fetch-sofel.sh"; on = 0 } { print }' "$CI_YML" >"$R815/i2.yml"
run r815_i2 "$R815/i2.yml"
if [ "$CODE" = 1 ] && [ "$(cat "$WORK/err")" = 'cache-dist runs a fetch before native-deps.sh unpack' ]; then ok; else ng "root ADR 0815 I2: cache-dist that runs fetch-sofel.sh before the unpack is found"; fi

# I3: one byte of sofel changed
if [ -f "$R815/art/sofel/$R815_T/lib/libsofel.a" ]; then
  printf 'libdatb\n' >"$R815/art/sofel/$R815_T/lib/libsofel.a"
fi
mkdir -p "$R815/dst"
run env GOLEM_ROOT="$R815/dst" sh "$HERE/native-deps.sh" unpack "$R815/art"
if [ "$CODE" = 1 ] && grep -q "SHA-256 mismatch for sofel/$R815_T/lib/libsofel.a" "$WORK/err" && [ ! -e "$R815/dst/third_party" ]; then ok; else
  ng "root ADR 0815 I3: an artifact with a changed sofel is not unpacked"
fi

# r815_cache WORKFLOW JOB: "restore KEY" and "save KEY IF" of each step of
# the job that restores or saves third_party/downloads
r815_cache() {
  r814_steps "$1" "$2" | awk '
    function flush() { if (kind != "" && dl) print kind, key (kind == "save" ? " " cond : ""); kind = key = cond = ""; dl = 0 }
    /^      - / { flush() }
    /uses: actions\/cache\/restore@/ { kind = "restore" }
    /uses: actions\/cache\/save@/ { kind = "save" }
    /uses: actions\/cache@/ { kind = "both" }
    /^          path: third_party\/downloads$/ { dl = 1 }
    /^          key: / { key = $0; sub(/^ *key: /, "", key) }
    /^(      - |        )if: / { cond = $0; sub(/^.{8}if: /, "", cond) }
    END { flush() }'
}
R815_ENV='${{ runner.os }}-${{ runner.arch }}'
R815_NATIVE="downloads-native-$R815_ENV-\${{ hashFiles('scripts/fetch-sofel.sh', 'scripts/fetch-emet.sh') }}"
R815_BUILD="downloads-build-$R815_ENV-\${{ hashFiles('scripts/fetch-wasmtime.sh') }}"
R815_SAVE="save \${{ steps.downloads.outputs.cache-primary-key }} github.event_name == 'push' && github.ref == 'refs/heads/main' && steps.downloads.outputs.cache-hit != 'true'"
# r815_i4 WORKFLOW: native-deps alone restores downloads-native-, by the
# hash of the two scripts, and saves it on a push to main that missed
r815_i4() {
  [ "$(r815_cache "$1" native-deps)" = "restore $R815_NATIVE
$R815_SAVE" ] || { echo "the cache of native-deps" >&2; return 1; }
  for r815_job in $(ci_jobs "$1"); do
    [ "$r815_job" != native-deps ] || continue
    r814_steps "$1" "$r815_job" >"$R815/steps"
    if grep -q 'downloads-native-' "$R815/steps"; then echo "$r815_job uses the cache of native-deps" >&2; return 1; fi
  done
}
run r815_i4 "$CI_YML"
expect "root ADR 0815 I4: native-deps alone restores and saves the archives of emet and sofel" 0
awk '/^  native-deps:$/ { on = 1 } on && /^        if: github\.event_name/ { print "        if: steps.downloads.outputs.cache-hit != \047true\047"; on = 0; next } { print }' "$CI_YML" >"$R815/i4.yml"
run r815_i4 "$R815/i4.yml"
if [ "$CODE" = 1 ] && ! cmp -s "$CI_YML" "$R815/i4.yml"; then ok; else ng "root ADR 0815 I4: a save of the archives on a pull request is found"; fi

# I5: the archives of build are those of wasmtime alone
for r815_job in build build-outputs; do
  if [ "$(r815_cache "$CI_YML" "$r815_job")" = "restore $R815_BUILD" ]; then ok; else ng "root ADR 0815 I5: $r815_job restores the archives by the hash of fetch-wasmtime.sh"; fi
done
if [ "$(r815_cache "$CI_YML" cache-dist)" = "restore $R815_BUILD
$R815_SAVE" ]; then ok; else ng "root ADR 0815 I5: cache-dist restores and saves the archives by the hash of fetch-wasmtime.sh"; fi
if [ -z "$(sed -n 's/^ *key: \(downloads-build-\)/\1/p' "$WORKFLOWS"/*.yml | grep -vxF "$R815_BUILD")" ] &&
  [ -z "$(sed -n 's/^ *key: \(downloads-native-\)/\1/p' "$WORKFLOWS"/*.yml | grep -vxF "$R815_NATIVE")" ]; then ok; else
  ng "root ADR 0815 I4, I5: every workflow names the two caches by the same keys"
fi
# the jobs that fetch all three restore both caches in the same place
for r815_at in "budget.yml measure-long-paragraph" "debug-rts-nightly.yml suites"; do
  if [ "$(r815_cache "$WORKFLOWS/${r815_at% *}" "${r815_at#* }")" = "restore $R815_BUILD
restore $R815_NATIVE" ]; then ok; else ng "root ADR 0815: $r815_at restores the archives of wasmtime and those of emet and sofel"; fi
done
: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- root ADR 0816
# With GHC and cabal restored from their cache, haskell-actions/setup, and
# so ghcup, does not run. The versions and PATH of a run (I2, I4) are in its
# log; here is the shape of the steps.

R816=$WORK/r816
mkdir -p "$R816"
R816_KEY='ghc-${{ env.GHC_VERSION }}-${{ runner.os }}-${{ runner.arch }}-${{ env.ImageOS }}-slim-cabal-${{ env.CABAL_VERSION }}'
R816_HIT="steps.ghc.outputs.cache-hit == 'true'"
R816_MISS="steps.ghc.outputs.cache-hit != 'true'"
# FILE JOB of each job that reads the key -slim-cabal-
R816_JOBS='ci.yml build
ci.yml build-outputs
ci.yml cache-dist
wasm-tests.yml native
debug-rts-nightly.yml suites
parser-fmt-proofs.yml prove'
# r816_at TEXT: "NUMBER IF" of each step of $R816/steps that has a line
# with TEXT, with the number of the step in the job
r816_at() {
  awk -v t="$1" '
    function flush() { if (found) print n, cond; found = 0; cond = "" }
    /^      - / { flush(); n++ }
    { u = $0; sub(/^      - /, "        ", u) }
    u ~ /^        if: / { cond = u; sub(/^        if: /, "", cond) }
    index($0, t) { found = 1 }
    END { flush() }' "$R816/steps"
}
# r816_nr TEXT, r816_if TEXT: the number and the if: of the first such step
r816_nr() { r816_at "$1" | sed -n '1s/ .*//p'; }
r816_if() { r816_at "$1" | sed -n '1s/^[0-9]* //p'; }
# r816_job DIRECTORY FILE JOB: the steps of the job, and its if: in
# $r816_base when the job runs its steps of GHC on some rows only
r816_job() {
  r814_steps "$1/$2" "$3" >"$R816/steps"
  [ -s "$R816/steps" ] || { echo "$2: no job $3" >&2; return 1; }
  r816_base=$(r816_if 'run: echo "CABAL_DIR=$HOME/.cabal" >> "$GITHUB_ENV"')
}
# r816_i1 DIRECTORY FILE JOB: haskell-actions/setup runs only when the
# cache of GHC missed, after it
r816_i1() {
  r816_job "$@" || return 1
  [ "$(r816_at 'uses: haskell-actions/setup@' | wc -l | tr -d ' ')" = 1 ] || { echo "$2: $3: haskell-actions/setup is not one step" >&2; return 1; }
  [ "$(r816_if 'uses: haskell-actions/setup@')" = "${r816_base:+$r816_base && }$R816_MISS" ] || { echo "$2: $3: haskell-actions/setup runs when GHC is cached" >&2; return 1; }
  [ "$(r816_nr '- id: ghc')" = "$(r816_nr "key: $R816_KEY")" ] && [ -n "$(r816_nr '- id: ghc')" ] || { echo "$2: $3: ghc is not the cache of GHC" >&2; return 1; }
  [ "$(r816_nr '- id: ghc')" -lt "$(r816_nr 'uses: haskell-actions/setup@')" ] || { echo "$2: $3: the cache of GHC is after haskell-actions/setup" >&2; return 1; }
  if grep -q 'steps\.\(setup\|cabal\)\.outputs\.' "$R816/steps"; then echo "$2: $3: a step reads an output of haskell-actions/setup" >&2; return 1; fi
}
# r816_i2 DIRECTORY FILE JOB: the versions are checked always, after GHC
# is on the PATH and before cabal is used
r816_i2() {
  r816_job "$@" || return 1
  r816_path=$(r816_nr 'echo "$GHC_DIR/bin" >> "$GITHUB_PATH"')
  r816_check=$(r816_nr 'test "$(ghc --numeric-version)" = "$GHC_VERSION"')
  [ -n "$r816_path" ] && [ -n "$r816_check" ] && [ "$r816_path" -lt "$r816_check" ] &&
    [ "$r816_check" = "$(r816_nr 'test "$(cabal --numeric-version)" = "$CABAL_VERSION"')" ] || { echo "$2: $3: the versions are not checked after GHC is on the PATH" >&2; return 1; }
  [ "$(r816_if 'test "$(ghc --numeric-version)" = "$GHC_VERSION"')" = "$r816_base" ] && [ "$(r816_if 'echo "$GHC_DIR/bin" >> "$GITHUB_PATH"')" = "$r816_base" ] || { echo "$2: $3: the versions are not checked always" >&2; return 1; }
  for r816_use in 'cabal update' 'cabal build' 'cabal test'; do
    r816_n=$(r816_nr "$r816_use")
    [ -z "$r816_n" ] || [ "$r816_check" -lt "$r816_n" ] || { echo "$2: $3: $r816_use is before the check of the versions" >&2; return 1; }
  done
}
# r816_i3 DIRECTORY FILE JOB: the directories of cabal are checked always;
# without setup, cabal makes its configuration before
r816_i3() {
  r816_job "$@" || return 1
  r816_init=$(r816_nr '[ -f "$CABAL_DIR/config" ] || cabal user-config init')
  r816_dirs=$(r816_nr 'test "$(cabal path -z --store-dir)" = "$HOME/.cabal/store"')
  [ -n "$r816_init" ] && [ "$(r816_if 'cabal user-config init')" = "$R816_HIT" ] || { echo "$2: $3: a hit does not make the configuration of cabal" >&2; return 1; }
  [ -n "$r816_dirs" ] && [ "$(r816_nr 'echo "$GHC_DIR/bin" >> "$GITHUB_PATH"')" -lt "$r816_init" ] && [ "$r816_init" -lt "$r816_dirs" ] || { echo "$2: $3: the order of PATH, the configuration and the check" >&2; return 1; }
  [ "$(r816_if 'cabal path -z --store-dir')" = "$r816_base" ] || { echo "$2: $3: the directories are not checked always" >&2; return 1; }
  for r816_dir in config-file:config remote-repo-cache:packages; do
    [ "$(r816_nr "test \"\$(cabal path -z --${r816_dir%:*})\" = \"\$HOME/.cabal/${r816_dir#*:}\"")" = "$r816_dirs" ] || { echo "$2: $3: ${r816_dir%:*} is not checked" >&2; return 1; }
  done
}
# r816_i4 DIRECTORY FILE JOB: a hit adds to PATH what setup adds, in its
# order (src/installer.ts and src/setup-haskell.ts of v2.13.1), before GHC
r816_i4() {
  r816_job "$@" || return 1
  [ "$(sed -n '/- id: ghc$/,/numeric-version/s/^ *echo "\(.*\)" >> "\$GITHUB_PATH"$/\1/p' "$R816/steps")" = '$HOME/.ghcup/bin
$HOME/.cabal/bin
$GHC_DIR/bin' ] || { echo "$2: $3: what is added to PATH" >&2; return 1; }
  [ "$(r816_if 'echo "$HOME/.ghcup/bin" >> "$GITHUB_PATH"')" = "$R816_HIT" ] && [ "$(r816_if 'echo "$HOME/.cabal/bin" >> "$GITHUB_PATH"')" = "$R816_HIT" ] || { echo "$2: $3: the PATH of setup is added on another condition" >&2; return 1; }
}
printf '%s\n' "$R816_JOBS" >"$R816/jobs"
while read -r r816_file r816_name; do
  for r816_n_of in 1 2 3 4; do
    run "r816_i$r816_n_of" "$WORKFLOWS" "$r816_file" "$r816_name"
    expect "root ADR 0816 I$r816_n_of: $r816_file: $r816_name" 0
  done
done <"$R816/jobs"

# the jobs that save the cache put cabal in it, when it missed
for r816_name in build build-outputs cache-dist; do
  r816_job "$WORKFLOWS" ci.yml "$r816_name"
  if [ "$(r816_if 'cp -L "$(command -v cabal)" "$GHC_DIR/bin/cabal"')" = "$R816_MISS" ] &&
    [ "$(r816_nr 'uses: haskell-actions/setup@')" -lt "$(r816_nr 'cp -L "$(command -v cabal)" "$GHC_DIR/bin/cabal"')" ] &&
    [ "$(r816_nr 'cp -L "$(command -v cabal)" "$GHC_DIR/bin/cabal"')" -lt "$(r816_nr 'echo "$GHC_DIR/bin" >> "$GITHUB_PATH"')" ]; then ok; else
    ng "root ADR 0816 I2: ci.yml: $r816_name copies cabal into the directory of GHC after setup"
  fi
done

# r816_i5 DIRECTORY: every key of a slim GHC is the one of ci.yml, in the
# jobs above, and their workflows have the same versions
r816_i5() {
  [ "$(sed -n 's/^ *key: \(ghc-.*-slim\)/\1/p' "$1"/*.yml | sort -u)" = "$R816_KEY" ] || { echo "a workflow reads another key of the slim GHC" >&2; return 1; }
  for r816_file in ci.yml wasm-tests.yml debug-rts-nightly.yml parser-fmt-proofs.yml; do
    grep -qF "key: $R816_KEY" "$1/$r816_file" || { echo "$r816_file does not read the slim GHC" >&2; return 1; }
    for r816_v in GHC_VERSION CABAL_VERSION; do
      r816_want=$(sed -n "s/^  $r816_v: //p" "$1/ci.yml")
      [ -n "$r816_want" ] && [ "$(sed -n "s/^ *$r816_v: //p" "$1/$r816_file")" = "$r816_want" ] || { echo "$r816_v of $r816_file is not that of ci.yml" >&2; return 1; }
    done
  done
}
run r816_i5 "$WORKFLOWS"
expect "root ADR 0816 I5: the workflows read the GHC that ci.yml saves" 0

# r816_store DIRECTORY: every cache of the cabal store has a path that is the
# same string in the workflows that save and restore it: actions/cache hashes
# the path as it is written, so ~/.cabal/store would never hit what
# haskell-actions/setup names /home/runner/.cabal/store. CABAL_DIR is given in
# a step before
r816_store() {
  : >"$R816/stores"
  for r816_file in "$1"/*.yml; do
    awk '
      function flush() {
        if (store) {
          if (path != "${{ env.CABAL_DIR }}/store" && path != "${{ steps.setup.outputs.cabal-store }}") bad = "the path of the cabal store is " path
          else if (path ~ /CABAL_DIR/ && !given) bad = "CABAL_DIR is not given before the cabal store"
          else { print FILENAME ": " path; bad = "" }
          if (bad != "") { sub(/.*\//, "", FILENAME); print FILENAME ": " bad >"/dev/stderr"; code = 1 }
        }
        store = 0; path = ""
      }
      /^  [a-z][a-z0-9-]*:$/ { flush(); given = 0 }
      /^      - / { flush() }
      /^ *#/ { next }
      /run: echo "CABAL_DIR=[$]HOME\/\.cabal" >> "[$]GITHUB_ENV"/ { given = 1 }
      /^          path: / { path = $0; sub(/^ *path: /, "", path) }
      /^          key: cabal-store-/ { store = 1 }
      END { flush(); exit code }' "$r816_file" >>"$R816/stores" || return 1
  done
  [ -s "$R816/stores" ] || { echo "no workflow caches the cabal store" >&2; return 1; }
}
run r816_store "$WORKFLOWS"
expect "root ADR 0816: the caches of the cabal store have the same path" 0

# r816_broken FILE SED: a copy of the workflows with FILE changed by SED
r816_broken() {
  rm -rf "$R816/wf"
  mkdir "$R816/wf"
  cp "$WORKFLOWS"/*.yml "$R816/wf/"
  sed "$2" "$WORKFLOWS/$1" >"$R816/wf/$1"
  ! cmp -s "$WORKFLOWS/$1" "$R816/wf/$1" || echo "the workflow is not changed" >"$R816/wf/$1"
}
r816_broken ci.yml "/^        if: $R816_MISS\$/d"
run r816_i1 "$R816/wf" ci.yml cache-dist
if [ "$CODE" = 1 ] && grep -qx 'ci.yml: cache-dist: haskell-actions/setup runs when GHC is cached' "$WORK/err"; then ok; else ng "root ADR 0816 I1: setup without its if: is found"; fi
r816_broken wasm-tests.yml '/key: ghc-/s/-slim.*/-slim/'
run r816_i5 "$R816/wf"
if [ "$CODE" = 1 ] && grep -qx 'a workflow reads another key of the slim GHC' "$WORK/err"; then ok; else ng "root ADR 0816 I5: the old key in wasm-tests.yml is found"; fi
r816_broken parser-fmt-proofs.yml 's/^  CABAL_VERSION: .*/  CABAL_VERSION: "3.18.1.0"/'
run r816_i5 "$R816/wf"
if [ "$CODE" = 1 ] && grep -qx 'CABAL_VERSION of parser-fmt-proofs.yml is not that of ci.yml' "$WORK/err"; then ok; else ng "root ADR 0816 I5: another CABAL_VERSION in parser-fmt-proofs.yml is found"; fi
r816_broken enum.yml '/steps\.setup\.outputs\.cabal-store/s|path: .*|path: ~/.cabal/store|'
run r816_store "$R816/wf"
if [ "$CODE" = 1 ] && grep -qx 'enum.yml: the path of the cabal store is ~/.cabal/store' "$WORK/err"; then ok; else ng "root ADR 0816: another path of the cabal store is found"; fi
r816_broken wasm-tests.yml '/run: echo "CABAL_DIR=/s/CABAL_DIR/OTHER_DIR/'
run r816_store "$R816/wf"
if [ "$CODE" = 1 ] && grep -qx 'wasm-tests.yml: CABAL_DIR is not given before the cabal store' "$WORK/err"; then ok; else ng "root ADR 0816: a cabal store before CABAL_DIR is found"; fi
# the grammar model restores no cache, so ghc has no output and setup runs
r816_job "$WORKFLOWS" parser-fmt-proofs.yml prove
if [ "$(r816_if '- id: ghc')" = "matrix.model == 'tables/Table' || matrix.model == 'eval/Eval'" ] &&
  [ "$(r816_if 'uses: haskell-actions/setup@')" = "matrix.model != 'arguments/Arguments' && $R816_MISS" ]; then ok; else
  ng "root ADR 0816 I2: parser-fmt-proofs.yml: the grammar model runs haskell-actions/setup"
fi
: >"$WORK/out"; : >"$WORK/err"

# ---------------------------------------------------------------- root ADR 0817
# scripts-macos is skipped on a pull request that changes no script, no
# workflow and no tool.

# script_tests NAME EXPECTED PATH...: the paths, NUL-delimited, are the input
script_tests() {
  name=$1 expected=$2
  shift 2
  : >"$WORK/in"
  for p in "$@"; do printf '%s\0' "$p" >>"$WORK/in"; done
  run bash "$HERE/needs-script-tests.sh" --null
  expect "root ADR 0817 $name" 0 "$expected"
}
script_tests "I1: a module alone" false modules/golem-font/src/Golem/Font.hs
script_tests "I1: a module and a script" true modules/golem-font/src/Golem/Font.hs scripts/ci/test.sh
script_tests "I1: a script and then a module" true scripts/ci/test.sh modules/golem-font/src/Golem/Font.hs
script_tests "I1: a workflow" true .github/workflows/ci.yml
script_tests "I1: a tool" true tools/textlint/package.json
script_tests "I1: mise.toml" true mise.toml
script_tests "I1: a path with a newline in scripts/" true "$(printf 'scripts/a\nb.sh')"
script_tests "I1: a directory that starts with scripts" false scripts-old/a.sh
script_tests "I1: scripts/ and mise.toml under another directory" false samples/scripts/a.sh samples/mise.toml
script_tests "I2: the empty input" true
printf 'modules/a.hs\0modules/b' >"$WORK/in"
run bash "$HERE/needs-script-tests.sh" --null
expect "root ADR 0817 I2: an input that ends in a path" 0 true
: >"$WORK/in"
run bash "$HERE/needs-script-tests.sh"
expect "root ADR 0817: without --null" 2

# the step of ci.yml, on commits; the base has the classifiers, but in
# no-classifier
r817_repo() (
  set -e
  git_repo "$WORK/r817"
  cd "$WORK/r817"
  mkdir -p scripts/ci modules
  cp "$HERE/changed-paths.sh" "$HERE/needs-build.sh" scripts/ci/
  printf 'a\n' >scripts/a.sh
  printf 'a\n' >modules/a.hs
  git add . && git commit -qm no-classifier
  git tag no-classifier
  git checkout -qb early
  printf 'b\n' >modules/a.hs
  git commit -qam early-module
  git tag early-module
  git checkout -q main
  cp "$HERE/needs-script-tests.sh" scripts/ci/
  git add . && git commit -qm base
  git tag base
  git checkout -qb module
  printf 'b\n' >modules/a.hs
  git commit -qam module
  git tag module
  git checkout -q main
  git checkout -qb moved
  git mv scripts/a.sh modules/a.sh && git commit -qm moved
  git tag moved
  git checkout -q main
  git checkout -qb classifier
  printf 'printf "false\\n"\n' >scripts/ci/needs-script-tests.sh
  git commit -qam classifier
  git tag classifier
  git checkout -q main
  git checkout -qb document
  printf 'a\n' >README.md
  git add . && git commit -qm document
  git tag document
)
fixture "root ADR 0817 classification repository" r817_repo
# r817_step EVENT BASE HEAD: the outputs that the step writes
r817_step() { CLASSIFY_REPO=$WORK/r817 CLASSIFY_OUTPUT=scripts classify_step "$@"; }
r817_build_step() { CLASSIFY_REPO=$WORK/r817 CLASSIFY_OUTPUT=build classify_step "$@"; }
: >"$WORK/in"
run r817_step pull_request base module
expect "root ADR 0817 I1: a pull request that changes modules/ alone" 0 'scripts=false'
run r817_step pull_request base moved
expect "root ADR 0817 I1: a script moved to modules/" 0 'scripts=true'
run r817_step pull_request base classifier
expect "root ADR 0817 I1, I3: a pull request that makes the classifier write false alone" 0 'scripts=true'
run r817_step pull_request base document
expect "root ADR 0817 I1: a document alone" 0 'scripts=false'
run r817_step push base module
expect "root ADR 0817 I2: a push to main that changes modules/ alone" 0 'scripts=true'
run r817_step push base module refs/heads/topic
expect "root ADR 0817 I2: a push to another branch" 0 'scripts=true'
run r817_step workflow_dispatch base module
expect "root ADR 0817 I2: another event" 0 'scripts=true'
run r817_step pull_request no-classifier early-module
expect "root ADR 0817 I2: a base without needs-script-tests.sh" 0 'scripts=true'
run r817_build_step pull_request no-classifier early-module
expect "root ADR 0817 I2: a base without needs-script-tests.sh still decides the build" 0 'build=true'
run r817_step pull_request 1111111111111111111111111111111111111111 module
expect "root ADR 0817 I2: a base that does not exist" 0 'scripts=true'
if job_of "$CI_YML" changes | grep -qxF '      scripts: ${{ steps.decide.outputs.scripts }}'; then ok; else ng "root ADR 0817 I2: changes has the output scripts"; fi

# r817_gate SCRIPTS RESULT [CHANGES [BUILD]]: the needs context of a change
# that builds, with the output scripts and the result of scripts-macos
r817_gate() {
  gate --names | jq -Rn --arg scripts "$1" --arg result "$2" --arg changes "${3-success}" --arg build "${4-true}" '
    [inputs | {key: ., value: {result: "success", outputs: {}}}] | from_entries
    | .changes = {result: $changes, outputs: {build: $build, scripts: $scripts}}
    | .["scripts-macos"].result = $result' >"$WORK/r817-needs"
  cp "$WORK/r817-needs" "$WORK/in"
  run gate
}
r817_gate false skipped
expect "root ADR 0817 I4: scripts-macos may be skipped when scripts is false" 0
for r817_scripts in true "" False; do
  r817_gate "$r817_scripts" skipped
  if [ "$CODE" = 1 ] && [ "$(cat "$WORK/err")" = 'gate: scripts-macos: skipped' ]; then ok; else ng "root ADR 0817 I4: scripts-macos may not be skipped when scripts is '$r817_scripts'"; fi
done
for r817_result in failure cancelled; do
  r817_gate false "$r817_result"
  if [ "$CODE" = 1 ] && [ "$(cat "$WORK/err")" = "gate: scripts-macos: $r817_result" ]; then ok; else ng "root ADR 0817 I4: scripts-macos that is $r817_result fails"; fi
done
r817_gate false skipped failure
if [ "$CODE" = 1 ] && grep -qx 'gate: scripts-macos: skipped' "$WORK/err"; then ok; else ng "root ADR 0817 I4: scripts-macos may not be skipped when changes failed"; fi
r817_gate true skipped success false
expect "root ADR 0817 I4: scripts-macos may be skipped on a docs-only change" 0
r817_gate false success
jq '.build.result = "skipped"' "$WORK/r817-needs" >"$WORK/in"
run gate
if [ "$CODE" = 1 ] && [ "$(cat "$WORK/err")" = 'gate: build: skipped' ]; then ok; else ng "root ADR 0817 I4: no other job may be skipped when scripts is false"; fi
: >"$WORK/in"; : >"$WORK/out"; : >"$WORK/err"

printf '%s tests, %s failures, %s skipped\n' "$COUNT" "$FAILURES" "$SKIPPED"
[ "$FAILURES" -eq 0 ]
