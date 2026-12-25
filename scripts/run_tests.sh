#!/usr/bin/env bash

set -ex

xcodebuild -version
xcodebuild -project WinTab.xcodeproj -scheme Release -showBuildSettings | grep SWIFT_VERSION

set -o pipefail && xcodebuild test -project WinTab.xcodeproj -scheme Test -configuration Release | scripts/xcbeautify
