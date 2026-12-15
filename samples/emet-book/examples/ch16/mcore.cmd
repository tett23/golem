$EMET build fact.emet -o - --dump-mcore 2>&1 >/dev/null | grep '^fn' | sed 's/, pub=[a-z]*\] =/]/'
