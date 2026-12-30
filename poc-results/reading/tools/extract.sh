#!/bin/sh
# extract.sh BOOK BEFORE AFTER : every extractor on out/BOOK/BEFORE.pdf (twice, x and y, to know its own noise) and AFTER.pdf, compared byte by byte
R=/private/tmp/claude-clones/ps-logs/reading; T=$R/tools; O=$R/out/$1; GS=$(ls /nix/store/*-ghostscript-10*/bin/gs | tail -1); U=$HOME/.local/share/uv/tools/ndlocr-lite/bin/python
one() { P=$O/$2.pdf; case $1 in
  shem) shem text $P ;; shemjson) shem text $P --format json ;; pdfkit) $T/pdfkit-text $P ;; ax) $T/ax $P ;; poppler) python3 $T/pop.py $P ;;
  pium) $U $T/pium.py $P ;; gs) $GS -q -dBATCH -dNOPAUSE -dSAFER -sDEVICE=txtwrite -sOutputFile=- $P ;; esac; }
for e in ${E:-shem shemjson pdfkit poppler pium gs ax}; do
  one $e $2 > $O/$e.b 2>$O/$e.b.err; rb=$?; one $e $3 > $O/$e.a 2>$O/$e.a.err; ra=$?; s=same; cmp -s $O/$e.b $O/$e.a || s=DIFFERENT
  n=-; [ $s = same ] || { one $e $2 > $O/$e.b2 2>/dev/null; cmp -s $O/$e.b $O/$e.b2 && n=stable || n=noisy; }
  printf '%s\t%s\t%s\texit %s %s\tbytes %s\tlines %s\t%s\n' $1 $e $s $rb $ra $(stat -f %z $O/$e.b) $(wc -l < $O/$e.b) $n | tee -a $R/out/extract.tsv
  [ $s = same ] && { rm -f $O/$e.a $O/$e.a.err $O/$e.b.err; [ $e = ax ] || [ $e = poppler ] || rm -f $O/$e.b; }
done
