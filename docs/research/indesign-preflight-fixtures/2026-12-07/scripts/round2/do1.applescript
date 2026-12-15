on run argv
  set f to POSIX file (item 1 of argv)
  set appn to "Adobe InDesign 2027"
  if (count of argv) > 1 then set appn to item 2 of argv
  using terms from application "Adobe InDesign 2027"
    tell application appn to do script f language javascript
  end using terms from
end run
