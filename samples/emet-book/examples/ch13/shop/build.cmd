$GOLEM build --target text 2>&1 | grep -v -e G03023 -e "^  | chapters" -e "golem explain"; cat build/text/horizontal/chapters/01.txt; rm -rf build
