#!/bin/sh
# The cloud of the runner, one line: aws, azure or other (root ADR 0532).
# The x86_64 runners of GitHub Actions are on AWS or Azure, and the suites
# take their times by the cloud, so the limits of the suites
# (scripts/ci/suite-limits.tsv) are by architecture and cloud.
#
# RUNNER_CLOUD, when given and not empty, is the answer if it is aws, azure
# or other, and other if it is anything else (for the tests and for running
# by hand). Otherwise /sys/class/dmi/id/sys_vendor tells: "Amazon EC2" is
# aws, "Microsoft Corporation" is azure, and a value not known, or no file,
# is other (the values seen on the runners, root ADR 0532).
# RUNNER_CLOUD_SYS_VENDOR names another file to read in its place.
#
#   runner-cloud.sh
set -u
if [ -n "${RUNNER_CLOUD-}" ]; then
  case $RUNNER_CLOUD in
    aws | azure | other) echo "$RUNNER_CLOUD" ;;
    *) echo other ;;
  esac
  exit 0
fi
VENDOR=$(cat "${RUNNER_CLOUD_SYS_VENDOR:-/sys/class/dmi/id/sys_vendor}" 2>/dev/null) || VENDOR=
case $VENDOR in
  "Amazon EC2") echo aws ;;
  "Microsoft Corporation") echo azure ;;
  *) echo other ;;
esac
