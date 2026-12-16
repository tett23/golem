set S to "/private/tmp/claude-501/s/414393320872/scratchpad/idpf2/js/"
set f1 to POSIX file (S & "live1.jsx")
set fr to POSIX file (S & "liveread.jsx")
set fs to POSIX file (S & "liveset.jsx")
set fc to POSIX file (S & "liveclose.jsx")
tell application "Adobe InDesign 2027"
  do script f1 language javascript
  delay 6
  do script fr language javascript with arguments {"t1-default"}
  do script fs language javascript with arguments {"wide"}
  delay 6
  do script fr language javascript with arguments {"t2-wide"}
  do script fs language javascript with arguments {"page1"}
  delay 6
  do script fr language javascript with arguments {"t3-page1"}
  do script fc language javascript
end tell
