#!/usr/bin/env bash
set -euo pipefail

REPO="${REPO:-USERNAME/REPO}"
FROM_TAG="${FROM_TAG:-V.1}"
TO_TAG="${TO_TAG:-V.5}"
NEW_NAME="${NEW_NAME:-keep}"
GAME="${GAME:-all}"
SKIP_EXISTING="${SKIP_EXISTING:-true}"
IPA_LINK="${IPA_LINK:-}"
PAGE_LINK="${PAGE_LINK:-}"
MENU_TITLE="${MENU_TITLE:-AshteMobile}"
MENU_COLOR_HEX="${MENU_COLOR_HEX:-1E64E8}"
DYLIB_ONLY="${DYLIB_ONLY:-false}"

ashte_prepare_assets() {
  mkdir -p dylib_out

  if [[ -f "menu_icon.png" && ! -f "logo.png" ]]; then
    cp -f "menu_icon.png" "logo.png"
  elif [[ -f "logo.png" && ! -f "menu_icon.png" ]]; then
    cp -f "logo.png" "menu_icon.png"
  fi
}

ashte_build_overlay_dylib() {
  local out_dylib="dylib_out/libashte_overlay.dylib"
  if [[ ! -f "AshteOverlay.m" ]]; then
    echo "Warning: AshteOverlay.m not found, skipping overlay build."
    return 0
  fi

  python3 - <<'PY'
import os, re
p = "AshteOverlay.m"
s = open(p, encoding="utf-8").read()
title = os.environ.get("MENU_TITLE", "AshteMobile").replace("\\", "\\\\").replace('"', '\\"')
color = re.sub(r'[^0-9A-Fa-f]', '', os.environ.get("MENU_COLOR_HEX", "1E64E8"))[:6] or "1E64E8"
s = re.sub(r'static NSString \*const kAshteTitle = @"[^"]*";', f'static NSString *const kAshteTitle = @"{title}";', s)
s = re.sub(r'static NSString \*const kAshteColorHex = @"[^"]*";', f'static NSString *const kAshteColorHex = @"{color}";', s)
open(p, "w", encoding="utf-8").write(s)
PY

  local sdk
  sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
  clang -dynamiclib -fobjc-arc -isysroot "$sdk" \
    -target arm64-apple-ios13.0 \
    -framework UIKit -framework Foundation \
    AshteOverlay.m -o "$out_dylib"

  if [[ ! -f "dylib_out/libashte.dylib" ]]; then
    cp -f "$out_dylib" "dylib_out/libashte.dylib"
  fi
}

ashte_inject_app_bundle() {
  local app_dir="$1"
  local dylib_src="dylib_out/libashte_overlay.dylib"

  [[ -d "$app_dir" ]] || return 0

  if [[ -f "logo.png" ]]; then
    cp -f "logo.png" "$app_dir/AshteLogo.png"
    cp -f "logo.png" "$app_dir/logo.png"
  fi
  if [[ -f "menu_icon.png" ]]; then
    cp -f "menu_icon.png" "$app_dir/menu_icon.png"
  fi

  if [[ -f "$dylib_src" ]]; then
    mkdir -p "$app_dir/Frameworks"
    cp -f "$dylib_src" "$app_dir/Frameworks/libashte_overlay.dylib"
  fi
}

ashte_prepare_assets
ashte_build_overlay_dylib

if [[ "${DYLIB_ONLY}" == "true" ]]; then
  echo "DYLIB_ONLY=true -> built overlay dylib only."
  exit 0
fi

# لێرەدا لۆگی داگرتنی IPA، بانگکردنی ashte_inject_app_bundle "$APP_DIR"، و zsign دادەنێیت
