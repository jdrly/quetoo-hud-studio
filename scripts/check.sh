#!/bin/zsh
# Every check that needs no window: visibility, types, lint and tests.
set -euo pipefail
cd "${0:A:h:h}"
BLOOD=${BLOOD:-$(whence -p blood || print -r -- "$HOME/.blood/bin/blood")}
# Blood still reads an item without `pub` or `priv` as public, so the compiler doesn't catch these.
if grep -nE '^(fn|struct|enum|const|type|trait|service|layer|linear) ' src/*.blood; then
  print -u2 -r -- "check: mark these items pub or priv"
  exit 1
fi
"$BLOOD" check
"$BLOOD" lint
"$BLOOD" test
