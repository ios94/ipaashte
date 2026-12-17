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
MENU_ICON="${MENU_ICON:-menu_icon.png}"
NEW_LOGO="${NEW_LOGO:-logo.png}"

if [[ ! -f "$MENU_ICON" ]]; then
  if [[ -f "$NEW_LOGO" ]]; then MENU_ICON="$NEW_LOGO"; else echo "Menu icon not found"; exit 1; fi
fi

WORK="$(pwd)/work"
rm -rf "$WORK"
mkdir -p "$WORK/in" "$WORK/out" dylib_out

if ! command -v insert_dylib >/dev/null 2>&1; then
  git clone --depth 1 https://github.com/tyilo/insert_dylib.git "$WORK/insert_dylib"
  clang -O3 "$WORK/insert_dylib/insert_dylib/main.c" -o /usr/local/bin/insert_dylib
fi

# گۆڕینی لۆگۆکەت بۆ Base64 تا لەناو خودی دایلیبەکەدا بێت
ICON_B64="$(python3 - "$MENU_ICON" <<'PYB64'
import sys, io, base64
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA").resize((120, 120), Image.LANCZOS)
buf = io.BytesIO()
im.save(buf, "PNG", optimize=True)
print(base64.b64encode(buf.getvalue()).decode("ascii"))
PYB64
)"

# دایلیبێکی زۆر سووک: تەنها ناوی Check0ver Team و لۆگۆکە دەگۆڕێت
cat > "$WORK/ashte_hook.m" <<EOF
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const kNewTitle = @"${MENU_TITLE}";
static NSString *const kEmbeddedIconB64 = @"${ICON_B64}";

static UIImage *getMyLogo(void) {
    static UIImage *cached = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSData *d = [[NSData alloc] initWithBase64EncodedString:kEmbeddedIconB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (d) cached = [UIImage imageWithData:d scale:2.0];
    });
    return cached;
}

static BOOL isTargetText(NSString *s) {
    if (!s || s.length == 0) return NO;
    return ([s rangeOfString:@"Check0ver" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [s rangeOfString:@"Checkover" options:NSCaseInsensitiveSearch].location != NSNotFound);
}

static void replaceNearbyLogos(UIView *view, int depth) {
    if (!view || depth > 4) return;
    UIImage *logo = getMyLogo();
    if (!logo) return;

    for (UIView *sub in view.subviews) {
        CGSize sz = sub.bounds.size;
        if (sz.width >= 15 && sz.width <= 110 && sz.height >= 15 && sz.height <= 110) {
            if ([sub isKindOfClass:[UIImageView class]]) {
                UIImageView *iv = (UIImageView *)sub;
                iv.image = logo;
                iv.contentMode = UIViewContentModeScaleAspectFill;
                iv.layer.cornerRadius = MIN(sz.width, sz.height) * 0.25;
                iv.clipsToBounds = YES;
            } else if ([sub isKindOfClass:[UIButton class]]) {
                UIButton *btn = (UIButton *)sub;
                if ([btn imageForState:UIControlStateNormal] || [btn backgroundImageForState:UIControlStateNormal]) {
                    [btn setImage:logo forState:UIControlStateNormal];
                    [btn setBackgroundImage:nil forState:UIControlStateNormal];
                    btn.imageView.contentMode = UIViewContentModeScaleAspectFill;
                }
            }
        }
        replaceNearbyLogos(sub, depth + 1);
    }
}

// ١. هەر کاتێک نووسینی Check0ver Team دەرکەوت، دەبێتە AshteMobile و لۆگۆکانی تەنیشتی دەبنە لۆگۆکەی تۆ
static void (*orig_setText)(UILabel *, SEL, NSString *) = NULL;
static void hooked_setText(UILabel *self, SEL _cmd, NSString *text) {
    BOOL matched = isTargetText(text);
    if (matched) {
        text = kNewTitle;
    }
    if (orig_setText) orig_setText(self, _cmd, text);

    if (matched || (text && [text isEqualToString:kNewTitle])) {
        dispatch_async(dispatch_get_main_queue(), ^{
            replaceNearbyLogos(self.superview, 0);
            replaceNearbyLogos(self.superview.superview, 0);
            replaceNearbyLogos(self.superview.superview.superview, 0);
        });
    }
}

static void (*orig_setAttrText)(UILabel *, SEL, NSAttributedString *) = NULL;
static void hooked_setAttrText(UILabel *self, SEL _cmd, NSAttributedString *attrText) {
    BOOL matched = (attrText && isTargetText(attrText.string));
    if (matched) {
        NSMutableAttributedString *m = [attrText mutableCopy];
        [m replaceCharactersInRange:NSMakeRange(0, m.length) withString:kNewTitle];
        attrText = m;
    }
    if (orig_setAttrText) orig_setAttrText(self, _cmd, attrText);

    if (matched) {
        dispatch_async(dispatch_get_main_queue(), ^{
            replaceNearbyLogos(self.superview, 0);
            replaceNearbyLogos(self.superview.superview, 0);
            replaceNearbyLogos(self.superview.superview.superview, 0);
        });
    }
}

// ٢. هەر کاتێک وێنە لەناو مینیوەکە دانرا، لۆگۆکەی تۆی لەسەر دادەنێت
static void (*orig_setImage)(UIImageView *, SEL, UIImage *) = NULL;
static void hooked_setImage(UIImageView *self, SEL _cmd, UIImage *image) {
    UIImage *logo = getMyLogo();
    if (image && logo && image != logo) {
        UIView *p = self.superview;
        int lvl = 0;
        BOOL insideMenu = NO;
        while (p && lvl < 5) {
            NSString *c = NSStringFromClass([p class]).lowercaseString ?: @"";
            if ([c containsString:@"menu"] || [c containsString:@"check"] || [c containsString:@"ig"] || [c containsString:@"mod"]) {
                insideMenu = YES;
                break;
            }
            p = p.superview;
            lvl++;
        }
        CGSize sz = self.bounds.size;
        if (insideMenu && sz.width >= 15 && sz.width <= 110 && sz.height >= 15 && sz.height <= 110) {
            image = logo;
            self.contentMode = UIViewContentModeScaleAspectFill;
            self.layer.cornerRadius = MIN(sz.width, sz.height) * 0.25;
            self.clipsToBounds = YES;
        }
    }
    if (orig_setImage) orig_setImage(self, _cmd, image);
}

__attribute__((constructor))
static void initSimpleHook(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Method mText = class_getInstanceMethod([UILabel class], @selector(setText:));
        if (mText) { orig_setText = (void *)method_getImplementation(mText); method_setImplementation(mText, (IMP)hooked_setText); }

        Method mAttr = class_getInstanceMethod([UILabel class], @selector(setAttributedText:));
        if (mAttr) { orig_setAttrText = (void *)method_getImplementation(mAttr); method_setImplementation(mAttr, (IMP)hooked_setAttrText); }

        Method mImg = class_getInstanceMethod([UIImageView class], @selector(setImage:));
        if (mImg) { orig_setImage = (void *)method_getImplementation(mImg); method_setImplementation(mImg, (IMP)hooked_setImage); }
    });
}
EOF

