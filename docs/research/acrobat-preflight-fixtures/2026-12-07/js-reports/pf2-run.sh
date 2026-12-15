#!/bin/zsh
# usage: pf2-run.sh <pdf-copy> <jsfile-body using variable D (doc)>
PDF="$1"; BODY=$(cat "$2")
until mkdir /private/tmp/claude/acrobat.lock 2>/dev/null; do sleep 20; done
trap 'rmdir /private/tmp/claude/acrobat.lock' EXIT
osascript - "$PDF" "$BODY" <<'OSA'
on run argv
  set p to item 1 of argv
  set body to item 2 of argv
  with timeout of 400 seconds
    tell application "Adobe Acrobat"
      open (POSIX file p)
      delay 2
      set js to "var D=null; for (var i=0;i<app.activeDocs.length;i++){ if (app.activeDocs[i].path.indexOf('" & (do shell script "basename " & quoted form of p) & "')>=0) D=app.activeDocs[i]; } var OUT=[]; try { " & body & " } catch(e) { OUT.push('ERR '+e); } try { D.closeDoc(true); } catch(e) { OUT.push('CLOSE ERR '+e);} OUT.join('\\n');"
      set r to do script js
    end tell
  end timeout
  return r
end run
OSA
