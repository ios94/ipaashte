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
static const NSInteger kAshteBadgeTag = 949494;

static UIColor *AshteColorFromHex(NSString *hex) {
    unsigned int rgb = 0;
    if ([[NSScanner scannerWithString:hex] scanHexInt:&rgb]) {
        return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                               green:((rgb >> 8) & 0xFF) / 255.0
                                blue:(rgb & 0xFF) / 255.0
                               alpha:0.95];
    }
    return [UIColor colorWithRed:0.12 green:0.39 blue:0.91 alpha:0.95];
}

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
    if (kAshteLogoB64.length > 32) {
        NSData *d = [[NSData alloc] initWithBase64EncodedString:kAshteLogoB64
                                                     options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (d.length > 0) return [UIImage imageWithData:d];
    }
    return nil;
}

static BOOL AshteIsOldBrand(NSString *txt) {
    if (!txt.length) return NO;
    NSString *norm = [[txt lowercaseString] stringByReplacingOccurrencesOfString:@"0" withString:@"o"];
    return [norm containsString:@"checkover"];
}

static void AshtePatchViews(UIView *root) {
    if (!root || root.hidden || root.alpha < 0.05) return;
    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *lbl = (UILabel *)sub;
            if (AshteIsOldBrand(lbl.text)) {
                lbl.text = kAshteTitle;
                lbl.textColor = UIColor.whiteColor;
            }
        }
        AshtePatchViews(sub);
    }
}

static void AshteEnsureBadge(UIWindow *win, UIImage *logo) {
    if (!win) return;
    AshtePatchViews(win);

    UIView *existing = [win viewWithTag:kAshteBadgeTag];
    if (existing) {
        [win bringSubviewToFront:existing];
        return;
    }

    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(14, 54, 168, 36)];
    badge.tag = kAshteBadgeTag;
    badge.backgroundColor = AshteColorFromHex(kAshteColorHex);
    badge.layer.cornerRadius = 18.0;
    badge.layer.masksToBounds = YES;
    badge.userInteractionEnabled = NO;

    CGFloat x = 12.0;
    if (logo) {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(5, 5, 26, 26)];
        iv.image = logo;
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.layer.cornerRadius = 13.0;
        iv.layer.masksToBounds = YES;
        [badge addSubview:iv];
        x = 37.0;
    }

    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(x, 0, badge.bounds.size.width - x - 8, 36)];
    lbl.text = kAshteTitle;
    lbl.textColor = UIColor.whiteColor;
    lbl.font = [UIFont boldSystemFontOfSize:13.0];
    lbl.adjustsFontSizeToFitWidth = YES;
    lbl.minimumScaleFactor = 0.75;
    [badge addSubview:lbl];

    [win addSubview:badge];
}

static void AshteTick(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIImage *logo = AshteLoadLogo();
            for (UIWindow *w in AshteAllWindows()) {
                AshteEnsureBadge(w, logo);
            }
        } @catch (__unused NSException *e) {}
    });
}

__attribute__((constructor))
static void AshteInit(void) {
    AshteTick();
    for (int i = 1; i <= 8; i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(i * 1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AshteTick();
        });
    }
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
