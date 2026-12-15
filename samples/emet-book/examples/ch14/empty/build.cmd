$GOLEM build --target text 2>&1 | grep -v -e G03023 -e "^  | chapters" -e "golem explain"; rm -rf build
