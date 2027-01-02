cd /private/tmp/claude-clones/ps-logs/bin1231
for n in 1 2 3; do sed "s#books/manual\"#books/manual-d$n\"#;s#xdg-{b}#xdg-{b}-$n#;s#\"pdf\",#\"pdf\",\"--target\",\"html\",#" crash.py > crash-d$n.py; python3 crash-d$n.py golem-main0102c 100 & done
wait
uptime; sysctl vm.swapusage; ls -t ~/Library/Logs/DiagnosticReports | grep "^golem-20" | head -4
