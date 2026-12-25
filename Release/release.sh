#!/bin/zsh
# Makes a release in build/release: a disk image for people, a zip for Homebrew, and the feed that tells Petunia about updates.
# On its own it stops before anything goes to Apple, so you can try what it made. With --send, Apple checks it too.
#
# zsh Release/release.sh [--send]
#
# It needs uv, a Developer ID Application certificate, the update key in the keychain under "petunia", and, for --send, the
# profile that xcrun notarytool store-credentials saves. Its name is Petunia, or what you put in PROFILE.
set -euo pipefail
cd "${0:A:h}/.."
stop() { echo "stopped: $1"; exit 1 }
send=false; [[ ${1:-} == --send ]] && send=true
team=6R6J264YA2 profile=${PROFILE:-Petunia} out=build/release tools=build/dmgbuild
sparkle=.build/artifacts/sparkle/Sparkle/bin
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
app=$out/Petunia.app zip=$out/Petunia-$version.zip image=$out/Petunia-$version.dmg feed=$out/feed

command -v uv > /dev/null || stop "uv is missing. Install it with: brew install uv"
if $send && [[ -n "$(git status --porcelain)" ]]; then stop "commit your changes first"; fi
[[ -e $out ]] && /usr/bin/trash $out
mkdir -p $out $feed

echo "== Tests"
swift test > $out/tests.log 2>&1 || { grep -E "error:|✘" $out/tests.log | head; stop "the tests failed" }
grep "Test run with" $out/tests.log

echo "== Certificate"
# An old certificate and its renewal have the same name, so this takes the one that lasts longest.
security find-certificate -a -c "Developer ID Application" -p > $out/all.pem
awk -v out=$out '/BEGIN/ { n++ } { print > (out "/" n ".pem") }' $out/all.pem
sign="" last=0
for c in $out/<->.pem; do
  sha=$(openssl x509 -in $c -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)
  end=$(date -j -f "%b %e %T %Y %Z" "$(openssl x509 -in $c -noout -enddate | cut -d= -f2)" +%s)
  if security find-identity -v -p codesigning | grep -q $sha && (( end > last )); then sign=$sha last=$end; fi
done
rm -f $out/*.pem
[[ -n $sign ]] || stop "there is no Developer ID Application certificate"
echo "$sign, until $(date -r $last +%Y-%m-%d)"

echo "== Build"
OUT=$out SIGN=$sign ./build.sh > $out/build.log 2>&1 || { tail -20 $out/build.log; stop "the build failed" }
f=$app/Contents/Frameworks/Sparkle.framework
for p in $app $f $f/Versions/B/Autoupdate $f/Versions/B/Updater.app; do
  s=$(codesign -d --verbose=2 $p 2>&1)
  [[ $s == *"Authority=Developer ID Application: "*"($team)"* && $s == *flags=*runtime* && $s == *Timestamp=* ]] || stop "$p is not signed the way Apple asks"
  [[ "$(codesign -d --entitlements - --xml $p 2> /dev/null)" != *get-task-allow* ]] || stop "$p could be opened by a debugger"
done
codesign --verify --deep --strict $app
[[ $(lipo -archs $app/Contents/MacOS/Petunia) == arm64 ]] || stop "Petunia is not built for Apple silicon"
echo "signed, and every part is in order"

apple() {   # apple <file> <what gets the ticket>
  xcrun notarytool submit $1 --keychain-profile $profile --wait | tee $out/apple.log
  grep -q "status: Accepted" $out/apple.log || stop "Apple did not accept $1. Ask why with: xcrun notarytool log <id> --keychain-profile $profile"
  xcrun stapler staple -q $2 && xcrun stapler validate -q $2
}
if $send; then
  echo "== Apple, the app"
  ditto -c -k --keepParent $app $out/apple.zip
  apple $out/apple.zip $app
  rm $out/apple.zip
  spctl -a -vv $app
fi
ditto -c -k --keepParent $app $zip

echo "== Disk image"
place=(660 420 170 490 236)   # the width and the height of the window, where Petunia and Applications are, and how low
swift Release/window.swift $out $place
uv venv --quiet --clear --python ">=3.11" $tools
uv pip install --quiet --python $tools/bin/python --require-hashes --requirement Release/dmgbuild.txt
$tools/bin/dmgbuild -s Release/window.py -D app=$app -D background=$out/window.png -D width=$place[1] -D height=$place[2] -D x=$place[3] -D there=$place[4] -D y=$place[5] Petunia $image > $out/image.log
codesign --sign $sign --timestamp $image
if $send; then
  echo "== Apple, the disk image"
  apple $image $image
  spctl -a -vv -t open --context context:primary-signature $image
fi
at=$(mktemp -d)
hdiutil attach -quiet -nobrowse -noautoopen -readonly -mountpoint $at $image
codesign --verify --deep --strict $at/Petunia.app && good=true || good=false
hdiutil detach -quiet $at
$good || stop "the app in the disk image is not the one that was signed"

echo "== Updates"
cp $image $feed/ && cp Release/notes.md $feed/Petunia-$version.md
$sparkle/generate_appcast --account petunia --critical-update-version "" --embed-release-notes --download-url-prefix "https://github.com/TuguiDragos/Petunia/releases/download/v$version/" $feed
grep -q "edSignature=" $feed/appcast.xml && grep -q "sparkle-signatures" $feed/appcast.xml || stop "the feed is not signed"
mv $feed/appcast.xml $out/ && rm -r $feed

echo "== Ready"
$send || echo "Nothing went to Apple. When it is all good, run it again with --send."
shasum -a 256 $zip $image $out/appcast.xml
