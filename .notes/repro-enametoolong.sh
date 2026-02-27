#!/usr/bin/env bash
#
# Reproduces the ENAMETOOLONG bug in Emdash's PATH detection.
#
# What it does:
#   1. Appends a noisy ASCII banner to ~/.zshrc (simulating nvm messages + motd art)
#   2. Runs the same command Emdash uses to read the login shell PATH
#   3. Attempts to spawn `git` with the polluted PATH → ENAMETOOLONG
#   4. Cleans up the injected lines from ~/.zshrc
#
# Usage:  bash .notes/repro-enametoolong.sh
# Safe:   only appends between markers, removes them on exit (even on Ctrl+C).

set -euo pipefail

MARKER="# === EMDASH_ENAMETOOLONG_REPRO ==="
ZSHRC="$HOME/.zshrc"

cleanup() {
  echo ""
  echo "=== Cleaning up ==="
  if grep -qF "$MARKER" "$ZSHRC" 2>/dev/null; then
    sed -i.bak "/$MARKER/,/$MARKER/d" "$ZSHRC" && rm -f "$ZSHRC.bak"
    echo "Removed repro block from $ZSHRC"
  fi
}
trap cleanup EXIT

# --- Step 1: Inject noisy output into .zshrc ---
echo "=== Step 1: Injecting shell noise into ~/.zshrc ==="
cat >> "$ZSHRC" << 'NOISE'
# === EMDASH_ENAMETOOLONG_REPRO ===
# Simulates nvm version switching + ASCII art banner on stdout
echo "Found '/Users/someone/project/.nvmrc' with version <22.20.0>"
echo "Now using node v22.20.0 (npm v10.9.3)"
# ~800 bytes of fake ANSI art to push total noise well past PATH_MAX (1024)
echo "         [38;2;251;39;93m████[0m  [38;2;255;204;0m████[0m"
echo "       [38;2;251;39;93m██████████[0m  [38;2;255;204;0m██████████[0m"
echo "     [38;2;251;39;93m██████████████[0m  [38;2;255;204;0m██████████████[0m"
echo "   [38;2;251;39;93m██████████████████[0m  [38;2;255;204;0m██████████████████[0m"
echo " [38;2;251;39;93m██████████████████████[0m  [38;2;255;204;0m██████████████████████[0m"
echo " [38;2;251;39;93m██████████████████████[0m  [38;2;255;204;0m██████████████████████[0m"
echo "   [38;2;251;39;93m██████████████████[0m  [38;2;255;204;0m██████████████████[0m"
echo "     [38;2;251;39;93m██████████████[0m  [38;2;255;204;0m██████████████[0m"
echo "       [38;2;251;39;93m██████████[0m  [38;2;255;204;0m██████████[0m"
echo "         [38;2;251;39;93m████[0m  [38;2;255;204;0m████[0m"
echo "Welcome to my cool terminal! Have a great day!"
echo "=============================================="
# === EMDASH_ENAMETOOLONG_REPRO ===
NOISE
echo "Done. ~/.zshrc now prints ~1200 bytes of noise on startup."

# --- Step 2: Read PATH the same way Emdash does ---
echo ""
echo "=== Step 2: Reading PATH via 'zsh -ilc \"echo -n \$PATH\"' ==="
RAW_PATH=$(zsh -ilc 'echo -n $PATH' 2>/dev/null || true)

echo "Raw output length: ${#RAW_PATH} bytes"
echo ""
echo "First 200 chars of raw output:"
echo "${RAW_PATH:0:200}"
echo "..."

# --- Step 3: Build a polluted PATH the way Emdash did (before the fix) ---
echo ""
echo "=== Step 3: Splitting into PATH entries (buggy behavior) ==="
IFS=':' read -ra ENTRIES <<< "$RAW_PATH"
echo "Total entries: ${#ENTRIES[@]}"

LONGEST=0
LONGEST_ENTRY=""
for entry in "${ENTRIES[@]}"; do
  if (( ${#entry} > LONGEST )); then
    LONGEST=${#entry}
    LONGEST_ENTRY="$entry"
  fi
done
echo "Longest entry: $LONGEST bytes"
if (( LONGEST > 1024 )); then
  echo "^^^ EXCEEDS PATH_MAX (1024)! This will cause ENAMETOOLONG."
else
  echo "(Entry under PATH_MAX, but appending '/git' could still exceed limits)"
fi

# --- Step 4: Try to use the polluted PATH to find git ---
echo ""
echo "=== Step 4: Attempting 'git --version' with polluted PATH ==="
export PATH="$RAW_PATH"
if git --version 2>&1; then
  echo "Hmm, git still worked. The noise may not have been long enough."
else
  EXIT_CODE=$?
  echo "FAILED with exit code $EXIT_CODE"
  echo "This is the ENAMETOOLONG crash that breaks Emdash."
fi

# --- Step 5: Show the fix ---
echo ""
echo "=== Step 5: Applying the fix (filter entries not starting with /) ==="
FIXED_PATH=""
IFS=':' read -ra ENTRIES <<< "$RAW_PATH"
for entry in "${ENTRIES[@]}"; do
  if [[ "$entry" == /* ]]; then
    if [[ -z "$FIXED_PATH" ]]; then
      FIXED_PATH="$entry"
    else
      FIXED_PATH="$FIXED_PATH:$entry"
    fi
  fi
done
export PATH="$FIXED_PATH"
echo "Filtered PATH entry count: $(echo "$FIXED_PATH" | tr ':' '\n' | wc -l | xargs)"
echo "Attempting 'git --version' with filtered PATH:"
git --version
echo "Success! The fix works."
