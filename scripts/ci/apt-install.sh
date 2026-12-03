#!/bin/sh
# Installs Debian packages on a CI runner, without the recommended packages
# and without updating the index of man-db (docs/adr/0009-ci-speed.md). The
# build job runs it in the background with scripts/ci/bg.sh
# (docs/adr/0037-ci-build-job-speedup.md). A stalled download is dropped in
# 30 seconds and fetched again, up to 3 times, instead of using up the 5
# minutes the build job gives it
# (docs/adr/0062-epubcheck-from-release-with-cache.md).
#
# A slow mirror can still hold the whole of update and install, so the pair
# is cut after 80 seconds (and killed 5 seconds later) and tried up to 3
# times, with dpkg --configure -a before the 2nd and the 3rd to finish what
# the cut left half done. 3 attempts of at most 85 seconds leave 45 of the
# 300 seconds of the build job to the rest (root ADR 0522). An attempt after
# the first that passes says so in one line on stderr; when all 3 fail, the
# exit code is that of the last.
#
#   apt-install.sh PACKAGE...
#
# APT_INSTALL_ATTEMPT_SECONDS replaces the 80 seconds, for the tests.
set -eu
[ $# -ge 1 ] || { echo "usage: apt-install.sh PACKAGE..." >&2; exit 2; }
SECONDS_PER_ATTEMPT=${APT_INSTALL_ATTEMPT_SECONDS:-80}
echo 'man-db man-db/auto-update boolean false' | sudo debconf-set-selections
attempt=1
while :; do
  if [ "$attempt" -gt 1 ]; then sudo dpkg --configure -a || :; fi
  code=0
  timeout -k 5 "$SECONDS_PER_ATTEMPT" sh -c '
    sudo apt-get -o Acquire::http::Timeout=30 -o Acquire::Retries=3 update &&
      sudo apt-get -o Acquire::http::Timeout=30 -o Acquire::Retries=3 install -y --no-install-recommends "$@"
  ' sh "$@" || code=$?
  if [ "$code" -eq 0 ]; then
    if [ "$attempt" -gt 1 ]; then echo "apt-install.sh: attempt $attempt of 3 succeeded" >&2; fi
    exit 0
  fi
  if [ "$attempt" -ge 3 ]; then
    echo "apt-install.sh: all 3 attempts failed" >&2
    exit "$code"
  fi
  attempt=$((attempt + 1))
done
