cat <<'EOF' | sort > out.txt
if this is $not code "at all
EOF
cat <<A <<-"B"
first
A
	second
	B
echo done; if true; then echo "x $(date +%Y)"; fi
...
cat <<END
never closed
