#!/bin/zsh
# Builds build/Petunia.app
set -e
cd "${0:A:h}"
swift build -c release
A=build/Petunia.app/Contents
mkdir -p $A/MacOS $A/Resources $A/Frameworks
cp .build/release/Petunia $A/MacOS/Petunia.new
mv -f $A/MacOS/Petunia.new $A/MacOS/Petunia   # a copy that is already open keeps working
cp Info.plist $A/Info.plist
cp Resources/GitHub.svg $A/Resources/
S=.build/artifacts/sparkle/Sparkle   # the part that updates the app
rsync -a --delete --exclude XPCServices --exclude Headers --exclude PrivateHeaders --exclude Modules $S/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework $A/Frameworks/
cp $S/LICENSE $A/Resources/Sparkle-LICENSE.txt
xcrun actool Resources/Petunia.icon --app-icon Petunia --compile $A/Resources --platform macosx --minimum-deployment-target 26.0 --output-partial-info-plist build/icon.plist > build/icon.log
[[ -f $A/Resources/Assets.car ]] || { cat build/icon.log; exit 1 }   # actool can fail without an error
F=$A/Frameworks/Sparkle.framework
codesign --force --sign - $F/Versions/B/Autoupdate $F/Versions/B/Updater.app $F build/Petunia.app
echo "built: build/Petunia.app"
