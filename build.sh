#!/usr/bin/env bash
set -euo pipefail
APP="MailtoClip"
OUT="build/${APP}.app"
rm -rf build
mkdir -p "${OUT}/Contents/MacOS" "${OUT}/Contents/Resources"
swiftc -O -framework AppKit -o "${OUT}/Contents/MacOS/${APP}" Sources/main.swift
cp Info.plist "${OUT}/Contents/Info.plist"
codesign --force --sign - "${OUT}"
echo "Built ${OUT}"
