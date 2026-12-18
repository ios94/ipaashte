#!/usr/bin/env bash
set -euo pipefail

REPO="${REPO:-ios94/ipaashte}"
FROM_TAG="${FROM_TAG:-V.1}"
TO_TAG="${TO_TAG:-V.5}"
MENU_TITLE="${MENU_TITLE:-AshteMobile}"
MENU_COLOR_HEX="${MENU_COLOR_HEX:-1E64E8}"
DYLIB_ONLY="${DYLIB_ONLY:-true}"

mkdir -p dylib_out

B64_LOGO=""
if [[ -f "menu_icon.png" ]]; then
  B64_LOGO="$(python3 - <<'PY'
import base64, io
from PIL import Image
img = Image.open("menu_icon.png").convert("RGBA").resize((128, 128), Image.Resampling.LANCZOS)
buf = io.BytesIO()
img.save(buf, format="PNG", optimize=True)
print(base64.b64encode(buf.getvalue()).decode("ascii"))
PY
)"
fi

CLEAN_COLOR="$(printf '%s' "$MENU_COLOR_HEX" | tr -cd '0-9A-Fa-f' | cut -c1-6)"
CLEAN_COLOR="${CLEAN_COLOR:-1E64E8}"
SAFE_TITLE="$(printf '%s' "$MENU_TITLE" | sed 's/"/\\"/g')"

cat > /tmp/AshteOverlay_build.m <<EOF
#import <UIKit/UIKit.h>

static NSString *const kAshteTitle = @"${SAFE_TITLE}";
static NSString *const kAshteColorHex = @"${CLEAN_COLOR}";
static NSString *const kAshteLogoB64 = @"${B64_LOGO}";
static const NSInteger kAshtePatchedTag = 949495;

static NSArray<UIWindow *> *AshteAllWindows(void) {
    NSMutableArray<UIWindow *> *wins = [NSMutableArray array];
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]]) {
                for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                    if (!w.hidden && w.alpha > 0.01) [wins addObject:w];
                }
            }
        }
    }
    if (wins.count == 0) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        for (UIWindow *w in UIApplication.sharedApplication.windows) {
            if (!w.hidden && w.alpha > 0.01) [wins addObject:w];
        }
#pragma clang diagnostic pop
    }
    return wins;
}

static UIImage *AshteLoadLogo(void) {
    static UIImage *cached = nil;
    if (!cached && kAshteLogoB64.length > 32) {
        NSData *d = [[NSData alloc] initWithBase64EncodedString:kAshteLogoB64
                                                     options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (d.length > 0) cached = [UIImage imageWithData:d];
    }
    return cached;
}

static BOOL AshteIsOldBrand(NSString *txt) {
    if (!txt.length) return NO;
    NSString *norm = [[txt lowercaseString] stringByReplacingOccurrencesOfString:@"0" withString:@"o"];
    return [norm containsString:@"checkover"];
}

// گۆڕینی وێنەی لۆگۆی کۆن (هەم دوگمە بازنەییەکە و هەم لۆگۆی ناو مینیوەکە)
static void AshteReplaceIconInView(UIView *container, UIImage *logo) {
    if (!container || !logo) return;
    for (UIView *sub in container.subviews) {
        if ([sub isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)sub;
            CGFloat w = iv.bounds.size.width;
            CGFloat h = iv.bounds.size.height;
            if (w >= 20 && w <= 95 && h >= 20 && h <= 95 && iv.tag != kAshtePatchedTag) {
                iv.image = logo;
                iv.contentMode = UIViewContentModeScaleAspectFill;
                iv.layer.cornerRadius = MIN(w, h) / 2.0;
                iv.layer.masksToBounds = YES;
                iv.tag = kAshtePatchedTag;
            }
        } else if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)sub;
            CGFloat w = btn.bounds.size.width;
            CGFloat h = btn.bounds.size.height;
            if (w >= 28 && w <= 85 && h >= 28 && h <= 85 && [btn imageForState:UIControlStateNormal] && btn.tag != kAshtePatchedTag) {
                [btn setImage:logo forState:UIControlStateNormal];
                btn.imageView.contentMode = UIViewContentModeScaleAspectFill;
                btn.layer.cornerRadius = MIN(w, h) / 2.0;
                btn.layer.masksToBounds = YES;
                btn.tag = kAshtePatchedTag;
            }
        }
        AshteReplaceIconInView(sub, logo);
    }
}

static void AshtePatchViews(UIView *root, UIImage *logo) {
    if (!root || root.hidden || root.alpha < 0.05) return;

    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *lbl = (UILabel *)sub;
            if (AshteIsOldBrand(lbl.text)) {
                lbl.text = kAshteTitle;
                // گۆڕینی لۆگۆی تەنیشت ناوەکە لە هەمان هێدەری مینیوەکەدا
                if (lbl.superview) {
                    AshteReplaceIconInView(lbl.superview, logo);
                }
            }
        } else if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)sub;
            NSString *t = [btn titleForState:UIControlStateNormal];
            if (AshteIsOldBrand(t)) {
                [btn setTitle:kAshteTitle forState:UIControlStateNormal];
            }
            // دوگمە بازنەییە سەرئاوکەوتووەکەی مینیو (floating icon button)
            CGFloat w = btn.bounds.size.width;
            CGFloat h = btn.bounds.size.height;
            if (logo && w >= 34 && w <= 75 && fabs(w - h) < 8 && [btn imageForState:UIControlStateNormal] && btn.tag != kAshtePatchedTag) {
                [btn setImage:logo forState:UIControlStateNormal];
                btn.imageView.contentMode = UIViewContentModeScaleAspectFill;
                btn.layer.cornerRadius = w / 2.0;
                btn.layer.masksToBounds = YES;
                btn.tag = kAshtePatchedTag;
            }
        }
        AshtePatchViews(sub, logo);
    }
}

static void AshteTick(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIImage *logo = AshteLoadLogo();
            for (UIWindow *w in AshteAllWindows()) {
                AshtePatchViews(w, logo);
            }
        } @catch (__unused NSException *e) {}
    });
}

__attribute__((constructor))
static void AshteInit(void) {
    // چاودێریکردنی سووک هەموو 0.6 چرکەیەک تا هەر کاتێک مینیوەکە کرایەوە یەکسەر ناو و لۆگۆکە بگۆڕێت
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:0.6 repeats:YES block:^(__unused NSTimer *t) {
            AshteTick();
        }];
    });
}
EOF

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
clang -dynamiclib -fobjc-arc -isysroot "$SDK" \
  -target arm64-apple-ios13.0 \
  -framework UIKit -framework Foundation \
  /tmp/AshteOverlay_build.m -o dylib_out/libashte_overlay.dylib

cp -f dylib_out/libashte_overlay.dylib dylib_out/libashte.dylib
ls -lh dylib_out/

if [[ "${DYLIB_ONLY}" == "true" ]]; then
  echo "Done: DYLIB_ONLY=true"
  exit 0
fi
