B="sh $(dirname $0)/build.sh"; F=/private/tmp/claude-clones/ps-logs/reading/flow; k=logic
rm -rf $F/$k; mkdir -p $F/$k; $B p15-1 golem-p15 $k GOLEM_POC_FLOW_CACHE=$F/$k
KEEP=1 $B p15-2 golem-p15 $k GOLEM_POC_FLOW_CACHE=$F/$k
$B it0 golem-it0 $k; $B it3 golem-it3 $k; $B emt1-on golem-emt1 $k; $B emt1 golem-emt1 $k EMET_TRIALS=; $B emt8 golem-emt8 $k
sh $(dirname $0)/all.sh play magazine golem-suite-slides law-philosophy chemistry manual
