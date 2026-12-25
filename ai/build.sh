#!/bin/bash

python3 scripts/assets/compile_illustrations.py --check || exit $?

xcodebuild \
  -project WinTab.xcodeproj \
  -scheme Debug \
  -configuration Debug \
  -derivedDataPath DerivedData
