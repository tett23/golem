$EMET lint fact.emet; echo "lint: $?"
$EMET lint half.emet 2>/dev/null; echo "lint: $?"
$EMET lint nosuch.emet; echo "lint: $?"
$EMET run fact.emet; echo "run: $?"
