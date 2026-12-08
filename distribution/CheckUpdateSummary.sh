#!/bin/sh
set -eu

[ "${CONFIGURATION:-}" = Release ] || exit 0

release="${MARKETING_VERSION} (${CURRENT_PROJECT_VERSION})"
catalog="$SCRIPT_INPUT_FILE_0"
reader=/usr/libexec/PlistBuddy
index=0

while "$reader" -c "Print \":$release:$index\"" "$catalog" >/dev/null 2>&1; do
    for field in symbol text; do
        if ! value=$("$reader" -c "Print \":$release:$index:$field\"" "$catalog" 2>/dev/null) ||
            ! printf '%s' "$value" | /usr/bin/grep -q '[^[:space:]]'; then
            printf 'error: AppUpdateNotes.plist entry %s for %s needs a nonempty %s.\n' "$index" "$release" "$field" >&2
            exit 1
        fi
    done
    index=$((index + 1))
done

if [ "$index" -eq 0 ]; then
    printf 'error: Write the What’s New notes for %s in GorillaTranslate/Resources/AppUpdateNotes.plist before building Release.\n' "$release" >&2
    exit 1
fi
