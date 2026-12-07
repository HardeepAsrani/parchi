#!/bin/sh
# Resizes icon-1024.png into every size macOS needs and puts them in the
# app's asset catalog. Run after make-app-icon.swift.
set -e
cd "$(dirname "$0")"
OUT=../ParchiMac/Assets.xcassets/AppIcon.appiconset
for px in 16 32 64 128 256 512 1024; do
  sips -z $px $px icon-1024.png --out "$OUT/icon-$px.png" >/dev/null
done
echo "Icon installed in $OUT"
