cd /private/tmp/claude-clones/ps-logs/ir-display
for c in $2; do k=${c%,*}; s=${c#*,}; python3 tj_sim.py sim/$1.pdf sim/$1-$k-$s.pdf $k $s && python3 pix.py sim/$1.pdf sim/$1-$k-$s.pdf 150 | tail -2; rm -rf px/$1-$k-$s-150; done
