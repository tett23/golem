#!/bin/sh
# The comparison thresholds and invalid measurements (root ADR 0824).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

write_metrics() {
  {
    printf 'book\tvariant\tsample\tinstructions\trss_bytes\twall_s\tcpu_s\theap_bytes\tallocated_bytes\n'
    for book in manual logic kanikosen slides; do
      count=$2
      if [ "$book" = manual ]; then count=$1; fi
      for sample in 1 2 3; do
        printf '%s\tbase\t%s\t1000\t1000\t1.00\t1.00\t100\t200\n' "$book" "$sample"
        printf '%s\thead\t%s\t%s\t%s\t1.00\t1.00\t100\t200\n' "$book" "$sample" "$count" "$3"
      done
    done
  } > "$work/metrics.tsv"
}

expect() {
  sh "$here/check.sh" "$work/metrics.tsv" "$work/mismatches.txt" > "$work/result"
  for result do grep -Fxq "$result" "$work/result"; done
}

: > "$work/mismatches.txt"
write_metrics 980 1020 900
expect adr_0822_a1=true adr_0823_a1=true adr_0822_a2=true adr_0823_a2=true
awk 'BEGIN { FS = OFS = "\t" } $1 == "manual" && $2 == "head" && $3 == 3 { $4 = 1050; $5 = 1100 } { print }' \
  "$work/metrics.tsv" > "$work/outlier.tsv"
mv "$work/outlier.tsv" "$work/metrics.tsv"
expect adr_0822_a2=true adr_0823_a2=true
write_metrics 981 1020 900
expect adr_0822_a2=false adr_0823_a2=true
write_metrics 980 1020 901
expect adr_0822_a2=true adr_0823_a2=false
write_metrics 980 1021 900
expect adr_0822_a2=false adr_0823_a2=false
write_metrics 980 1020 900
printf 'manual 1: PDF differs\n' > "$work/mismatches.txt"
expect adr_0822_a1=false adr_0823_a1=false
write_metrics 0 1020 900
if sh "$here/check.sh" "$work/metrics.tsv" "$work/mismatches.txt" > "$work/result" 2>/dev/null; then
  echo "zero instructions must fail measurement validation" >&2
  exit 1
fi
test ! -s "$work/result"
write_metrics 980 1020 900
sed '$d' "$work/metrics.tsv" > "$work/incomplete.tsv"
if sh "$here/check.sh" "$work/incomplete.tsv" "$work/mismatches.txt" > "$work/result" 2>/dev/null; then
  echo "an incomplete comparison must fail measurement validation" >&2
  exit 1
fi
test ! -s "$work/result"

# A probe must reject any profile other than one positive Ir count.
mkdir "$work/bin"
cat >"$work/bin/valgrind" <<'MOCK'
#!/bin/sh
set -eu
if [ "$1" = --version ]; then
  echo 'valgrind-test'
  exit 0
fi
[ "$1" = --tool=cachegrind ]
[ "$2" = --cache-sim=no ]
[ "$3" = --branch-sim=no ]
case "$4" in --cachegrind-out-file=/*) ;; *) exit 2 ;; esac
case "$5" in --log-file=/*) ;; *) exit 2 ;; esac
[ "$6" = /usr/bin/true ]
printf '%s\n' '{"output":"from Golem"}'
printf '%s\n' "$CACHEGRIND_TEST_PROFILE" >"${4#*=}"
exit "${CACHEGRIND_TEST_STATUS:-0}"
MOCK
chmod +x "$work/bin/valgrind"

probe() {
  PATH="$work/bin:$PATH" CACHEGRIND_TEST_PROFILE="$1" CACHEGRIND_TEST_STATUS="${2:-0}" \
    sh "$here/probe.sh" "$work/probe"
}

valid='events: Ir
summary: 1234567890123'
probe "$valid"
printf 'Ir\t1234567890123\n' | cmp - "$work/probe/instructions.tsv"
grep -Fxq valgrind-test "$work/probe/valgrind-version.txt"

reject_profile() {
  if probe "$@" >"$work/result" 2>&1; then
    echo "invalid Cachegrind measurement passed the probe" >&2
    exit 1
  fi
}
reject_profile "$valid" 1
reject_profile 'events: Ir'
reject_profile 'summary: 9'
reject_profile 'events: Ir
summary: 0'
reject_profile 'events: Ir Dr
summary: 9 7'
reject_profile 'events: Ir
summary: 9
summary: 9'
reject_profile 'events: Ir
events: Ir
summary: 9'

# The benchmark captures Ir while saving the measured program's stdout.
. "$here/cachegrind.sh"
measured=$(PATH="$work/bin:$PATH" CACHEGRIND_TEST_PROFILE="$valid" \
  cachegrind_count "$work/profile.out" "$work/cachegrind.log" "$work/golem.jsonl" /usr/bin/true)
[ "$measured" = 1234567890123 ]
printf '%s\n' '{"output":"from Golem"}' | cmp - "$work/golem.jsonl"
