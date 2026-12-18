ashte_prepare_assets() {
  mkdir -p dylib_out
  if [[ -f "menu_icon.png" && ! -f "logo.png" ]]; then
    cp -f "menu_icon.png" "logo.png"
  elif [[ -f "logo.png" && ! -f "menu_icon.png" ]]; then
    cp -f "logo.png" "menu_icon.png"
  fi
}

ashte_embed_menu_icon_auto() {
  local src_img=""
  for candidate in "menu_icon.png" "logo.png" "img/menu_icon.png" "img/logo.png"; do
    if [[ -f "$candidate" ]]; then
      src_img="$candidate"
      break
    fi
  done

  [[ -n "$src_img" && -f "AshteOverlay.m" ]] || return 0

  python3 - <<PY
import base64, io, os, re
from PIL import Image

img = Image.open("${src_img}").convert("RGBA")
img = img.resize((128, 128), Image.Resampling.LANCZOS)
buf = io.BytesIO()
img.save(buf, format="PNG", optimize=True)
b64 = base64.b64encode(buf.getvalue()).decode("ascii")

p = "AshteOverlay.m"
src = open(p, encoding="utf-8").read()

title = os.environ.get("MENU_TITLE", "AshteMobile").replace("\\\\", "\\\\\\\\").replace('"', '\\\\"')
color = re.sub(r'[^0-9A-Fa-f]', '', os.environ.get("MENU_COLOR_HEX", "1E64E8"))[:6] or "1E64E8"

src = re.sub(r'static NSString \*const kAshteTitle = @"[^"]*";', f'static NSString *const kAshteTitle = @"{title}";', src)
src = re.sub(r'static NSString \*const kAshteColorHex = @"[^"]*";', f'static NSString *const kAshteColorHex = @"{color}";', src)

logo_line = f'static NSString *const kAshteEmbeddedLogoB64 = @"{b64}";'
if "kAshteEmbeddedLogoB64" in src:
    src = re.sub(r'static NSString \*const kAshteEmbeddedLogoB64 = @"[^"]*";', logo_line, src)
else:
    src = src.replace(
        'static const NSInteger kAshteBadgeTag = 949494;',
        'static const NSInteger kAshteBadgeTag = 949494;\n' + logo_line
    )

open(p, "w", encoding="utf-8").write(src)
print("Embedded menu_icon.png into AshteOverlay.m, b64 length:", len(b64))
PY
}

ashte_build_overlay_dylib() {
  local out_dylib="dylib_out/libashte_overlay.dylib"
  ashte_prepare_assets

  if [[ ! -f "AshteOverlay.m" ]]; then
    echo "Warning: AshteOverlay.m not found."
    return 0
  fi

  ashte_embed_menu_icon_auto

  local sdk
  sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
  clang -dynamiclib -fobjc-arc -isysroot "$sdk" \
    -target arm64-apple-ios13.0 \
    -framework UIKit -framework Foundation \
    AshteOverlay.m -o "$out_dylib"

  cp -f "$out_dylib" "dylib_out/libashte.dylib"
}

ashte_inject_app_bundle() {
  local app_dir="$1"
  local dylib_src="dylib_out/libashte_overlay.dylib"

  [[ -d "$app_dir" ]] || return 0

  if [[ -f "menu_icon.png" ]]; then
    cp -f "menu_icon.png" "$app_dir/menu_icon.png"
    cp -f "menu_icon.png" "$app_dir/AshteLogo.png"
  fi

  if [[ -f "$dylib_src" ]]; then
    mkdir -p "$app_dir/Frameworks"
    cp -f "$dylib_src" "$app_dir/Frameworks/libashte_overlay.dylib"
  fi
}
