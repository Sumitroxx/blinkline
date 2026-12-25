#!/bin/zsh
# Builds the app into build/Blinkline.app. Needs only Apple's Command Line Tools.
set -e
DIR=${0:A:h}; OUT=${1:-$DIR/build}; mkdir -p $OUT
swiftc -O -swift-version 5 -target $(uname -m)-apple-macos15.0 -parse-as-library -o $OUT/UsageCard $DIR/Sources/*.swift
echo "Built $OUT/UsageCard"
