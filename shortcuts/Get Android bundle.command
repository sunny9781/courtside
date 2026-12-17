#!/bin/bash
# Double-click to download the latest TipoffTV .aab (for Google Play) into this shortcuts folder.
cd "$(dirname "$0")/.." || exit 1
if scripts/fetch-aab.sh; then read -n 1 -s -r -p "Done. Press any key to close."; exit 0; fi
read -n 1 -s -r -p "FAILED (see above). Press any key to close."
