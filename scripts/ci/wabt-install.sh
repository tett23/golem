#!/bin/sh
# Installs wat2wasm of WABT (WebAssembly/wabt) from the tarball of its
# release on GitHub, for the tests of golem-plugin, golem-driver and
# golem-lsp that convert the test plugins written in wat (root ADR 0495).
# The build job runs it in the background with scripts/ci/bg.sh on the
# runners of the tests.
#
#   wabt-install.sh VERSION SHA256_X64 SHA256_ARM64
#
# The tarball is the one of the architecture of the runner (linux-x64 or
# linux-arm64), and its SHA-256 is SHA256_X64 or SHA256_ARM64.
# scripts/ci/fetch-url.sh fetches it, with retries, into WABT_HOME/tar
# (docs/adr/0243); a fetched tarball of another SHA-256 fails, and nothing
# is installed. wat2wasm is copied to /usr/local/bin, which is on the PATH
# already, so that the PATH that cabal keeps in the configuration of every
# package does not change (docs/adr/0097); wat2wasm --version must be
# VERSION. WABT_HOME is $RUNNER_TEMP/wabt by default.
set -eu
[ $# -eq 3 ] || { echo "usage: wabt-install.sh VERSION SHA256_X64 SHA256_ARM64" >&2; exit 2; }
VERSION=$1
case "$(uname -m)" in
  x86_64) ARCH=x64 SHA256=$2 ;;
  aarch64 | arm64) ARCH=arm64 SHA256=$3 ;;
  *) echo "wabt-install.sh: no release of WABT for $(uname -m)" >&2; exit 1 ;;
esac
HOME_DIR=${WABT_HOME:-${RUNNER_TEMP:-/tmp}/wabt}
NAME=wabt-$VERSION
TAR=$HOME_DIR/tar/$NAME-linux-$ARCH.tar.gz

sh "$(dirname "$0")/fetch-url.sh" "$TAR" "$SHA256" "https://github.com/WebAssembly/wabt/releases/download/$VERSION/$NAME-linux-$ARCH.tar.gz"

rm -rf "${HOME_DIR:?}/$NAME"
tar -xzf "$TAR" -C "$HOME_DIR"
[ -x "$HOME_DIR/$NAME/bin/wat2wasm" ] || {
  echo "wabt-install.sh: $TAR has no $NAME/bin/wat2wasm" >&2
  exit 1
}
sudo install -m 755 "$HOME_DIR/$NAME/bin/wat2wasm" /usr/local/bin/wat2wasm
INSTALLED=$(/usr/local/bin/wat2wasm --version)
[ "$INSTALLED" = "$VERSION" ] || {
  echo "wabt-install.sh: wat2wasm --version is $INSTALLED, not $VERSION" >&2
  exit 1
}
echo "wat2wasm $INSTALLED"
