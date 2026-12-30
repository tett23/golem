#!/bin/sh
# diff-units.sh BIN : the changed manual with the kept units and without; keeps both outputs and names what differs
P=/private/tmp/claude-clones/ps-logs; B=$P/bin20/$1; D=$P/edits/du; rm -rf $D; mkdir -p $D
cp -Rc $P/books20/manual $D/b
b() { (cd $D/b && XDG_CACHE_HOME=$P/edits/xdg-manual $B build --target pdf --format json --no-notices --source-map > $D/$1.txt 2>&1); mkdir $D/$1; cp $D/b/build/pdf/* $D/$1/; }
export GOLEM_POC_FLOW_CACHE=$D/cache
b base
perl -CSD -i -pe 'if(!$d && s/^([\x{3041}-\x{3093}\x{4e00}-\x{9fa5}]{4})/$1々/){$d=1}' $D/b/chapters/02-basics.gm
mkdir $D/assumed-only; 
b kept
cp -Rc $D/cache $D/cache-kept
unset GOLEM_POC_FLOW_CACHE; b plain
# only the pages assumed, without the units
mkdir -p $D/a; cp $D/cache/assumed.bin $D/a/; GOLEM_POC_FLOW_CACHE=$D/a; export GOLEM_POC_FLOW_CACHE; b assumed
cd $D; for k in kept assumed; do for f in plain/*; do cmp $f $k/$(basename $f) && echo "$k $(basename $f) same"; done; done
