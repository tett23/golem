#!/bin/sh
# latest.sh [N] : fetch golem, ktav, shem, sofel; when any main changed, rebuild golem and shem from
# origin/main in their own worktrees and measure the preview of the manual N times (cold, then warm).
# One TSV line per run in latest.tsv: time, commits, load, cpu, real, Ginstr, RSS, shem seconds, output hash.
P=/private/tmp/claude-clones/ps-logs; R=/Users/tett23/repositories/src/github.com/tett23; W=/private/tmp/claude-clones; N=${1:-2}
key=""; for r in golem ktav shem sofel; do git -C $R/$r fetch -q origin main; key="$key $r=$(git -C $R/$r rev-parse --short=9 origin/main)"; done
pin=$(git -C $R/golem show origin/main:scripts/fetch-sofel.sh | grep -oE "[0-9a-f]{40}" | head -1 | cut -c1-9)
key="${key# } sofel-pin=$pin"
[ "$(cat $P/latest.key 2>/dev/null)" = "$key" ] && { echo "unchanged: $key"; exit 0; }
for r in golem shem; do [ -d $W/$r-latest ] || git -C $R/$r worktree add -q --detach $W/$r-latest origin/main; git -C $W/$r-latest checkout -q --detach origin/main || exit 1; done
export LLVM_OBJCOPY=/nix/store/mxzykyjd429llpnnvy1dvmvrv4sjb42f-llvm-21.1.8/bin/llvm-objcopy
(cd $W/golem-latest && for s in wasmtime sofel emet; do sh scripts/fetch-$s.sh || exit 1; done >$P/latest-native.log 2>&1 && cabal build exe:golem >$P/latest-golem.log 2>&1) || { echo "golem build failed"; exit 1; }
(cd $W/shem-latest && cargo build --release --locked >$P/latest-shem.log 2>&1) || { echo "shem build failed"; exit 1; }
cp "$(find $W/golem-latest/dist-newstyle -type f -name golem -perm +111 | head -1)" $P/bin20/golem-latest; cp $W/shem-latest/target/release/shem $P/bin20/shem-latest
M=$P/books-latest; rm -rf $M; mkdir $M; cp -Rc $W/golem-latest/manual $M/manual; cp -Rc $P/books20/manual/fonts $M/manual/; cp $P/books20/manual/common/build-info.gm $M/manual/common/
for mode in cold warm; do for i in $(seq $N); do
  L=$(sysctl -n vm.loadavg | cut -d' ' -f2)
  G=$(python3 $P/measure.py $P/bin20/golem-latest $M/manual latest $([ $mode = cold ] && echo --cold) --cache $P/xdg-latest -- --source-map | cut -f2-6)
  H=$(cd $M/manual/build/pdf && cat *.pdf layout-map.json pages.json | shasum -a 256 | cut -c1-10)
  rm -rf $P/out-latest; mkdir $P/out-latest
  S=$( { /usr/bin/time -p $P/bin20/shem-latest render --dpi 150 $M/manual/build/pdf/*.pdf $P/out-latest; } 2>&1 | awk '/^real/{print $2}')
  printf '%s\t%s\t%s\tload=%s\t%s\tshem=%s\t%s\n' "$(date +%m-%dT%H:%M)" "$key" $mode "$L" "$G" "$S" "$H" | tee -a $P/latest.tsv
done; done
echo "$key" > $P/latest.key
