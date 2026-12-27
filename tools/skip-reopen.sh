#!/bin/zsh
# After a crash, macOS asks at the next launch whether to reopen the windows,
# and a test run would wait for an answer forever. Watches the process <pid>
# for its first 15 seconds and, if that question shows, answers "Don't Reopen"
# (its first button) through the accessibility API: no focus, no pointer.
# Only a dialog (AXDialog) is touched, never the main window.
pid=$1
for i in {1..30}; do
  kill -0 $pid 2>/dev/null || exit 0
  answered=$(osascript -e "tell application \"System Events\"
    try
      tell (first process whose unix id is $pid)
        repeat with w in windows
          if subrole of w is \"AXDialog\" and (count of buttons of w) is 2 then
            click button 1 of w
            return \"yes\"
          end if
        end repeat
      end tell
    end try
    return \"no\"
  end tell" 2>/dev/null)
  [[ "$answered" == yes ]] && { echo "answered the reopen question left by an earlier crash"; exit 0; }
  sleep 0.5
done
