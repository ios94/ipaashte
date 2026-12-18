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
#import <objc/runtime.h>

static NSString *const kAshteTitle = @"${SAFE_TITLE}";
static NSString *const kAshteColorHex = @"${CLEAN_COLOR}";
static NSString *const kAshteLogoB64 = @"${B64_LOGO}";
static const NSInteger kAshtePatchedTag = 949495;
static BOOL gAshtePatching = NO;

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

// لابردنی لۆگۆی زیادەی لای ڕاستی هێدەری مینیو (کە پێشتر پاتچ کراوە)
static void AshteRemoveRightHeaderLogo(UIView *header, UIImage *logo) {
    if (!header || !logo) return;
    CGFloat hw = header.bounds.size.width;
    if (hw < 120) return;

    for (UIView *sub in [header.subviews copy]) {
        if (sub.tag == kAshtePatchedTag && CGRectGetMidX(sub.frame) > hw * 0.65) {
            if ([sub isKindOfClass:[UIButton class]]) {
                UIButton *btn = (UIButton *)sub;
                [btn setImage:nil forState:UIControlStateNormal];
                btn.tag = 0;
            } else if ([sub isKindOfClass:[UIImageView class]]) {
                [sub removeFromSuperview];
            }
        }
    }
}

// گۆڕینی دوگمە بازنەییە سەرئاوکەوتووەکەی سەر window (بێ دەستکاری ناو مینیو)
static void AshtePatchFloatingButton(UIView *root, UIImage *logo) {
    if (!root || !logo) return;
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UIWindow class]]) continue;
        if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)sub;
            CGRect f = btn.frame;
            BOOL isFloating = (f.size.width >= 30 && f.size.width <= 90 &&
                               f.size.height >= 30 && f.size.height <= 90 &&
                               fabs(f.size.width - f.size.height) < 12 &&
                               [btn imageForState:UIControlStateNormal] != nil);
            if (isFloating && btn.tag != kAshtePatchedTag) {
                [btn setImage:logo forState:UIControlStateNormal];
                btn.imageView.contentMode = UIViewContentModeScaleAspectFill;
                btn.layer.cornerRadius = f.size.width / 2.0;
                btn.layer.masksToBounds = YES;
                btn.tag = kAshtePatchedTag;
            }
        } else if ([sub isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)sub;
            CGRect f = iv.frame;
            if (f.size.width >= 30 && f.size.width <= 90 && f.size.height >= 30 && f.size.height <= 90 && iv.tag != kAshtePatchedTag) {
                iv.image = logo;
                iv.contentMode = UIViewContentModeScaleAspectFill;
                iv.layer.cornerRadius = f.size.width / 2.0;
                iv.layer.masksToBounds = YES;
                iv.tag = kAshtePatchedTag;
            }
        }
        AshtePatchFloatingButton(sub, logo);
    }
}

static void AshtePatchHierarchy(UIView *root, UIImage *logo) {
    if (!root || root.hidden || root.alpha < 0.02) return;

    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *lbl = (UILabel *)sub;
            if (AshteIsOldBrand(lbl.text)) {
                lbl.text = kAshteTitle;
                if (lbl.superview) {
                    AshteRemoveRightHeaderLogo(lbl.superview, logo);
                }
            }
        } else if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)sub;
            NSString *t = [btn titleForState:UIControlStateNormal];
            if (AshteIsOldBrand(t)) {
                [btn setTitle:kAshteTitle forState:UIControlStateNormal];
            }
        }
        AshtePatchHierarchy(sub, logo);
    }
}

static void AshtePatchAllNow(void) {
    if (gAshtePatching) return;
    gAshtePatching = YES;
    @try {
        UIImage *logo = AshteLoadLogo();
        for (UIWindow *w in AshteAllWindows()) {
            AshtePatchHierarchy(w, logo);
            AshtePatchFloatingButton(w, logo);
        }
    } @catch (__unused NSException *e) {
    } @finally {
        gAshtePatching = NO;
    }
}

static void AshteHookLayoutSubviews(void) {
    Method orig = class_getInstanceMethod([UIView class], @selector(layoutSubviews));
    if (!orig) return;
    IMP origIMP = method_getImplementation(orig);
    IMP newIMP = imp_implementationWithBlock(^(__unsafe_unretained UIView *self) {
        ((void (*)(id, SEL))origIMP)(self, @selector(layoutSubviews));
        if (!gAshtePatching && self.window && !self.hidden) {
            dispatch_async(dispatch_get_main_queue(), ^{
                AshtePatchAllNow();
            });
        }
    });
    method_setImplementation(orig, newIMP);
}

__attribute__((constructor))
static void AshteInit(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        AshteHookLayoutSubviews();
        AshtePatchAllNow();
        [NSTimer scheduledTimerWithTimeInterval:0.25 repeats:YES block:^(__unused NSTimer *t) {
            AshtePatchAllNow();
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
