# Sourced by measure.sh and probe.sh. The caller provides absolute log paths.

cachegrind_count() (
  output=$1 log=$2 program_stdout=$3
  shift 3
  if ! valgrind --tool=cachegrind --cache-sim=no --branch-sim=no \
    --cachegrind-out-file="$output" --log-file="$log" "$@" >"$program_stdout"; then
    printf 'Cachegrind execution failed: %s\n' "$log" >&2
    exit 1
  fi
  if ! awk '
    $1 == "events:" {
      events++
      if (NF != 2 || $2 != "Ir") invalid = 1
    }
    $1 == "summary:" {
      summaries++
      if (NF != 2 || $2 !~ /^[0-9]+$/ || $2 + 0 <= 0) invalid = 1
      instructions = $2
    }
    END {
      if (invalid || events != 1 || summaries != 1) exit 1
      print instructions
    }' "$output"; then
    printf 'Cachegrind did not produce one positive Ir summary: %s\n' "$log" >&2
    exit 1
  fi
)
