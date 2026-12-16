set S to "/private/tmp/claude-501/s/414393320872/scratchpad/idpf2/js/"
set a to POSIX file (S & "l2setup.jsx")
set r1 to POSIX file (S & "l2r1.jsx")
set s1 to POSIX file (S & "l2set1.jsx")
set r2 to POSIX file (S & "l2r2.jsx")
set s2 to POSIX file (S & "l2set2.jsx")
set r3 to POSIX file (S & "l2r3.jsx")
set c to POSIX file (S & "l2close.jsx")
tell application "Adobe InDesign 2027"
  do script a language javascript
  delay 5
  do script r1 language javascript
  do script s1 language javascript
  delay 5
  do script r2 language javascript
  do script s2 language javascript
  delay 5
  do script r3 language javascript
  do script c language javascript
end tell
