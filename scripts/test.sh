#!/bin/zsh
# Runs the unit tests. With only the Command Line Tools installed (no Xcode), swift-testing is not on
# the default search paths, so point the compiler and the linker at the copy the tools ship.
set -euo pipefail
cd "${0:A:h}/.."
flags=(--build-system native)
clt=/Library/Developer/CommandLineTools/Library/Developer
if [[ "$(xcode-select -p 2>/dev/null)" == /Library/Developer/CommandLineTools* && -d $clt/Frameworks/Testing.framework ]]; then
  flags+=(-Xswiftc -F -Xswiftc $clt/Frameworks
          -Xlinker -F -Xlinker $clt/Frameworks
          -Xlinker -rpath -Xlinker $clt/Frameworks
          -Xlinker -rpath -Xlinker $clt/usr/lib)
fi
swift test $flags "$@" 2>&1 | grep -v "^warning: '--build-system native'"
