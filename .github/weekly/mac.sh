#!/bin/bash
# mac.sh install | remove | run
# The part that needs a Mac at home: once a week it plays a song and its clip, without sound and without an account.
set -euo pipefail

home="$HOME/Library/Application Support/Petunia weekly"
agent="$HOME/Library/LaunchAgents/com.tuguidragos.petunia.weekly.plist"
repo=TuguiDragos/Petunia
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

say() {   # say <title> <text>
  osascript - "$1" "$2" <<'APPLE' > /dev/null
on run what
  display notification (item 2 of what) with title (item 1 of what)
end run
APPLE
}

case ${1:-} in
  install)
    mkdir -p "$home" "$(dirname "$agent")"
    cp "$0" "$home/mac.sh"
    cat > "$agent" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>com.tuguidragos.petunia.weekly</string>
<key>ProgramArguments</key><array><string>/bin/bash</string><string>$home/mac.sh</string><string>run</string></array>
<key>StartCalendarInterval</key><dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>11</integer><key>Minute</key><integer>0</integer></dict>
<key>StandardOutPath</key><string>$home/log.txt</string>
<key>StandardErrorPath</key><string>$home/log.txt</string>
</dict></plist>
PLIST
    launchctl bootout "gui/$UID/com.tuguidragos.petunia.weekly" 2> /dev/null || true
    launchctl bootstrap "gui/$UID" "$agent"
    say "Petunia weekly check" "It is ready. You will hear from it only when something changes."
    echo "It runs every Monday at 11:00. If the Mac sleeps then, it runs when it wakes up." ;;
  remove)
    launchctl bootout "gui/$UID/com.tuguidragos.petunia.weekly" 2> /dev/null || true
    for f in "$agent" "$home"; do if [ -e "$f" ]; then /usr/bin/trash "$f"; fi; done
    echo "Removed. The files are in the Trash." ;;
  run)
    echo "--- $(date)"
    trap 'say "Petunia weekly check" "It could not finish. The log is in Petunia weekly."' ERR
    report="$home/report.json"
    if [ -e "$report" ]; then mv "$report" "$home/last report.json"; fi
    if [ -d "$home/Petunia/.git" ]; then git -C "$home/Petunia" pull --quiet --ff-only; else gh repo clone "$repo" "$home/Petunia" -- --quiet --depth 1; fi
    cd "$home/Petunia"
    PETUNIA_WATCH=play PETUNIA_REPORT="$report" swift test --filter youTubeMusicStillFits || true
    level=$(plutil -extract level raw "$report")
    if [ "$level" != fine ]; then say "Petunia weekly check" "$(plutil -extract title raw "$report")"; fi
    bash .github/weekly/issue.sh play "$report"
    bash .github/weekly/badge.sh "$report"
    # GitHub stops a weekly check when nothing happens in a repository for 60 days.
    state=$(gh api "repos/$repo/actions/workflows/weekly.yml" --jq .state 2> /dev/null || echo unknown)
    case $state in disabled*) say "Petunia weekly check" "GitHub has stopped the check there. Open Actions, Weekly check, and enable it." ;; esac ;;
  *) echo "mac.sh install | remove | run"; exit 1 ;;
esac
