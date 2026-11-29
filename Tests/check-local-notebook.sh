#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/cookjot-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
sed '/^@main struct CookJotApp/,$d' CookJot/CookJotApp.swift > "$work/Notebook.swift"
xcrun swiftc -module-cache-path "$work/cache" "$work/Notebook.swift" CookJot/RecipeTemplates.swift Tests/LocalNotebookChecks.swift -o "$work/check"
"$work/check"
