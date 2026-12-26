#!/bin/sh
# Measure the source-map print builds of root ADRs 0822 and 0823 on Linux x86-64 or macOS.
# Both executables see the same project and working directory.
set -eu
export LC_ALL=C TZ=UTC

fail() {
  printf 'typesetting benchmark: %s\n' "$*" >&2
  exit 1
}

[ "$#" -eq 4 ] || fail "usage: $0 <base-golem> <head-golem> <base-sha> <new-artifact-dir>"
base=$1 head=$2 base_sha=$3 result=$4
for path in "$base" "$head" "$result"; do
  case "$path" in /*) ;; *) fail "expected an absolute path: $path" ;; esac
done
[ -x "$base" ] && [ -x "$head" ] || fail 'both Golem executables are required'
case "$base_sha" in ''|*[!0-9a-f]*) fail 'expected a full base commit SHA' ;; esac
[ "${#base_sha}" -eq 40 ] || fail 'expected a full base commit SHA'
os=$(uname -s)
case "$os" in
  Linux)
    [ "$(uname -m)" = x86_64 ] || fail 'Linux x86-64 is required for Cachegrind'
    time_version=$(/usr/bin/time --version) || fail 'GNU time is required'
    valgrind_version=$(valgrind --version) || fail 'Valgrind is required'
    ;;
  Darwin) ;;
  *) fail "unsupported operating system: $os" ;;
esac

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
. "$script_dir/cachegrind.sh"
fixture_commit=${GOLEM_BENCH_FIXTURE_COMMIT:-HEAD}
if [ "$fixture_commit" != HEAD ]; then
  case "$fixture_commit" in *[!0-9a-f]*) fail 'expected a full fixture commit SHA' ;; esac
  [ "${#fixture_commit}" -eq 40 ] || fail 'expected a full fixture commit SHA'
fi
fixture_commit=$(git -C "$root" rev-parse --verify "$fixture_commit^{commit}")
mkdir -p "$result"
for name in metrics.tsv mismatches.txt environment.txt logs; do
  if [ -e "$result/$name" ] || [ -L "$result/$name" ]; then
    fail "benchmark output already exists: $result/$name"
  fi
done
printf 'book\tvariant\tsample\tinstructions\trss_bytes\twall_s\tcpu_s\theap_bytes\tallocated_bytes\n' >"$result/metrics.tsv"
: >"$result/mismatches.txt"
{
  if [ "$os" = Linux ]; then
    cat /etc/os-release
    awk '/^model name/ { print; exit }' /proc/cpuinfo
    awk '/^MemTotal:/ { print }' /proc/meminfo
    printf '%s\n' \
      'Timing, RSS and RTS counters: native executable under GNU time (RSS KiB converted to bytes)' \
      'Instructions: a separate execution under Cachegrind (Ir, cache and branch simulation disabled)' \
      'Project outputs and Golem caches are cleared before each native and profiled execution' \
      "$time_version" "$valgrind_version"
  else
    sw_vers
    sysctl -n machdep.cpu.brand_string hw.memsize
    printf '%s\n' 'Timing, RSS and instructions retired: macOS /usr/bin/time -l'
  fi
  uname -m
  printf 'fixture commit: %s\n' "$fixture_commit"
  printf 'base commit: %s\n' "$base_sha"
  shasum -a 256 "$base" "$head"
} >"$result/environment.txt"

work=$(mktemp -d "${TMPDIR:-/tmp}/golem-typesetting.XXXXXX")
trap 'rm -rf "$work"' 0
trap 'exit 1' HUP INT TERM
export XDG_CACHE_HOME="$work/cache"

# Prepare one copy of the fixtures from the workflow checkout.
git -C "$root" archive --format=tar -o "$work/fixtures.tar" "$fixture_commit" \
  manual samples/math/logic samples/math/fonts samples/kanikosen \
  samples/golem-suite-slides samples/icc
tar -xf "$work/fixtures.tar" -C "$work"
rm "$work/fixtures.tar"
sh "$root/scripts/manual/fetch-fonts.sh" "$work/manual/fonts"
GOLEM_MANUAL_COMMIT=$base_sha GOLEM_MANUAL_TAG=v0 \
  sh "$root/scripts/manual/build-info.sh" "$work/manual"
cp -R "$work/samples/math/fonts" "$work/samples/math/logic/fonts"
cp -R "$work/samples/icc" "$work/samples/math/logic/icc"
cp -R "$work/manual/fonts" "$work/samples/golem-suite-slides/fonts"
cp -R "$work/samples/icc" "$work/samples/golem-suite-slides/icc"

measure() (
  book=$1 variant=$2 sample=$3 binary=$4
  case "$book" in
    manual) project=manual ;;
    logic) project=samples/math/logic ;;
    kanikosen) project=samples/kanikosen ;;
    slides) project=samples/golem-suite-slides ;;
  esac
  cd "$work/$project"
  logs="$result/logs/$book/$variant-$sample"
  mkdir -p "$logs"
  set -- build --target pdf --source-map --format json +RTS -N1 -s -RTS
  if [ "$os" = Linux ]; then
    rm -rf build .golem "$XDG_CACHE_HOME"
  fi
  if ! {
    if [ "$os" = Linux ]; then
      /usr/bin/time -f 'native %e %U %S %M' -o "$logs/time.log" "$binary" "$@"
    else
      /usr/bin/time -l -o "$logs/time.log" "$binary" "$@"
    fi
  } >"$logs/stdout.jsonl" 2>"$logs/stderr.log"; then
    cat "$logs/stderr.log" >&2
    fail "$book $variant sample $sample: PDF build failed"
  fi

  # The RTS writes its statistics last on stderr. Keep all earlier output.
  sed '/^[[:space:]]*[0-9][0-9,]* bytes allocated in the heap[[:space:]]*$/,$d' \
    "$logs/stderr.log" >"$logs/diagnostics.jsonl"

  : >"$logs/hashes.txt"
  if [ -d build/pdf ]; then
    (
      cd build/pdf
      find . -type f \( -name '*.pdf' -o -name 'layout-map.json' -o -name 'pages.json' \) -print >"$logs/paths.txt"
      sort -o "$logs/paths.txt" "$logs/paths.txt"
      while IFS= read -r path; do shasum -a 256 "$path" || exit 1; done <"$logs/paths.txt"
    ) >"$logs/hashes.txt"
  fi
  for file in '\.pdf$' '  \./layout-map\.json$' '  \./pages\.json$'; do
    if ! grep -q "$file" "$logs/hashes.txt"; then
      printf '%s %s sample %s: missing PDF or required JSON output\n' "$book" "$variant" "$sample" >>"$result/mismatches.txt"
      break
    fi
  done
  instructions=
  if [ "$os" = Linux ]; then
    rm -rf build .golem "$XDG_CACHE_HOME"
    profile="$work/cachegrind.out"
    if ! instructions=$(cachegrind_count "$profile" "$logs/cachegrind.log" "$binary" "$@" \
      2>"$logs/cachegrind-stderr.log" >"$logs/cachegrind-stdout.jsonl"); then
      cat "$logs/cachegrind-stderr.log" >&2
      fail "$book $variant sample $sample: Cachegrind instruction measurement failed"
    fi
    rm "$profile"
    rm -rf build .golem "$XDG_CACHE_HOME"
  else
    rm -rf build .golem/kept-pdf
  fi

  if ! awk -v book="$book" -v variant="$variant" -v sample="$sample" \
    -v instructions="$instructions" -v os="$os" '
    FNR == NR && os == "Linux" && $1 == "native" && NF == 5 {
      wall = $2; cpu = $3 + $4
      if (positive_integer($5)) rss = sprintf("%.0f", $5 * 1024)
    }
    FNR == NR && os == "Darwin" {
      if ($2 == "instructions" && $3 == "retired") instructions = $1
      if ($2 == "maximum" && $3 == "resident" && $4 == "set") rss = $1
      if ($2 == "real" && $4 == "user" && $6 == "sys") { wall = $1; cpu = $3 + $5 }
    }
    $2 == "bytes" && $3 == "maximum" && $4 == "residency" { heap = $1; gsub(/,/, "", heap) }
    $2 == "bytes" && $3 == "allocated" && $4 == "in" { allocated = $1; gsub(/,/, "", allocated) }
    function positive_integer(n) { return n ~ /^[0-9]+$/ && n + 0 > 0 }
    END {
      if (!positive_integer(instructions) || !positive_integer(rss) ||
          !(wall > 0) || !(cpu > 0) || !positive_integer(heap) || !positive_integer(allocated))
        exit 1
      printf "%s\t%s\t%s\t%s\t%s\t%.2f\t%.2f\t%s\t%s\n",
        book, variant, sample, instructions, rss, wall, cpu, heap, allocated
    }' "$logs/time.log" "$logs/stderr.log" >>"$result/metrics.tsv"; then
    fail "$book $variant sample $sample: missing or invalid timing, instruction, RSS or RTS counters"
  fi

  printf '%s %s %s\n' "$book" "$variant" "$sample"
)

for sample in 1 2 3; do
  for book in manual logic kanikosen slides; do
    if [ "$sample" -eq 2 ]; then
      measure "$book" head "$sample" "$head"
      measure "$book" base "$sample" "$base"
    else
      measure "$book" base "$sample" "$base"
      measure "$book" head "$sample" "$head"
    fi
    for file in hashes.txt stdout.jsonl diagnostics.jsonl; do
      if ! cmp -s "$result/logs/$book/base-$sample/$file" "$result/logs/$book/head-$sample/$file"; then
        printf '%s sample %s: %s differs\n' "$book" "$sample" "$file" >>"$result/mismatches.txt"
      fi
    done
  done
done

sh "$root/scripts/bench/typesetting/boundary.sh" "$base" "$head" "$work" "$result"