echo "== Compiling libashte.dylib"
SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos clang -arch arm64 -dynamiclib \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=12.0 \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -install_name "@executable_path/Frameworks/libashte.dylib" \
  "$WORK/ashte_hook.m" -o "$WORK/libashte.dylib"

codesign -f -s - "$WORK/libashte.dylib" || true
cp "$WORK/libashte.dylib" dylib_out/libashte.dylib

if [[ "${DYLIB_ONLY:-false}" == "true" ]]; then
  gh release view "$TO_TAG" -R "$REPO" >/dev/null 2>&1 || gh release create "$TO_TAG" -R "$REPO" -t "$TO_TAG" -n "Dylib"
  gh release upload "$TO_TAG" dylib_out/libashte.dylib -R "$REPO" --clobber
  echo "Done! libashte.dylib uploaded."
  exit 0
fi

gh release view "$TO_TAG" -R "$REPO" >/dev/null 2>&1 || gh release create "$TO_TAG" -R "$REPO" -t "$TO_TAG" -n "Rebranded IPAs"

process_single_ipa() {
  local ipa="$1"
  local fname="$(basename "$ipa")"
  local T="$WORK/tmp"
  rm -rf "$T" && mkdir -p "$T"
  unzip -q "$ipa" -d "$T"

  local APP="$(ls -d "$T"/Payload/*.app 2>/dev/null | head -n1)"
  mkdir -p "$APP/Frameworks"
  cp "$WORK/libashte.dylib" "$APP/Frameworks/libashte.dylib"

  # تەنها دایلیبەکە دەمیج دەکرێت، دەستکاری هیچ دایلیبێکی تری ناو یارییەکە ناکرێت!
  EXEC_NAME=$(defaults read "$(pwd)/$APP/Info.plist" CFBundleExecutable)
  insert_dylib --inplace --all-yes "@executable_path/Frameworks/libashte.dylib" "$APP/$EXEC_NAME"
  rm -rf "$APP/_CodeSignature"

  (cd "$T" && zip -qry "$WORK/out/$fname" Payload)
  gh release upload "$TO_TAG" "$WORK/out/$fname" -R "$REPO" --clobber
  rm -rf "$T" "$ipa" "$WORK/out/$fname"
}

if [[ -n "$IPA_LINK" ]]; then
  curl -L --fail -o "$WORK/in/game.ipa" "$IPA_LINK"
  process_single_ipa "$WORK/in/game.ipa"
else
  mapfile -t ASSETS < <(gh release view "$FROM_TAG" -R "$REPO" --json assets -q '.assets[].name' | grep -i '\.ipa$' || true)
  for asset in "${ASSETS[@]}"; do
    gh release download "$FROM_TAG" -R "$REPO" -p "$asset" -D "$WORK/in"
    process_single_ipa "$WORK/in/$asset"
  done
fi

rm -rf "$WORK"
echo "Done."
