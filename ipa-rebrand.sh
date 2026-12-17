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

ICON_B64="$(python3 - "$MENU_ICON" <<'PYB64'
import sys, io, base64
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA").resize((120, 120), Image.LANCZOS)
buf = io.BytesIO()
im.save(buf, "PNG", optimize=True)
print(base64.b64encode(buf.getvalue()).decode("ascii"))
PYB64
)"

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
            [s rangeOfString:@"Checkover" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [s rangeOfString:@"iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound);
}

// گۆڕینی هەموو وێنە و لۆگۆکانی ناو سەرەوەی مینیوەکە (Header) بە خێرایی سفر چرکە
static void patchMenuHeader(UIView *view, int depth) {
    if (!view || depth > 5) return;
    UIImage *logo = getMyLogo();
    if (!logo) return;

    for (UIView *sub in view.subviews) {
        CGSize sz = sub.bounds.size;
        // لۆگۆکەی سەرەوەی مینیوەکە قەبارەکەی لە نێوان 20 بۆ 95 پیکسڵدایە
        if (sz.width >= 20 && sz.width <= 95 && sz.height >= 20 && sz.height <= 95) {
            if ([sub isKindOfClass:[UIImageView class]]) {
                UIImageView *iv = (UIImageView *)sub;
                if (iv.image != logo) {
                    iv.image = logo;
                    iv.contentMode = UIViewContentModeScaleAspectFill;
                    iv.layer.cornerRadius = MIN(sz.width, sz.height) * 0.25;
                    iv.clipsToBounds = YES;
                }
            } else if ([sub isKindOfClass:[UIButton class]]) {
                UIButton *btn = (UIButton *)sub;
                // ئاگاداربە دوگمەی دڵەکە (Heart) لای ڕاستە، لۆگۆکە لای چەپە (x < 100)
                if (sub.frame.origin.x < 100) {
                    [btn setImage:logo forState:UIControlStateNormal];
                    [btn setBackgroundImage:nil forState:UIControlStateNormal];
                    btn.imageView.contentMode = UIViewContentModeScaleAspectFill;
                    btn.layer.cornerRadius = MIN(sz.width, sz.height) * 0.25;
                    btn.clipsToBounds = YES;
                }
            }
        }
        patchMenuHeader(sub, depth + 1);
    }
}

// ١. گرتنی نووسین لە چرکەی دروستبووندا
static void (*orig_setText)(UILabel *, SEL, NSString *) = NULL;
static void hooked_setText(UILabel *self, SEL _cmd, NSString *text) {
    BOOL matched = isTargetText(text);
    if (matched) {
        text = kNewTitle;
    }
    if (orig_setText) orig_setText(self, _cmd, text);

    if (matched || (text && [text isEqualToString:kNewTitle])) {
        patchMenuHeader(self.superview, 0);
        patchMenuHeader(self.superview.superview, 0);
        patchMenuHeader(self.superview.superview.superview, 0);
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
        patchMenuHeader(self.superview, 0);
        patchMenuHeader(self.superview.superview, 0);
        patchMenuHeader(self.superview.superview.superview, 0);
    }
}

// ٢. گرتنی کاتی دروستبوونی UIImageView بە initWithImage: (ئەوەی لە وێنەکەتدا بەکارهاتووە!)
static id (*orig_initWithImage)(UIImageView *, SEL, UIImage *) = NULL;
static id hooked_initWithImage(UIImageView *self, SEL _cmd, UIImage *image) {
    UIImageView *iv = orig_initWithImage ? orig_initWithImage(self, _cmd, image) : self;
    UIImage *logo = getMyLogo();
    if (iv && image && logo && image != logo) {
        // ئەگەر وێنەکە لۆگۆی چوارگۆشەی مینیو بوو (وەک 40x40 یان 60x60 یان 100x100)
        if (fabs(image.size.width - image.size.height) < 5.0 &&
            image.size.width >= 24 && image.size.width <= 150) {
            dispatch_async(dispatch_get_main_queue(), ^{
                UIView *p = iv.superview;
                int lvl = 0;
                while (p && lvl < 5) {
                    NSString *c = NSStringFromClass([p class]).lowercaseString ?: @"";
                    if ([c containsString:@"menu"] || [c containsString:@"check"] || [c containsString:@"ig"] || [c containsString:@"mod"] || [c containsString:@"popup"]) {
                        iv.image = logo;
                        iv.contentMode = UIViewContentModeScaleAspectFill;
                        iv.layer.cornerRadius = MIN(iv.bounds.size.width, iv.bounds.size.height) * 0.25;
                        iv.clipsToBounds = YES;
                        break;
                    }
                    p = p.superview;
                    lvl++;
                }
            });
        }
    }
    return iv;
}

// ٣. گرتنی layoutSubviews تا پێش ئەوەی مینیوەکە لەسەر شاشە دەربکەوێت لۆگۆ و ناوەکە بگۆڕێت
static void (*orig_layoutSubviews)(UIView *, SEL) = NULL;
static void hooked_layoutSubviews(UIView *self, SEL _cmd) {
    if (orig_layoutSubviews) orig_layoutSubviews(self, _cmd);
    NSString *c = NSStringFromClass([self class]).lowercaseString ?: @"";
    if ([c containsString:@"igmenu"] || [c containsString:@"check0ver"] || [c containsString:@"modmenu"] || [c containsString:@"igamegod"]) {
        patchMenuHeader(self, 0);
    }
}

__attribute__((constructor))
static void initInstantHook(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Method mText = class_getInstanceMethod([UILabel class], @selector(setText:));
        if (mText) { orig_setText = (void *)method_getImplementation(mText); method_setImplementation(mText, (IMP)hooked_setText); }

        Method mAttr = class_getInstanceMethod([UILabel class], @selector(setAttributedText:));
        if (mAttr) { orig_setAttrText = (void *)method_getImplementation(mAttr); method_setImplementation(mAttr, (IMP)hooked_setAttrText); }

        Method mInitImg = class_getInstanceMethod([UIImageView class], @selector(initWithImage:));
        if (mInitImg) { orig_initWithImage = (void *)method_getImplementation(mInitImg); method_setImplementation(mInitImg, (IMP)hooked_initWithImage); }

        Method mLayout = class_getInstanceMethod([UIView class], @selector(layoutSubviews));
        if (mLayout) { orig_layoutSubviews = (void *)method_getImplementation(mLayout); method_setImplementation(mLayout, (IMP)hooked_layoutSubviews); }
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
