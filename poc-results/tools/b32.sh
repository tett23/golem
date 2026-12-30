cd /private/tmp/claude-clones/golem-timings; export LLVM_OBJCOPY=/nix/store/mxzykyjd429llpnnvy1dvmvrv4sjb42f-llvm-21.1.8/bin/llvm-objcopy
nice cabal build $1 exe:golem > ../ps-logs/build32.log 2>&1; grep -A14 'rror:' ../ps-logs/build32.log | grep -v "Compiling" | head -${2:-90}; tail -1 ../ps-logs/build32.log | cut -c1-200
