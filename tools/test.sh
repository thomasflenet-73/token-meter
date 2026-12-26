#!/bin/zsh
# Unit tests of TokenMeterKit. LOT=<name> uses its own build folder, so lots can test side by side.
# Extra arguments go to swift test, e.g. tools/test.sh --filter Pricing
set -u
here=${0:A:h:h}
swift test --package-path "$here" --scratch-path ~/Library/Developer/TokenMeter/test-build${LOT:+-$LOT} "$@"
