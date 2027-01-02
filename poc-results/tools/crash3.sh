cd /private/tmp/claude-clones/ps-logs/bin1231
for n in 1 2 3; do sed "s#books/manual\"#books/manual-c$n\"#;s#xdg-{b}#xdg-{b}-$n#;s#\"pdf\",#\"pdf\",\"--target\",\"html\",#" crash.py > crash-c$n.py; python3 crash-c$n.py golem-1987 50 & done
wait
uptime; sysctl vm.swapusage; ls -t ~/Library/Logs/DiagnosticReports | grep "^golem-20" | head -4
