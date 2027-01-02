#!/bin/zsh
# Fails if tracked files contain something that looks like personal data or a secret.
# Extra private words can be listed,
# one per line, in the file named by PRIVATE_WORDS (keep that file outside the repository).
set -uo pipefail
cd "${0:A:h}/.."
bad=0
files=("${(@f)$(git ls-files --cached --others --exclude-standard | grep -vE '\.(png|ai|idml|svg)$')}")
report() { [[ -n "$2" ]] && { echo "✘ $1"; echo "$2"; bad=1; }; return 0 }

report "Email address" "$(grep -nEI '[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+\.[A-Za-z]{2,}' $files)"
# Every Mac has /Users/Shared. Anything else on the same line is still caught.
report "Home folder path" "$(grep -nEI '/Users/[A-Za-z]' $files | sed -E 's#/Users/Shared([^A-Za-z]|$)#\1#g' | grep -E '/Users/[A-Za-z]' | grep -vE '^Scripts/check-privacy.sh|/Users/(a|ab|b|me|sample)/|/Users/sample"|/Users/a"')"
report "Key or token" "$(grep -nEI 'BEGIN [A-Z ]*PRIVATE KEY|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AKIA[A-Z0-9]{16}' $files | grep -v '^Scripts/check-privacy.sh')"
# casks.json is made from public data, and its thousands of app names match short words by chance.
if [[ -n "${PRIVATE_WORDS:-}" ]]; then report "Private word" "$(grep -nFIi -f "$PRIVATE_WORDS" ${files:#Scripts/casks.json} | cut -d: -f1,2)"; fi
(( bad )) && exit 1
echo "✓ No personal data or secrets found in ${#files} files."
