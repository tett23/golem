# Contributing to Golem

[日本語](./CONTRIBUTING.md)

The Japanese version of this document is canonical.
This English version is a translation; where the two differ, the Japanese version prevails.

Every change to Golem starts with an ADR (Architecture Decision Record).
Contributors are expected to keep this order: decide the specification, write the tests, see them fail, then implement.
This document describes that order and the conventions of the repository.

## Development environment

The build and test instructions are in the Development section of [README.md](./README.md).
After cloning, enable the Git hooks first.

```bash
git config core.hooksPath .githooks
```

The hook calls [adr-guard](https://github.com/tett23/adr-guard) v0.14.0 or later, so install it beforehand (`cargo install --git https://github.com/tett23/adr-guard --tag v0.14.0`).
This setting is not stored in the repository, so run it in every clone.
`.githooks/pre-push` stops the push of a branch that changes the specification without updating the manual (see Documentation).
It also stops a push when the wasmtime that the build links is not the version pinned by `scripts/fetch-wasmtime.sh` ([docs/adr/0418](./docs/adr/0418-stop-a-push-when-the-local-wasmtime-is-not-the-pinned-one.md)).
So fetch wasmtime with `scripts/fetch-wasmtime.sh` before you push.
The section "Git フックの有効化" of README describes the check.

## How a change proceeds

1. Write an ADR and get it reviewed.
2. Write the tests listed in the ADR's test design and confirm that they fail.
3. Implement until the tests pass.
4. Update the specification. Update the README too when the installation, the first steps, or the development procedures change.
5. Push a branch and open a pull request.
6. Once CI passes, merge it into `main` with no-ff.

Fixing typos, or documentation that does not affect the specification, needs no ADR.
Changes to the two manuals and to [docs/manual-policy.md](./docs/manual-policy.md) are decided in pull requests and need no ADR unless the maintainer asks for one.
When in doubt, write an ADR.

## ADRs

### Location and naming

ADRs that belong to one module go in `docs/<module>/adr/`.
ADRs that span modules go in `docs/adr/`.

File names start with a four-digit sequence number, as in `0001-feature-details.md`.
After the number comes a kebab-case name that says what the ADR is about.

### Structure

Write ADRs in the following form.
If the ADR changes a data structure or an algorithm, add a section for it.
Add other sections for anything from the discussion worth keeping.
ADRs are written in Japanese.

```markdown
# ADR 0001: タイトル

Status: proposed

## 文脈

## 実装すること

## 実装しないこと

## テスト設計

## トレードオフ
```

Write the status line as `Status: <token>` ([docs/adr/0387](./docs/adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md)).
The token is one of the following.

- `proposed`: proposed. Commit a new ADR with this token first.
- `accepted-pending`: accepted, not implemented yet. Change it to `accepted` when the implementation is done.
- `accepted`: accepted and implemented.
- `rejected`: rejected.
- `discarded`: abandoned.
- `deprecated`: once accepted, no longer in effect.
- `superseded [<JSON array of changes>]`: a later ADR changed part or all of it. Use `superseded-pending [<JSON array of changes>]` for an ADR changed while its implementation is pending.

A change is a JSON object with the name of the changed part (`part`) and the array of the paths, from the repository root, of the ADRs that changed it (`by`).
Set `part` to `null` when the change is not limited to a part.
A change may add `kind` (`replace`, `supplement` or `note`) and `note`; `kind` defaults to `replace`.
For example, write `Status: superseded [{"part":"CI の action の版","by":["docs/adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md"]}]`.
`adr-guard unimplemented` lists the ADRs with `accepted-pending` and `superseded-pending`, and `adr-guard trace <path>` shows the chain of changes.
Older ADRs used lines such as `ステータス: 採択` (the legacy form); [docs/adr/0387](./docs/adr/0387-update-adr-guard-to-v0.13.1-and-migrate-status-lines.md) migrated all of them to the canonical form.
Do not write new lines in the legacy form.

### ADRs are immutable

Once committed, an ADR cannot be changed except for its status line.
`.githooks/pre-commit` and the `adr` job in CI reject edits, deletions, and renames.
Changes to the status line (`--allow-status`) and changes that only add, remove, or retarget links (`--allow-links`) are allowed ([docs/adr/0010](./docs/adr/0010-update-adr-guard-to-v0.5.0.md), [docs/adr/0032](./docs/adr/0032-update-adr-guard-to-v0.8.2.md)); changes to link text are not.
Every ADR must have exactly one status line starting with `Status:`; the hook and the `adr` job in CI reject ADRs with none or more than one, and `adr-guard check-status` lists them ([docs/adr/0011](./docs/adr/0011-update-adr-guard-to-v0.8.0.md)).
Lines in code blocks count too, so do not start a line of an ADR body with `Status:`.
The hook and the `adr` job in CI also check status transitions, and reject a transition that is not allowed (a new ADR committed with a token other than `proposed`, for example) even with `--allow-status`.
ADR references in documents must link to the ADR file; the `adr` job in CI rejects unlinked ones, and `adr-guard links --fix` fixes them.
Refer to a module ADR with the module name right before it, as in `golem-driver ADR 0015`, and put the module name inside the link text (`[golem-driver ADR 0015](...)`); the same goes for a directory qualifier such as `docs/adr ADR 0003`.
The `adr` job in CI also rejects a qualifier outside the link, a link that points to an ADR other than the qualified one, and a qualified reference whose target does not exist.
Link an ADR of another repository with an absolute link that includes the whole reference, as in `[peg-hs ADR 0039](https://github.com/...)`.
Two ADRs in the same directory must not share a number; the `adr` job in CI rejects duplicates, `adr-guard check-numbers` lists them, and `adr-guard renumber` fixes them ([docs/adr/0194](./docs/adr/0194-update-adr-guard-to-v0.10.0.md)). The renumbering commit needs `--allow-renumber` on the hook and the action, added temporarily.

To change the specification, do not rewrite the old ADR; write a new one with the next number.
To abandon an ADR, set its status to `discarded` and record the reason in [docs/specifications.md](./docs/specifications.md).

Do not commit an ADR until it has been reviewed.
A proposal can only be revised until it is committed.

### Command signatures

An ADR that adds a built-in command or changes the arguments of one writes the signature of the command in its 「実装すること」 section and shows that the signature meets points 1 to 5 of 「コマンドのシグネチャの固定」 in the 「設計原則」 section of [docs/specifications.md](./docs/specifications.md) ([docs/adr/0508](./docs/adr/0508-fixed-command-signatures.md)).
The signature gives the role of each positional argument, keyword argument and prose slot, and the default value used when one is omitted.
Nothing checks the principle automatically, so the review of the ADR checks it.

### Alloy models of the rules

An ADR that adds or changes rules covered by an Alloy model (`docs/<module>/models/`) fixes the model, runs it again, and writes the incompatible pairs of rules and their smallest examples in the README of the model and in the test design of the ADR.
When it changes whether a command of the model has a solution, it also fixes `expected.txt` or `nightly.txt` in the same directory (the one with the command).
A new command goes in `expected.txt` if it fits the 30 minutes of `models.yml` on the runner, and in `nightly.txt` if it does not.
Every command is in exactly one of the two lists (`scripts/ci/test.sh` checks it).
The only model now is that of pagination (`docs/golem-layout/models/pagination.als`, with its results in `docs/golem-layout/models/README.md`).
Where there is no model, only an ADR whose rule overlaps at the edges with three or more other rules writes a new model ([docs/adr/0204](./docs/adr/0204-pagination-invariants-by-exhaustive-small-inputs.md), 5 of [docs/adr/0208](./docs/adr/0208-widen-lightweight-formal-methods.md)).
`.github/workflows/models.yml` runs the commands of the models with `scripts/models/check.sh` and compares whether each has a solution with `expected.txt` ([docs/adr/0235](./docs/adr/0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)).
`.github/workflows/models-nightly.yml` runs the commands of `nightly.txt` every night ([docs/adr/0242](./docs/adr/0242-run-the-heavy-commands-of-the-alloy-models-every-night.md)).
A change of a model that changes a result shows the night after the merge, so run the model locally before rewriting the lists.

## Tests and implementation

Write the tests from the ADR's test design first, confirm that they fail, and then implement.
For changes that cannot be tested automatically, such as configuration values, the test design says how to check them, and they are checked by running them after implementation.
A check that the test design of an accepted ADR states as a time, such as "within 10 seconds" or "within 5 seconds", is read as meant to detect a computation that does not stop: give the test a time-out of 30 seconds, and assert that the limit refused the input ([docs/adr/0073](./docs/adr/0073-time-bounds-in-tests.md)).
This is the rule for the tests outside golem-pdf, golem-svg and golem-driver.
The tests of golem-pdf and golem-svg bound their time with `withinTimeLimits hangLimits` of `Golem.TestSupport.TimeLimit` in `modules/golem-test-support`, which stops them at 60 seconds of CPU time of the process or 300 seconds of real time.
A test with a time bound takes at most 10 seconds of CPU time when run alone ([docs/adr/0091](./docs/adr/0091-cpu-time-limits-in-pdf-and-svg-tests.md)).
The tests of the four `-threaded` suites of golem-driver that hold the tests that do not change the state of the process (golem-driver-pdf-test, golem-driver-page-test, golem-driver-output-test and golem-driver-cli-test) bound their time with `hangTimeout` of `modules/golem-driver/test/Support.hs` (300 seconds of real time), and do not write the value themselves.
The tests run at the same time on the threaded RTS, so they are not measured by CPU time ([docs/adr/0237](./docs/adr/0237-raise-the-hang-time-outs-of-golem-driver-test-to-300-seconds.md)).
If a module other than `Support.hs` has `mkTimeout`, `scripts/ci/test.sh` fails.

Write a test that uses an external tool (such as `cddl`, `qpdf` or `openssl`) with `needsTool` or `optionalTool` of `Golem.TestSupport.ExternalTool` in `modules/golem-test-support` ([docs/adr/0028](./docs/adr/0028-shared-test-support-package.md)).
The tests of golem-driver also use `pdftoppm` and `pdfinfo` of Poppler, so install `poppler-utils` on your machine too ([docs/adr/0232](./docs/adr/0232-check-inks-fonts-figures-links-and-epubs-structurally-in-ci.md)).
Where the tool is missing, the test is reported as `SKIP`, and with `GOLEM_REQUIRE_EXTERNAL_TOOLS=1` it fails.
Only test suites may depend on golem-test-support; if a library or an executable does, `scripts/ci/test-only-deps.sh` in the `build` job of CI fails.
Any test suite may add golem-test-support to its build-depends without an ADR ([docs/adr/0086](./docs/adr/0086-any-test-suite-may-depend-on-test-support.md)).
A helper that the tests of two or more packages use goes into golem-test-support instead of being copied.
A helper that only one test suite uses stays in the tests of that package, not in golem-test-support.
golem-test-support must not depend on a package of Golem; if it does, the same `scripts/ci/test-only-deps.sh` fails ([docs/adr/0087](./docs/adr/0087-test-support-dependencies-and-shared-fixtures.md)).
A test suite may depend only on these golem-\* packages: its own package, the packages that the library of its package (its executables when it has none) depends on directly or indirectly, golem-test-support, and golem-doc-gen.
A test that checks a function of another package goes into the tests of the package that has the function.
If a test suite alone depends on another golem-\* package, the same `scripts/ci/test-only-deps.sh` fails ([root ADR 0494](./docs/adr/0494-no-golem-dependency-only-in-tests.md)).
golem-length, however, is a utility package: any library, executable or test suite may depend on it directly without an ADR.
The library of a utility package depends on no other golem-\* package; if it does, the same `scripts/ci/test-only-deps.sh` fails.
Adding a utility package takes a new ADR ([root ADR 0505](./docs/adr/0505-treat-golem-length-as-a-utility-package.md)).

The tests of the `.emet` files of `extensions/`, `manual/functions/`, `samples/` and `examples/driver/` are under `scripts/emet/tests/`, in the same layout as the files they test.
`sh scripts/emet/run.sh` runs them with `emet test` of the pinned version of the `emet` command.
The first run takes time, as it builds the command.
To run them with another `emet`, give the command in the environment variable `EMET`.
To run a part of them, give a file or a directory of tests in the environment variable `TESTS`.

The sources of libraries and executables (`src` and the like) hold no code outside the product's path ([root ADR 0495](./docs/adr/0495-no-src-code-only-for-tests.md)).
Code outside the product's path is a switch for the tests (an argument, a flag or an environment variable), an injection of errors, an entry point for the tests, another implementation for the tests, or a tool of the tests.
The sources also hold no module that gathers names for the tests (such as `Internal`).
A function that the product's path uses may be exported from the module that defines it and called directly by the tests.
A test that checks that a check of the product works gives broken input to the function of the product that does the check, instead of injecting an error into the product.
golem-test-support and golem-doc-gen are packages that only the tests use, so this rule does not cover them.
`scripts/ci/test-only-code.sh` lists the public names that the product uses nowhere and the modules named `Internal`.
The only module named `Internal` left is `Golem.TestSupport.ExternalTool.Internal` of golem-test-support, which neither the rule nor the check covers ([docs/adr/0092](./docs/adr/0092-remove-tools-required-exports.md)).

However, when an accepted ADR decides to make public a name or a set of functions that includes it, the name may stay even when the product uses it nowhere ([root ADR 0502](./docs/adr/0502-allow-the-public-names-that-adrs-decide.md)).
In this rule, an accepted ADR is an ADR whose status is `accepted` or `accepted-pending`, or a `superseded [...]` or `superseded-pending [...]` ADR whose section that makes the name public has no change of kind `replace` (see the ADRs section for the status line).

These exceptions are written in the list `scripts/ci/test-only-code-allow.tsv`.
Write each exception on its own line of the list, with the columns separated by tabs.
The three columns are the path of the file from the root of the repository, the name, and the paths of the ADRs that decide it (separated by `,` when there are two or more).
Empty lines and lines that begin with `#` are skipped.
`scripts/ci/test-only-code.sh` takes the listed pairs out of its report.
When a row does not have three columns, when one of its ADR files does not exist, or when the check does not report its pair (the name is used, or the file or the name is gone), the check writes the row to stderr and fails.
This keeps stale rows out of the list.

Do not write golden files by hand; write them with `--accept` (see the Development section of [README.md](./README.md)).
Read the diff of the written files and confirm that the output is the intended one before committing.
CI runs the tests with `TASTY_NO_CREATE=true`, so a deleted or misnamed golden file fails.
When you change the look of the PDF on purpose, rewrite the references of the visual regression test (`scripts/visual/pages/`) with `scripts/visual/run.sh --accept` and put them in the same pull request ([docs/adr/0094](./docs/adr/0094-visual-regression-page-hashes-at-72-dpi.md)).
The diff of the references records which pages changed.

The rules of page breaking are checked as invariants on every small input ([docs/adr/0204](./docs/adr/0204-pagination-invariants-by-exhaustive-small-inputs.md)).
When the "every input" test of golem-layout fails, the pull request that fixes it turns the smallest input shown into an example of `modules/golem-layout/test/PaginateSpec.hs`:

1. Paste the `testCase` shown after "As a case of PaginateSpec:" into the `testGroup` of that rule in `PaginateSpec.hs`. It holds the expression that lays the input out (`paginateWithin` and the elements given to `enumFlows`) and what each column holds now.
2. Add `import PaginateEnum (Element (..), enumFlows)` to `PaginateSpec.hs`.
3. Rewrite the expected output to the placement the broken invariant (`I1` to `I8` in the message) asks for. Keeping the output as it is would pin the bug.

A breach not fixed at once gets no example: add an item to "既知の不具合" (known bugs) of the specification and to docs/roadmap.md, and add the shape of its inputs and the number of inputs it excuses to `knownBugs` in `PaginateInvariantsSpec.hs`.

The rules of line breaking are checked as invariants on every small input too ([docs/adr/0209](./docs/adr/0209-line-breaking-invariants-by-exhaustive-small-inputs.md)).
When "every input" of "line breaking invariants on every small input" fails, paste the `testCase` shown after "As a case of LineBreakingSpec:" into `modules/golem-layout/test/LineBreakingSpec.hs` or `InseparableSpec.hs`.
It holds the expression that breaks the input (an `Input` of `LineBreakEnum`, with `breakInput`) and the characters of each line now.
Add `import LineBreakEnum` there and rewrite the expected lines to the breaks the broken invariant (`L1` to `L13` in the message) asks for.
A breach not fixed at once goes, as for page breaking, to `lineBugs` in `LineBreakInvariantsSpec.hs` with the shape of its inputs and the number of inputs it excuses.
Pin the number the test prints.
Remove the item from `knownBugs` when the ADR that fixes it is in.

The nightly `enum.yml` also draws inputs from the tier one past the depth checked in full ([docs/adr/0208](./docs/adr/0208-widen-lightweight-formal-methods.md)).
A breach found in an input drawn is not the smallest, so the test takes elements out one at a time as long as the breach stays, and shows what is left in the same form.
Turn that input into an example by the same steps.
It is only locally the smallest: raise the depth checked in full, and if a smaller input breaks the invariant, use that one.

Locally, each area's enumeration test takes its depth and its number of inputs drawn from its own environment variables.

| Area | Test | Depth | Inputs drawn |
|---|---|---|---|
| Page breaking | `cabal test golem-layout-test --test-option=-p --test-option='/pagination invariants/&&/every input/&&!/keep options/'` | `GOLEM_ENUM_DEPTH` (3 on pull requests, 5 nightly) | `GOLEM_ENUM_PAGINATION_SAMPLES` (0 on pull requests, 5,000,000 nightly) |
| Keep options of paragraphs | `cabal test golem-layout-test --test-option=-p --test-option='/pagination invariants/&&/keep options/&&/every input/'` | `GOLEM_ENUM_KEEP_DEPTH` (3 on pull requests, 4 nightly) | `GOLEM_ENUM_KEEP_SAMPLES` (0 on pull requests, 5,000,000 nightly) |
| Line breaking | `cabal test golem-layout-test --test-option=-p --test-option='/line breaking invariants on/'` | `GOLEM_ENUM_LINES_DEPTH` (2 on pull requests, 3 nightly; lines of up to 4 em up to 2, of up to 5 em from 3) | `GOLEM_ENUM_LINES_SAMPLES` (0 on pull requests, 5,000,000 nightly) |

For example, raise the number of elements checked, as in `GOLEM_ENUM_DEPTH=5 GOLEM_ENUM_PAGINATION_SAMPLES=100000 cabal test golem-layout-test --test-option=-p --test-option='/pagination invariants/&&/every input/&&!/keep options/'`.
The tests of golem-layout are built with `-threaded` and share the inputs among the processors.

Golem always produces the same bytes from the same input.
Changes that affect output are checked by the `determinism` job in CI, which compares x86-64 and aarch64.
Keep anything that depends on the environment out of the output: time, random numbers, hash-table iteration order, locale.

Write the scripts under `scripts/` in POSIX `sh`, and make them run with the BSD `awk`, `sed`, `find` and `grep` of macOS too.
Avoid forms that GNU and BSD write differently, such as the argument of `sed -i`.
The `scripts-macos` job of CI runs the seven tests under `scripts/` on macOS with only the tools of the system on `PATH` ([docs/adr/0079](./docs/adr/0079-shell-tests-on-macos.md)).
A pull request that changes nothing in `scripts/`, `.github/`, `tools/` or `mise.toml` skips `scripts-macos`, which then runs on the push to `main` ([root ADR 0817](./docs/adr/0817-run-the-macos-script-tests-only-for-script-changes.md)).

If something has no license problem and is easy to reimplement, reimplement it instead of adding a dependency.
In that case, write thorough tests, using the original project's tests as a reference.
If only a few features are needed, implementing only those is fine.

Raising the version of any pinned native library listed in [README.md](./README.md) (sofel, wasmtime, zlib, hyph-utf8) requires an ADR.
When raising the version of wasmtime, regenerate `licenses/wasmtime-v<version>/` (the license documents of the Rust crates and others in `libwasmtime.a`) with `scripts/wasmtime-licenses.sh` and commit the output ([docs/adr/0007](./docs/adr/0007-third-party-licenses.md)).
A pull request that changes `scripts/fetch-wasmtime.sh` runs `sh scripts/wasmtime-advisories.sh` locally and pastes its output and exit code into the description, to show that the new version is in the range of no known advisory ([docs/adr/0157](./docs/adr/0157-check-wasmtime-pin-against-advisories.md)).
The script connects to the network and needs `cargo` and `rustup`.
It does not fill in the component column of `c-objects.tsv`; fill it in by hand.
When raising the version of shem, the rasterizer of the visual regression test, change the version and the SHA-256 of the three archives in `scripts/visual/fetch-shem.sh`.
Compute each SHA-256 from the downloaded archive yourself, and check that it matches the `SHA256SUMS` of the release of shem before writing it.
A new minor version may change pixels: regenerate the references of the visual regression test in the same pull request, and quote the "Changed" section of the release notes of shem in its description.
A new patch version leaves the references that change with the pixels of shem as they are ([docs/adr/0093](./docs/adr/0093-fetch-shem-pinned-by-version-and-sha256.md)).
A change where the old or the new version has a pre-release identifier (such as `-rc3`) is handled as a new minor version, and may regenerate the references ([docs/adr/0100](./docs/adr/0100-raise-shem-to-v0-1-0-rc3-and-pre-release-bumps.md)).
In exchange, render the PDFs of the pull request with both the old and the new version, and list in its description, per input, the pages whose SHA-256 differ (or write "none").
Fetch the old shem with the `fetch-shem.sh` of the commit before the change, and give its path in `SHEM`.
If some pages differ, quote the "Changed" section of the release notes of shem, and accept the references only after looking at the images of those pages before and after (the `visual-diff` artifact).
The references of pages that change because the change of version changed an input of Golem (such as the text of the developer manual that names the pinned version) may be updated whatever the kind of the change, but only for pages that the old and the new version render to the same SHA-256.
A change that makes the PDF writer of Golem write a new operator or resource goes in only after shem is fixed and released and the pinned version is raised, because shem fails on a PDF it cannot read without writing any image.
When changing dependency versions pinned in `cabal.project.freeze`, explain why in the pull request.
The version of Claude Code, which writes the release notes, is pinned to an exact value at `"npm:@anthropic-ai/claude-code"` in `mise.toml` ([docs/adr/0044](./docs/adr/0044-release-workflow-hardening.md)).
To raise it, open a pull request that changes `mise.toml`, and check that `claude --help` of the new version still has `--tools` and `--strict-mcp-config` (`scripts/release/test.sh` checks this when that version of `claude` is installed; the `release-scripts` job of CI installs that version with mise and always checks it, [docs/adr/0058](./docs/adr/0058-run-skipped-checks-in-ci.md)).
The version of mise, which installs Claude Code, and the SHA-256 of its Linux x86-64 binary are pinned to the same values at `MISE_VERSION` and `MISE_SHA256` in `.github/workflows/ci.yml` and `.github/workflows/release.yml` ([docs/adr/0085](./docs/adr/0085-pin-mise-version-in-workflows.md)).
To raise it, open a pull request that changes both files, and write in it how you computed the SHA-256.
Compute the SHA-256 as follows.
From the GitHub release of jdx/mise, fetch `mise-v<version>-linux-x64.tar.zst`, `SHASUMS256.txt` and `SHASUMS256.txt.minisig`.
Verify the signature of `SHASUMS256.txt` with the minisign public key of mise, and verify the archive against it.
Compute the SHA-256 of the extracted `mise/bin/mise`, and check that it equals the value of `mise-v<version>-linux-x64` of the same version in `SHASUMS256.txt`.
When `release-scripts` passes in CI, the action has checked the binary against the new SHA-256.
To link from the release notes to a sibling repository, open a pull request that adds the line `https://github.com/tett23/<repository>/` to `scripts/release/allowed-links.txt`.
When raising ghcup, change the ghcup version, the commit of the bootstrap script and its SHA-256 in `scripts/release/build-linux.sh` together.

## Formatting and linting

Format Haskell code with fourmolu 0.21.0.0 and resolve every hlint 3.10 hint.
The `format` job in CI checks both.
The generated parser (`modules/golem-parser/src/Golem/Parser/Generated.hs`) and the grammar without its labels (`modules/golem-parser/test/StrippedGrammar.hs`) are excluded.
So are the three modules of golem-driver and golem-evaluate that `scripts/gen-embedded.sh` generates (`modules/golem-evaluate/src/Golem/Evaluate/Version/Embedded.hs`, `modules/golem-driver/src-plugins/Golem/Driver/New/Embedded.hs` and `modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs`).
The modules of the hyphenation patterns of golem-layout, which the same script generates (`modules/golem-layout/src/Golem/Layout/Hyphenation/<Language>/Embedded.hs`), are excluded too.

After changing the grammar (`modules/golem-parser/grammar/Golem.hpeg`), regenerate the parser with `scripts/gen-parser.sh` and commit the generated files.
The script also generates the grammar without its labels; the golem-parser tests check that both grammars accept the same inputs.
When adding a label to the grammar, make sure that removing it does not change the accepted language, and declare it with `%safe` and a comment giving the reason.
`scripts/gen-parser.sh` treats peg-hs warnings as errors, so a label without `%safe` makes the generation fail ([golem-parser ADR 0007](./docs/golem-parser/adr/0007-grammar-label-safety.md)).

## Documentation

When an ADR changes the specification, update [docs/specifications.md](./docs/specifications.md) in the same pull request.
[README.md](./README.md) does not contain what the specification covers (the behavior of commands, options, markup, settings, diagnostics, and outputs) ([docs/adr/0704](./docs/adr/0704-keep-the-specification-out-of-the-readme.md)).
The README holds only the overview and pointers to the documents, the installation, the first steps, and the development procedures, and it points to the specification for behavior.
Update the README in the same pull request when any of these change.
The specification and the README must always be up to date on `main`.
Implementation details of a module go in `docs/<module>/specifications.md`.
Which version handles what, items not implemented yet, items awaiting a check by hand, open questions, and matters not taken up go in [docs/roadmap.md](./docs/roadmap.md), not in the specification.
When an item is implemented, remove it from roadmap.md and describe the behavior in the specification.

References to ADRs from the specification must link to the ADR file.
When introducing a new term, add it to [docs/glossary.md](./docs/glossary.md).

When you change a document of [docs/diagnostics/](./docs/diagnostics/diagnostics.md), run `sh scripts/gen-embedded.sh` in the same change and commit the regenerated `modules/golem-evaluate/src/Golem/Evaluate/Explain/Embedded.hs`.
golem-driver embeds the document through this generated module ([docs/adr/0203](./docs/adr/0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)).
If you forget to regenerate it, the tests of golem-driver and the `build` job of CI fail.

When you change the hyphenation patterns (`.pat.txt` and `.hyp.txt` in `modules/golem-layout/data/hyphenation/`), also run `sh scripts/gen-embedded.sh` in the same change and commit the regenerated `modules/golem-layout/src/Golem/Layout/Hyphenation/<Language>/Embedded.hs` ([root ADR 0779](./docs/adr/0779-embed-hyphenation-patterns-without-template-haskell.md)).
If you forget, the tests of golem-layout and the `build` job of CI fail.

When you change the ICC profile of the template of `golem new` (`modules/golem-driver/data/icc/`), also change the SHA-256 in the comment of `modules/golem-driver/cbits/japan_color_2011_coated.c`.
Otherwise cabal does not compile the C source again, and the old profile stays in the executable.
When you change its license document, run `sh scripts/gen-embedded.sh` and commit the regenerated `modules/golem-driver/src-plugins/Golem/Driver/New/Embedded.hs` ([root ADR 0829](./docs/adr/0829-give-print-projects-an-output-intent.md)).

There are two manuals, the user manual `manual/` and the developer manual `manual-dev/`; both are written as Golem projects and typeset with Golem ([docs/adr/0024](./docs/adr/0024-manual-audiences-and-policy.md)).
Their readers, style, depth of explanation, grounds and footnotes, structure and code display follow the policy [docs/manual-policy.md](./docs/manual-policy.md).
When implementing an ADR changes what users see, update `manual/` in the same pull request; when it changes how Golem is developed or built upon, update `manual-dev/`.
The manuals describe only the specification that is accepted and implemented.
Before editing a manual, run `sh scripts/manual/build-info.sh manual` (and `manual-dev`) once, so that `common/build-info.gm`, which the colophon imports, exists.
Both manuals must build with `scripts/manual/build.sh` without a single error, warning or notice (the `build` job of CI runs it).
Do not hide notices with `silence-notices` or `--no-notices`.
`.githooks/pre-push` and the `manual` job of CI (`docs.yml`) stop these branches:

- a branch that changes docs/markup.md or docs/specifications.md without changing `manual/` or `manual-dev/`;
- a branch that changes CONTRIBUTING.md or CONTRIBUTING.en.md without changing `manual-dev/`.

When a change does not change what the manuals describe, such as adding a known bug to the specification, end the message of one of the commits of the branch with the trailer line `Manual: unchanged`.
The hook checks from the merge base with your local `origin/main`; if it stops a push because of changes already on `main`, run `git fetch` and push again.

When the build or the tests start to read a document under `docs/`, add it to the list in `scripts/ci/needs-build.sh`.
A document not in the list counts as documentation only, and changing it does not run the build.
In the code, write the path of the document as one string (like `"../../docs/diagnostics/01.md"`).
The `changes` job of CI picks up such strings and checks them against the list ([docs/adr/0021](./docs/adr/0021-docs-workflow-and-ci-gate.md)).
When you build the path from parts, like `"docs" </> "diagnostics" </> "01.md"`, name the document on that line with the comment `-- docs-refs: docs/diagnostics/01.md`.
A line with the string `"docs"` and without the comment fails the same job (`scripts/ci/docs-refs.sh`, [docs/adr/0069](./docs/adr/0069-lint-scripts-bypassed-by-plain-rewrites.md)).

Every package turns an incomplete `case` or function definition into an error with `-Werror=incomplete-patterns` ([docs/adr/0027](./docs/adr/0027-exhaustive-command-dispatch-by-types.md)).
When you add a package under `modules/`, put the flag in the `ghc-options` of the `common warnings` stanza of its cabal file, and write `import: warnings` in each component.
Without it, the `changes` job of CI (`scripts/ci/incomplete-patterns.sh`) fails.

`unsafePerformIO` and its kin (`unsafeDupablePerformIO`, `unsafeInterleaveIO` and others) are used only in the definitions listed in `scripts/ci/unsafe-io-allowed.txt` ([docs/adr/0034](./docs/adr/0034-fewer-unsafe-perform-io.md)).
Work that can be written in IO goes to the IO edges; only when a pure function must call a C library from inside, add the definition and the reason it is kept to the list.
When the list and the sources differ, the `changes` job of CI (`scripts/ci/unsafe-io.sh`) fails.

An executable or a test suite built with `-threaded` is also linked with `-with-rtsopts=-N`, so that it has one capability per processor from the start.
The code does not call `setNumCapabilities`.
Two calls that raise the number of capabilities at the same time stop the runtime of GHC 9.10.3.
tasty 1.5.4 also calls it at start when there are fewer capabilities than processors, and `-N` keeps it from doing so.
If either rule is broken, the `changes` job of CI (`scripts/ci/rts-capabilities.sh`) fails.

In a test suite built with `-threaded`, tasty runs the tests at the same time.
A test that changes the state of the process (an environment variable, the locale encoding, the current directory) is not put in such a suite, as the other tests would read the state half changed.
In golem-driver, such tests go to `golem-driver-global-test`, which is not built with `-threaded` ([docs/adr/0146](./docs/adr/0146-threaded-golem-driver-test.md)).
If a module of the four `-threaded` suites of golem-driver other than golem-driver-parallel-test uses `withEnv`, `setEnv`, `setLocaleEncoding`, `setCurrentDirectory` or the like, the `scripts-linux` job of CI (`scripts/ci/test.sh`) fails.

A test of golem-driver that does not change the state of the process goes to the one suite of its area ([docs/adr/0416](./docs/adr/0416-shorten-the-build-of-the-pull-request-ci.md)).
The structure, the tags and the fonts of the PDF, and the figures that other tools wrote, go to `golem-driver-pdf-test`; paragraphs, headings, notes, figures and their placement, and page breaks go to `golem-driver-page-test`.
HTML, EPUB, plain text, bibliographies, indexes and cross references go to `golem-driver-output-test`; diagnostics, functions, plugins, projects and the checks near the CLI go to `golem-driver-cli-test`.
A new module is listed in the `other-modules` of its suite and in the module of its `main-is` (`PdfMain.hs` and the like).
A module that imports a module of another suite lists that module too in the `other-modules` of its own suite.

The `-threaded` suite `golem-driver-parallel-test` is wrapped in `watchTests` of `Golem.TestSupport.Watchdog` in `modules/golem-test-support`.
A POSIX thread outside the Haskell runtime measures the wall-clock time; when a test runs for more than 300 seconds times the value of `GOLEM_RACE_TESTS`, or the process has not exited that long after its tests ended, it writes the names of the running tests and the heartbeat of the runtime to the standard error and stops the process with `abort()` ([docs/adr/0117](./docs/adr/0117-watchdog-outside-the-runtime-for-threaded-tests.md)).

Before it stops the process, the watchdog also writes the states of the child processes and the threads to the standard error.
On Linux, it writes one line for each child process of the process.
The line holds the name of the child, its state (`S`, `Z` and so on) and the kernel function the child sleeps in (`wchan`).
The lines of the threads of that child follow it, and the lines of the threads of the process itself come last.
A child in state `Z` has ended, but the test has not received its exit status.
A child in state `S` or `D` has not ended.
With no child, it writes `watchdog: no child process` in place of the lines of the children, and still writes the lines of the threads of the process.
On macOS, which has no `/proc`, it writes only the line `watchdog: no /proc, so the processes are not listed` ([docs/adr/0501](./docs/adr/0501-list-the-child-processes-and-threads-when-the-watchdog-fires.md)).

`golem-cli-test` is also wrapped in `watchTests 300`.
The suite once stopped for 600 seconds in CI on aarch64, and the watchdog is applied to a suite once a stop is observed in it ([docs/adr/0117](./docs/adr/0117-watchdog-outside-the-runtime-for-threaded-tests.md)).
However, suites that share one common stanza and the same RTS options get the watchdog together once a stop is observed in any one of them ([docs/adr/0500](./docs/adr/0500-watch-the-threaded-driver-test-suites.md)).

The four suites of golem-driver that import the common stanza `driver-suite` (`golem-driver-pdf-test`, `golem-driver-page-test`, `golem-driver-output-test` and `golem-driver-cli-test`) are also wrapped in `watchTests 300`.
The four are wrapped because `golem-driver-output-test` once stopped in CI on aarch64, and all four get the same `-threaded` and `-N` options from `driver-suite`, so they can stop in the same way.
Their `main` is written on a single line that starts with `main =` and contains `watchTests 300`.
In CI, `scripts/ci/driver-watchdog.sh` reads only that line of each suite that imports `driver-suite`, and fails when one does not contain `watchTests 300` ([docs/adr/0500](./docs/adr/0500-watch-the-threaded-driver-test-suites.md)).

`golem-emet-test` is also wrapped in `watchTests 300`.
The same suite also wraps the whole tree in `localOption (NumThreads 1)`, so its tests run one at a time and `-j` on the command line has no effect.
The reason is a bug of the threaded runtime of GHC on aarch64: when tests that parse .emet run at the same time in one process, every Haskell thread rarely stops, or the process crashes with SIGSEGV (GHC issue #28001).
The suite keeps `-threaded` and `-N`, so the test that evaluates in parallel, which runs threads at the same time inside the test, still runs on several cores ([docs/adr/0207](./docs/adr/0207-run-golem-emet-test-one-test-at-a-time-under-the-watchdog.md)).

Audit records and performance snapshots go under `docs/`, in a directory for each purpose.
These are also not changed once committed.
Records under `docs/audit/`, `docs/audits/`, `docs/benchmarks/`, and `docs/benchmark/` are enforced: the hook and the `adr` job in CI reject changes, deletions, and moves of committed ones ([docs/adr/0011](./docs/adr/0011-update-adr-guard-to-v0.8.0.md), [docs/adr/0012](./docs/adr/0012-update-adr-guard-to-v0.8.1.md)).
Records in directories with other names, such as `docs/ci-timings/`, are not checked and are kept by convention and review.

### Japanese prose

Japanese prose puts each sentence on its own line.
A list item or a table cell may hold several sentences.
Prose does not use dashes (——).
The middle dot (・) is not used to list things in parallel; join them with 、 or と instead.
Other uses of the middle dot, such as separating the words of a loanword, are allowed.

Terms follow the rules of [docs/manual-policy.md](./docs/manual-policy.md).
The rules of the developer manual (diagnostic, not 診断; アセット, not 資産; マシン or 計算機, not 機械; notice and info, not お知らせ) and the rules common to the two manuals (書体 and フォント kept apart; バージョン, not 版, for a version; パブリックドメイン, not 公有) also apply to the specifications under `docs/`, README, CONTRIBUTING, and new ADRs.
Committed ADRs cannot change and keep their old terms.

textlint checks the rules that can be decided from the characters and the lines ([docs/adr/0036](./docs/adr/0036-textlint-for-documents.md)).
The rules, the term dictionaries, and the pinned npm packages are in `tools/textlint/` ([tools/textlint/README.md](./tools/textlint/README.md)).
Install Node and run `sh scripts/ci/textlint.sh`.
The first run installs the packages.
With `TEXTLINT_ARGS=--fix`, it fixes what can be fixed.
It checks the Markdown under `docs/` (but the ADRs and records such as `docs/audits/`), README.md, CONTRIBUTING.md, the ADRs that the branch adds, and the sources of the two manuals.
The `textlint` job of CI (`docs.yml`) runs the same script.
Words chosen by meaning (版 and バージョン, 書体 and フォント) and the length of sentences are not checked; review them.

## Git

### Commits

Write commit messages in English.
Keep each commit to one coherent change.

### Branches and merging

Do not push to `main` directly; create a branch and open a pull request.
Always merge with no-ff.
`main` is protected: it rejects pushes that do not go through a pull request, and merges other than merge commits (squash and rebase).
A merge needs four checks of CI to pass: `ci` (`ci.yml`), and `adr`, `manual`, and `textlint` (`docs.yml`) ([docs/adr/0021](./docs/adr/0021-docs-workflow-and-ci-gate.md), [docs/adr/0022](./docs/adr/0022-manual-as-typesetting-sample.md), [docs/adr/0036](./docs/adr/0036-textlint-for-documents.md)).

Rebasing or force-pushing `main` is forbidden.
The only exception is when a secret such as an API key has been committed by mistake.
Your own branch may be rebased until it is merged.

### Tags and releases

Tags starting with `v` are releases.
Tags with an identifier after the version, such as `v0.0.1-rc`, are pre-releases.
Release notes go in GitHub Releases, written in English.
Group the changes under headings such as Added, Changed, Removed, and Fixed, and where possible add absolute links to the commit or pull request and the ADR for each change.

A release goes as follows ([docs/adr/0004](./docs/adr/0004-binary-distribution-and-release.md)).

1. Run a security audit ([docs/adr/0035](./docs/adr/0035-security-hardening.md)). It is done for every release of a tag starting with `v`, pre-releases (tags with an identifier such as `rc`) included. Look at untrusted input (sources, TOML, images, fonts, CSL-JSON, plugins, symbolic links) and the CI workflows, mainly what changed since the previous audit. Record the results in `docs/audits/<date>-security-audit.md`, in Japanese, and merge it into `main` through a pull request; the record is not changed once committed. Fix each problem found with a failing test first; a fix that changes the specification needs an ADR. Do not tag before the record and the fixes are on `main`.
2. Open a pull request that raises the version. Write the new version (for example `0.1.0-rc1`) into `VERSION` at the root of the repository, and its `X.Y.Z` without the identifier into the `version` of every package's cabal file. The `release-scripts` job of CI checks that the two agree. After rewriting `VERSION`, run `sh scripts/gen-embedded.sh` and put the regenerated `modules/golem-evaluate/src/Golem/Evaluate/Version/Embedded.hs` in the same pull request ([docs/adr/0203](./docs/adr/0203-generated-modules-instead-of-template-haskell-in-golem-driver.md)).
3. Merge the pull request into `main`.
4. Check that a `workflow_dispatch` run of `.github/workflows/release.yml` succeeded at the merge commit ([root ADR 0781](./docs/adr/0781-restore-the-release-workflow.md)). Start it with `gh workflow run release.yml --ref <branch>` from a branch that points at that commit, and see with `gh run view <run ID> --json headSha,conclusion` that `headSha` is the commit and `conclusion` is `success`. The weekly `schedule` run does not replace it, because it skips `ci` and `determinism`. Do not tag before the run succeeds.
5. Tag the checked commit with `v` followed by the content of `VERSION` (for example `v0.1.0-rc1`) and push the tag. When the tag does not match `VERSION`, or its commit is not on `main`, the `version` job of the workflow fails and no release is made.
6. `.github/workflows/release.yml` builds and checks the archives and makes a draft release. A pre-release tag makes a draft marked as a pre-release.
   Right after it makes the archive of `golem.wasm`, the `wasm` job checks its license documents and its `.sha256` with `scripts/release/check-wasm-archive.sh`; it runs on `workflow_dispatch` too ([docs/adr/0230](./docs/adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)).
   After it makes the draft release, the `release` job runs `gh attestation verify` on each uploaded archive and checks the files of `dist/` against the `SHA256SUMS` of the draft ([docs/adr/0230](./docs/adr/0230-check-the-release-workflow-and-ci-history-by-scripts.md)).
7. Read the draft release notes. Fix by hand what the AI classified or summarized badly. When the AI or the check failed, the notes are the list of changes with a `## Unsorted` section; classify and rewrite them. The summary of the workflow says why it failed.
   Before v1.0.0, document the omission of page links in PDF/X-4 and the outstanding ISO 15930-7 checks ([Golem ADR 0350](./docs/adr/0350-omit-page-link-annotations-from-pdf-x-4.md)).
8. Publish the draft on the GitHub Releases page. The workflow never publishes.

To try the build and the checks without a release, run `gh workflow run release.yml --ref <branch>`, which starts the workflow through `workflow_dispatch`.
It makes no release.
The `notes` job, which writes the release notes, does run, and uses the API of an AI.

Tags are handled as follows ([docs/adr/0008](./docs/adr/0008-first-release-verification.md)).

- Never move a pushed tag to another commit.
- The tag of a release that has not been published may be deleted only when the workflow failed or the checks of the archives did not pass. A deleted tag name is never used again; advance the pre-release identifier instead (`rc2` after `rc1`).
- Never delete the tag of a published release.
- A failure that goes away without a code change (a runner problem, a transient network failure, an API limit) is fixed by running the workflow again with the tag unchanged (`gh run rerun <run ID> --failed`).

Record the results of the checks of the archives in `docs/audits/releases/<tag>.md`, in Japanese, and merge it into `main` through a pull request.
When a tag is deleted and the release retried, the record of the deleted tag stays with the failure written in it, and the next tag gets a record of its own.
Records are not changed once committed.

## Test material

When adding outside text or fonts to fixtures, check the license and include the license text.
Record the source in that fixture's README.
Scripts that download material pin and verify the SHA-256 of each file.
Do not write the conversion of the downloaded texts into Golem source in Python.
It is written in Haskell, in the `golem-fixtures` executable of `modules/golem-fixtures`, which `scripts/fixtures/fetch-public-domain.sh` runs with `cabal run` ([docs/adr/0023](docs/adr/0023-fixture-converters-without-python.md)).
This package is not part of the release archives.

## GitHub Actions

Use the latest LTS of Node.
Use the latest major version of each action that runs on Node 24 or later.
Pin each action by the SHA of a commit with the tag of its version as a comment (`- uses: actions/checkout@<40-digit SHA> # v7.0.1`).
The comment is the most specific tag that points at the commit.
CI on a pull request (the `scripts-linux` job) checks this form with `sh scripts/ci/actions-pins.sh check`.
A new workflow is written in the same form.
Once a day, `.github/workflows/advisories.yml` runs `verify` and `latest`: the tag of each comment points at the pinned commit, and the pinned version is the newest upstream.
When it fails, run `sh scripts/ci/actions-pins.sh update` locally and open a pull request with the rewritten workflows.
The description of the pull request includes the output of `update` (which action went from which version to which).
When a major version changes, read the release notes upstream and fix the `with:` of the actions whose inputs changed in the same pull request ([docs/adr/0296](./docs/adr/0296-pin-every-github-action-by-commit-sha.md)).

Keep CI within 5 minutes.
Every change waits for CI, so slow CI slows down development itself.
This project values the speed of development above all, so slow CI is never postponed.
When CI on a pull request exceeds 5 minutes, stop other work and improve CI first (split jobs, cache, skip checks of unchanged modules, and so on).
Whether CI exceeds 5 minutes is judged by the median time of the last 20 successful `ci.yml` runs for pull requests that did not skip `build` ([docs/adr/0392](./docs/adr/0392-budget-the-pull-request-ci-at-five-minutes.md)).
The time of a run is the seconds of the longest path through the job dependencies (`needs`), without the wait for runners.
`sh scripts/ci/ci-critical-path.sh` prints this median, and the list of budgets (`docs/budgets.md`) uses it as the measuring command of this budget.
Record the times before and after the optimization in `docs/ci-timings/`.
The exception is a pull request that changes the wasm toolchain (`scripts/fetch-ghc-wasm.sh`) or the wasm freeze (`cabal.project.wasm.freeze`): the first run of the `wasm` job has no cache, so it may exceed 5 minutes.
Such a pull request records the times of the run without the cache and the run with it in `docs/ci-timings/`.
A run that exceeds 5 minutes because the cache was evicted is not covered by this exception, so fix CI (reduce the size of the caches) first ([docs/adr/0219](./docs/adr/0219-frequency-of-the-wasm-job-and-its-uncached-runs.md)).
`.github/workflows/models.yml` is another exception to this policy.
Running the Alloy models takes far longer than 5 minutes, so the workflow runs only on pull requests and pushes to `main` that change a model (`docs/*/models/`) and once a week, with a limit of 30 minutes.
A pull request that changes a model waits for it ([docs/adr/0235](./docs/adr/0235-check-the-manual-wat-example-the-diagnostic-anchors-and-the-alloy-models-in-ci.md)).
`.github/workflows/models-nightly.yml` runs at night on `main` only and keeps no pull request waiting, so the policy does not concern it; the limit of one command is five and a half hours ([docs/adr/0242](./docs/adr/0242-run-the-heavy-commands-of-the-alloy-models-every-night.md)).

CI fetches the files of their upstreams (the C API of wasmtime, hlint, shem, Neovim, Helix, Chromium, Deno, the jar of Alloy, the source of GMP, and so on) with `scripts/ci/fetch-url.sh`.
`fetch-url.sh` retries every error of `curl`.
It makes 3 attempts, waits 10 and then 30 seconds between them, and gives one `curl` 120 seconds; `FETCH_ATTEMPTS`, `FETCH_WAITS` and `FETCH_MAX_TIME` change them.
A file whose SHA-256 is not the one written in the fetching script fails at once, without a retry.
One archive takes at most about 7 minutes with the retries.
Each step of a workflow that fetches runs one fetching script alone and is stopped by `timeout-minutes: 10`.
The fetch of epubcheck, which runs in the background, is wrapped in `timeout -k 10 600` ([docs/adr/0259](./docs/adr/0259-record-what-the-audit-of-the-ci-release-and-tooling-adrs-found-on-2026-11-09.md)).
The archives are kept in `third_party/downloads` (`GOLEM_DOWNLOADS` changes it), which the workflows cache.
The unpacked trees are not cached.
An archive restored from the cache is always checked by its SHA-256 before it is used, and fetched again when it does not match.
Only the runs of `main` save the caches; pull requests restore those of `main` ([docs/adr/0243](./docs/adr/0243-retry-every-download-and-cache-the-archives-checked-by-sha-256.md)).

## License

Contributions to the two manuals (`manual/` and `manual-dev/`, except `fonts/`) are distributed under [CC0 1.0](./manual/LICENSE) ([docs/adr/0082](./docs/adr/0082-manuals-under-cc0.md)).
Other contributed code and documentation are distributed under the [MIT License](./LICENSE).
