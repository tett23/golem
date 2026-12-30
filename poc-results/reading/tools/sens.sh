#!/bin/sh
# sens.sh : which extractors notice each change made by mutate.py (0 = no change)
cd /private/tmp/claude-clones/ps-logs/reading; U=$HOME/.local/share/uv/tools/ndlocr-lite/bin/python
for n in 0 1 2 4 5 6 7 8 9 10; do f=$PWD/out/mutants/$n.pdf; r="$n:"
 for e in ax pdfkit poppler pium shem; do case $e in ax) c="tools/ax";; pdfkit) c="tools/pdfkit-text";; poppler) c="python3 tools/pop.py";; pium) c="$U tools/pium.py";; shem) c="shem text";; esac
  h=$($c $f 2>/dev/null | shasum | cut -c1-8); [ $n = 0 ] && echo $h > out/mutants/$e; [ $h = $(cat out/mutants/$e) ] && r="$r $e:same" || r="$r $e:CHANGED"; done; echo "$r"; done
