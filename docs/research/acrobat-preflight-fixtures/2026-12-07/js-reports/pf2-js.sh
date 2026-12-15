#!/bin/zsh
# usage: pf2-js.sh <jsfile> ; runs JS in Acrobat under lock, prints result
JS=$(cat "$1")
until mkdir /private/tmp/claude/acrobat.lock 2>/dev/null; do sleep 20; done
trap 'rmdir /private/tmp/claude/acrobat.lock' EXIT
osascript - "$JS" <<'OSA'
on run argv
  with timeout of 300 seconds
    tell application "Adobe Acrobat" to set r to do script (item 1 of argv)
  end timeout
  return r
end run
OSA
