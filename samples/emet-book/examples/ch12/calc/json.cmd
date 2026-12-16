$EMET test --no-history -j 1 --seed 7 --format json | jq -c '{seed, jobs, passed, failed}, (.results[] | {test_id, outcome})'
