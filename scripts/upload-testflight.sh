#!/bin/bash
# Builds TrayMe for the App Store and uploads it to App Store Connect, where it
# shows up under TestFlight. It does not submit anything for review.
#
# Run it from Terminal:  bash ~/Documents/projects/TrayMe/scripts/upload-testflight.sh
# Everything it prints is also kept in build/upload.log. More in docs/RELEASE.md.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ -n "$(git status --porcelain)" ]; then
    echo "STOPPED: there are changes that are not committed. Commit or undo them first."
    exit 1
fi

mkdir -p build
exec > >(tee build/upload.log) 2>&1
trap 'echo "STOPPED: the step above failed. Nothing was submitted for review. See docs/RELEASE.md."' ERR

xcode="/Applications/Xcode.app"
[ -d "$xcode" ] || xcode="$(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" | head -1)"
export DEVELOPER_DIR="$xcode/Contents/Developer"
xcodebuild -version

archive="$HOME/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/TrayMe $(date +%H.%M).xcarchive"
export_folder="$(mktemp -d)"

echo "1 of 2: building from commit $(git rev-parse --short HEAD). This takes a minute or two."
xcodebuild archive -quiet \
    -project TrayMe.xcodeproj -scheme TrayMe -configuration Release \
    -destination "generic/platform=macOS" -archivePath "$archive" \
    -allowProvisioningUpdates

plist="$archive/Info.plist"
echo "Built version $(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$plist")" \
     "build $(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' "$plist")"

echo "2 of 2: signing and uploading."
xcodebuild -exportArchive \
    -archivePath "$archive" -exportOptionsPlist scripts/ExportOptions.plist \
    -exportPath "$export_folder" -allowProvisioningUpdates

echo "DONE: uploaded. Apple now checks the build, which can take a while."
