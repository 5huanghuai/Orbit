#!/bin/bash

# Render system icons locally at build time.
set -euo pipefail
dest="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/MacIcons"
types=/System/Library/CoreServices/CoreTypes.bundle/Contents
mkdir -p "$dest"

render() {
    local name="$1" file
    shift
    for file in "$@"; do
        if [[ -r "$file" ]]; then
            /usr/bin/sips --setProperty format png "$file" --out "$dest/$name.png" >/dev/null
            return
        fi
    done
    # Optional apps and the set of device images vary with macOS.
    if [[ -f "$dest/$name.png" ]]; then /bin/rm "$dest/$name.png"; fi
}

hardware() {
    local name="$1" model
    shift
    local -a paths=()
    for model in "$@"; do
        paths+=("$types/Resources/com.apple.$model.icns"
                "$types"/Library/CoreTypes-*.bundle/Contents/Resources/"com.apple.$model.icns")
    done
    render "$name" "${paths[@]}"
}

hardware studio macstudio
hardware mini macmini-2024 macmini-2020
hardware macBookPro macbookpro-14-late-2023-2-space-black macbookpro-14-2021-space-gray
hardware macBookAir macbookair-13-2025-sky-blue macbookair-13-2022-silver
hardware iMac imac-2024-blue imac-2021-blue
hardware macPro macpro-2019
hardware display studio-display pro-display-xdr

render screen "/System/Applications/Utilities/Screen Sharing.app/Contents/Resources/AppIcon.icns" \
              "/System/Library/CoreServices/Applications/Screen Sharing.app/Contents/Resources/AppIcon.icns"
render terminal /System/Applications/Utilities/Terminal.app/Contents/Resources/Terminal.icns
render tern /Applications/Tern.app/Contents/Resources/tern.icns "$HOME/Applications/Tern.app/Contents/Resources/tern.icns"

render finder /System/Library/CoreServices/Finder.app/Contents/Resources/Finder.icns
render safari /Applications/Safari.app/Contents/Resources/AppIconUpdated.icns /Applications/Safari.app/Contents/Resources/AppIcon.icns
render xcode /Applications/Xcode.app/Contents/Resources/Xcode.icns
render code "/Applications/Visual Studio Code.app/Contents/Resources/Code.icns"
render firefox "/Applications/Firefox.app/Contents/Resources/firefox.icns"
