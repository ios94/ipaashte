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

if [[ -n "${IPA_LINK//[[:space:]]/}" ]]; then
  _split="$(python3 - "$IPA_LINK" <<'PYL'
import sys, re
raw = sys.argv[1]
urls = re.findall(r'https?://[^\s,;<>"]+', raw)
if not urls:
    print(raw.strip().split()[0] + "\t-")
else:
    ipa = next((u for u in urls if re.search(r'\.ipa($|[?#])', u, re.I) or '/releases/download/' in u), urls[0])
    rest = [u for u in urls if u != ipa]
    print(ipa + "\t" + (rest[0] if rest else "-"))
PYL
)"
  IPA_LINK="${_split%%$'\t'*}"
  _extra="${_split#*$'\t'}"
  if [[ "$_extra" != "-" && -z "$PAGE_LINK" ]]; then PAGE_LINK="$_extra"; fi
else
  IPA_LINK=""
fi

LINK_FILE=""
DIRECT_URL=""
SRC_REPO=""
if [[ -n "$IPA_LINK" ]]; then
  SKIP_EXISTING="false"
  case "$IPA_LINK" in
    https://github.com/*/releases/download/*/*)
      SRC_REPO="${IPA_LINK#https://github.com/}"
      SRC_REPO="${SRC_REPO%%/releases/*}"
      rest="${IPA_LINK#*/releases/download/}"
      FROM_TAG="$(python3 -c 'import sys,urllib.parse as u;print(u.unquote(sys.argv[1]))' "${rest%%/*}")"
      LINK_FILE="$(python3 -c 'import sys,urllib.parse as u;print(u.unquote(sys.argv[1]))' "${rest#*/}")"
      echo "== GitHub release link: repo=$SRC_REPO tag=$FROM_TAG file=$LINK_FILE"
      ;;
    http://*|https://*)
      DIRECT_URL="$IPA_LINK"
      echo "== Direct link mode"
      ;;
    *)
      echo "Bad link. It must start with http:// or https://"
      exit 1
      ;;
  esac
fi

NEW_LOGO="${NEW_LOGO:-logo.png}"
MENU_TITLE="${MENU_TITLE:-AshteMobile}"
MENU_ICON="${MENU_ICON:-menu_icon.png}"
MENU_COLOR_HEX="${MENU_COLOR_HEX:-1E64E8}"
MENU_MODERN="${MENU_MODERN:-true}"
if [[ "$MENU_MODERN" == "true" ]]; then MODERN_FLAG=1; else MODERN_FLAG=0; fi
TELEGRAM_URL="${TELEGRAM_URL:-https://t.me/ashtemobile}"

if [[ ! -f "$MENU_ICON" ]]; then
  if [[ -f "$NEW_LOGO" ]]; then
    MENU_ICON="$NEW_LOGO"
  else
    echo "Menu icon not found: $MENU_ICON"
    exit 1
  fi
fi

resize() {
  python3 - "$1" "$2" "$3" "$4" <<'PYR'
import sys
from PIL import Image
src, w, h, dst = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]
Image.open(src).convert("RGBA").resize((w, h), Image.LANCZOS).save(dst, "PNG")
PYR
}

WORK="$(pwd)/work"
rm -rf "$WORK"
mkdir -p "$WORK/in" "$WORK/out"

ICON_B64="$(python3 - "$MENU_ICON" <<'PYB64'
import sys, io, base64
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGBA").resize((128, 128), Image.LANCZOS)
buf = io.BytesIO()
im.save(buf, "PNG", optimize=True)
print(base64.b64encode(buf.getvalue()).decode("ascii"))
PYB64
)"

read -r R_FLT G_FLT B_FLT HR_FLT HG_FLT HB_FLT < <(python3 - "$MENU_COLOR_HEX" <<'PY'
import sys
h = sys.argv[1].lstrip('#').strip()
if len(h) != 6:
    h = "1E64E8"
r, g, b = int(h[0:2], 16)/255.0, int(h[2:4], 16)/255.0, int(h[4:6], 16)/255.0
print(f"{r:.4f} {g:.4f} {b:.4f} {r*0.75:.4f} {g*0.75:.4f} {b*0.75:.4f}")
PY
)

cat > "$WORK/ashte_hook.m" <<EOF
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <SafariServices/SafariServices.h>
#import <objc/runtime.h>

static NSString *const kNewTitle = @"${MENU_TITLE}";
static const BOOL kAshteModern = ${MODERN_FLAG};
static NSString *const kTelegramURL = @"${TELEGRAM_URL}";
static NSString *const kEmbeddedIconB64 = @"${ICON_B64}";
static NSHashTable<UIWindow *> *gKnownWindows = nil;
static const double kAutoTelegramDelay = 6.0; // seconds after the game becomes active

static UIImage *getCustomMenuIcon(void) {
    static UIImage *cachedIcon = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *p = [[NSBundle mainBundle] pathForResource:@"ashte_menu_icon" ofType:@"png"];
        if (p) {
            cachedIcon = [UIImage imageWithContentsOfFile:p];
        }
        if (!cachedIcon && kEmbeddedIconB64.length > 0) {
            NSData *d = [[NSData alloc] initWithBase64EncodedString:kEmbeddedIconB64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
            if (d) {
                cachedIcon = [UIImage imageWithData:d scale:2.0];
            }
        }
    });
    return cachedIcon;
}

static BOOL isMenuRed(UIColor *color, BOOL *isDarkHeader) {
    if (!color) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        if (r > 0.58 && g < 0.40 && b < 0.40 && a > 0.15) {
            if (isDarkHeader) *isDarkHeader = (r < 0.82);
            return YES;
        }
    }
    CGColorRef cg = color.CGColor;
    if (cg) {
        size_t n = CGColorGetNumberOfComponents(cg);
        const CGFloat *c = CGColorGetComponents(cg);
        if (c && n >= 3) {
            r = c[0]; g = c[1]; b = c[2];
            a = (n >= 4) ? c[3] : 1.0;
            if (r > 0.58 && g < 0.40 && b < 0.40 && a > 0.15) {
                if (isDarkHeader) *isDarkHeader = (r < 0.82);
                return YES;
            }
        }
    }
    return NO;
}

static NSString *extractViewText(UIView *view) {
    if (!view) return nil;
    NSMutableString *out = [NSMutableString string];
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        if (lbl.text) [out appendFormat:@"%@ ", lbl.text];
        if (lbl.attributedText.string) [out appendFormat:@"%@ ", lbl.attributedText.string];
    } else if ([view isKindOfClass:[UIButton class]]) {
        UIButton *btn = (UIButton *)view;
        NSString *t1 = [btn titleForState:UIControlStateNormal];
        NSString *t2 = btn.titleLabel.text;
        NSString *t3 = [btn attributedTitleForState:UIControlStateNormal].string;
        NSString *t4 = btn.titleLabel.attributedText.string;
        if (t1) [out appendFormat:@"%@ ", t1];
        if (t2) [out appendFormat:@"%@ ", t2];
        if (t3) [out appendFormat:@"%@ ", t3];
        if (t4) [out appendFormat:@"%@ ", t4];
        if (@available(iOS 15.0, *)) {
            if (btn.configuration.title) [out appendFormat:@"%@ ", btn.configuration.title];
            if (btn.configuration.attributedTitle.string) [out appendFormat:@"%@ ", btn.configuration.attributedTitle.string];
        }
    } else if ([view isKindOfClass:[UITextView class]]) {
        UITextView *tv = (UITextView *)view;
        if (tv.text) [out appendFormat:@"%@ ", tv.text];
        if (tv.attributedText.string) [out appendFormat:@"%@ ", tv.attributedText.string];
    }
    if ([view.layer isKindOfClass:[CATextLayer class]]) {
        id s = ((CATextLayer *)view.layer).string;
        if ([s isKindOfClass:[NSString class]]) [out appendFormat:@"%@ ", s];
        else if ([s isKindOfClass:[NSAttributedString class]]) [out appendFormat:@"%@ ", ((NSAttributedString *)s).string];
    }
    return out.length > 0 ? out : nil;
}

static BOOL containsVipKeywords(NSString *s) {
    if (!s || s.length == 0) return NO;
    NSArray<NSString *> *keys = @[
        @"Join the ViP", @"Unlimited Feature Access", @"Priority Requests",
        @"Priority Support", @"Support Development", @"non-refundable",
        @"ViP Terms", @"Maybe Later", @"Join Now!", @"iOSGods Apps"
    ];
    for (NSString *k in keys) {
        if ([s rangeOfString:k options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

static BOOL isJoinVipHierarchy(UIView *root) {
    if (!root) return NO;
    if (containsVipKeywords(extractViewText(root))) return YES;
    for (UIView *sub in [root.subviews copy]) {
        if (isJoinVipHierarchy(sub)) return YES;
    }
    return NO;
}

static UIViewController *findOwningViewController(UIView *view) {
    UIResponder *r = view.nextResponder;
    while (r) {
        if ([r isKindOfClass:[UIViewController class]]) return (UIViewController *)r;
        r = r.nextResponder;
    }
    return nil;
}

static BOOL clickMaybeLater(UIView *root) {
    if (!root) return NO;
    NSString *txt = extractViewText(root);
    if (txt && [txt rangeOfString:@"Maybe Later" options:NSCaseInsensitiveSearch].location != NSNotFound) {
        if ([root isKindOfClass:[UIControl class]]) {
            [(UIControl *)root sendActionsForControlEvents:UIControlEventTouchUpInside];
            return YES;
        }
        UIView *p = root;
        while (p) {
            if ([p isKindOfClass:[UIControl class]]) {
                [(UIControl *)p sendActionsForControlEvents:UIControlEventTouchUpInside];
                return YES;
            }
            p = p.superview;
        }
    }
    for (UIView *sub in [root.subviews copy]) {
        if (clickMaybeLater(sub)) return YES;
    }
    return NO;
}

static BOOL ashteHasGameSurface(UIView *v) {
    if (!v) return NO;
    Class metalCls = NSClassFromString(@"CAMetalLayer");
    Class eaglCls = NSClassFromString(@"CAEAGLLayer");
    if ((metalCls && [v.layer isKindOfClass:metalCls]) || (eaglCls && [v.layer isKindOfClass:eaglCls])) return YES;
    for (UIView *sub in [v.subviews copy]) {
        if (ashteHasGameSurface(sub)) return YES;
    }
    return NO;
}

static UIView *ashteFindVipLeaf(UIView *root) {
    if (!root) return nil;
    if (containsVipKeywords(extractViewText(root))) return root;
    for (UIView *sub in [root.subviews copy]) {
        UIView *r = ashteFindVipLeaf(sub);
        if (r) return r;
    }
    return nil;
}

static UIView *ashteSafeVipTarget(UIView *matched) {
    UIView *t = matched;
    while (t.superview && ![t.superview isKindOfClass:[UIWindow class]]) {
        if (ashteHasGameSurface(t.superview)) break;
        t = t.superview;
    }
    return t;
}

static const void *kVipHandledKey = &kVipHandledKey;

static void nukeVipControllerOrView(UIView *vipView) {
    if (!vipView) return;
    if (ashteHasGameSurface(vipView)) {
        UIView *leaf = ashteFindVipLeaf(vipView);
        if (!leaf) return;
        UIView *safe = ashteSafeVipTarget(leaf);
        if (!safe || ashteHasGameSurface(safe)) return;
        vipView = safe;
    }
    NSNumber *lastHandled = objc_getAssociatedObject(vipView, kVipHandledKey);
    double nowT = CFAbsoluteTimeGetCurrent();
    if (lastHandled && nowT - lastHandled.doubleValue < 1.0) return;
    objc_setAssociatedObject(vipView, kVipHandledKey, @(nowT), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL clickedLater = clickMaybeLater(vipView);
    UIViewController *vc = findOwningViewController(vipView);
    if (vc && vc.view == vipView) {
        if (vc.presentingViewController) { [vc dismissViewControllerAnimated:NO completion:nil]; return; }
        if (vc.navigationController && vc.navigationController.presentingViewController) {
            [vc.navigationController dismissViewControllerAnimated:NO completion:nil];
            return;
        }
    }
    UIWindow *win = vipView.window;
    if (win && win != [UIApplication sharedApplication].windows.firstObject && !ashteHasGameSurface(win)) {
        if (isJoinVipHierarchy(win)) {
            win.hidden = YES; win.alpha = 0.0; win.userInteractionEnabled = NO;
            return;
        }
    }
    if (clickedLater) {
        vipView.alpha = 0.0;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            vipView.hidden = YES; vipView.userInteractionEnabled = NO;
            [vipView removeFromSuperview];
        });
        return;
    }
    vipView.hidden = YES; vipView.alpha = 0.0; vipView.userInteractionEnabled = NO;
    [vipView removeFromSuperview];
}

static void openTelegramChannel(void) {
    NSURL *url = [NSURL URLWithString:kTelegramURL];
    if (!url) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app = [UIApplication sharedApplication];
        if ([app respondsToSelector:@selector(openURL:options:completionHandler:)]) {
            [app openURL:url options:@{} completionHandler:nil];
        } else {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
            [app openURL:url];
#pragma clang diagnostic pop
        }
    });
}

static void (*orig_openURL_opts)(id, SEL, NSURL *, NSDictionary *, void (^)(BOOL)) = NULL;
static void hooked_openURL_opts(id self, SEL _cmd, NSURL *url, NSDictionary *options, void (^completion)(BOOL)) {
    NSString *s = url.absoluteString.lowercaseString ?: @"";
    if ([s containsString:@"iosgods"] || [s containsString:@"twitter"] || [s containsString:@"x.com"] || [s containsString:@"facebook"] || [s containsString:@"youtube"]) {
        url = [NSURL URLWithString:kTelegramURL];
    }
    orig_openURL_opts(self, _cmd, url, options, completion);
}

static BOOL (*orig_openURL)(id, SEL, NSURL *) = NULL;
static BOOL hooked_openURL(id self, SEL _cmd, NSURL *url) {
    NSString *s = url.absoluteString.lowercaseString ?: @"";
    if ([s containsString:@"iosgods"] || [s containsString:@"twitter"] || [s containsString:@"x.com"] || [s containsString:@"facebook"] || [s containsString:@"youtube"]) {
        url = [NSURL URLWithString:kTelegramURL];
    }
    return orig_openURL(self, _cmd, url);
}

static const void *kHeartKey = &kHeartKey;
static BOOL isHeartLink(NSURL *url) {
    NSString *s = url.absoluteString.lowercaseString ?: @"";
    if ([s containsString:@"iosgods"]) return YES;
    NSString *host = url.host.lowercaseString ?: @"";
    return [host isEqualToString:@"x.com"] || [host hasSuffix:@".x.com"] ||
           [host isEqualToString:@"twitter.com"] || [host hasSuffix:@".twitter.com"];
}

static id (*orig_sfInitCfg)(id, SEL, NSURL *, SFSafariViewControllerConfiguration *) = NULL;
static id hooked_sfInitCfg(id self, SEL _cmd, NSURL *url, SFSafariViewControllerConfiguration *cfg) {
    id obj = orig_sfInitCfg(self, _cmd, url, cfg);
    if (obj && isHeartLink(url)) objc_setAssociatedObject(obj, kHeartKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return obj;
}

static id (*orig_sfInitReader)(id, SEL, NSURL *, BOOL) = NULL;
static id hooked_sfInitReader(id self, SEL _cmd, NSURL *url, BOOL reader) {
    id obj = orig_sfInitReader(self, _cmd, url, reader);
    if (obj && isHeartLink(url)) objc_setAssociatedObject(obj, kHeartKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return obj;
}

static void (*orig_viewDidAppear)(UIViewController *, SEL, BOOL) = NULL;
static void hooked_viewDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    orig_viewDidAppear(self, _cmd, animated);
    if (![self isKindOfClass:[UIAlertController class]]) {
        NSString *cls = NSStringFromClass([self class]).lowercaseString ?: @"";
        if ([cls containsString:@"vip"] || [cls containsString:@"paywall"] || isJoinVipHierarchy(self.view)) {
            nukeVipControllerOrView(self.view);
        }
    }
}

static void (*orig_presentVC)(id, SEL, UIViewController *, BOOL, void (^)(void)) = NULL;
static void hooked_presentVC(id self, SEL _cmd, UIViewController *vcToPresent, BOOL flag, void (^completion)(void)) {
    if (!vcToPresent) { orig_presentVC(self, _cmd, vcToPresent, flag, completion); return; }
    if ([vcToPresent isKindOfClass:[SFSafariViewController class]] && objc_getAssociatedObject(vcToPresent, kHeartKey)) {
        openTelegramChannel();
        if (completion) completion();
        return;
    }
    NSString *vcClass = NSStringFromClass([vcToPresent class]).lowercaseString ?: @"";
    if ([vcClass containsString:@"vip"] || [vcClass containsString:@"paywall"]) {
        vcToPresent.view.alpha = 0.0;
        orig_presentVC(self, _cmd, vcToPresent, NO, completion);
        return;
    }
    if (![vcToPresent isKindOfClass:[UIAlertController class]]) {
        [vcToPresent loadViewIfNeeded];
        if (isJoinVipHierarchy(vcToPresent.view)) {
            vcToPresent.view.alpha = 0.0;
            orig_presentVC(self, _cmd, vcToPresent, NO, completion);
            return;
        }
        if ([vcToPresent isKindOfClass:[UINavigationController class]]) {
            for (UIViewController *child in ((UINavigationController *)vcToPresent).viewControllers) {
                [child loadViewIfNeeded];
                if (isJoinVipHierarchy(child.view)) {
                    vcToPresent.view.alpha = 0.0;
                    orig_presentVC(self, _cmd, vcToPresent, NO, completion);
                    return;
                }
            }
        }
    }
    if ([vcToPresent isKindOfClass:[UIAlertController class]]) {
        UIAlertController *alert = (UIAlertController *)vcToPresent;
        BOOL isModPopup = NO;
        NSString *t = alert.title ?: @"", *m = alert.message ?: @"";
        if ([t rangeOfString:@"iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [t rangeOfString:kNewTitle options:NSCaseInsensitiveSearch].location != NSNotFound ||
            [m rangeOfString:@"iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound) isModPopup = YES;
        for (UIAlertAction *act in alert.actions) {
            NSString *at = act.title ?: @"";
            if ([at rangeOfString:@"Twitter" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [at rangeOfString:@"iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [at rangeOfString:@"Credit" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [at rangeOfString:@"Thank" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                [at rangeOfString:kNewTitle options:NSCaseInsensitiveSearch].location != NSNotFound) {
                isModPopup = YES; break;
            }
        }
        if (isModPopup && vcToPresent.view.tag != 887766) {
            UIAlertController *cleanAlert = [UIAlertController alertControllerWithTitle:kNewTitle message:nil preferredStyle:UIAlertControllerStyleAlert];
            cleanAlert.view.tag = 887766;
            [cleanAlert addAction:[UIAlertAction actionWithTitle:@"Telegram" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) { openTelegramChannel(); }]];
            [cleanAlert addAction:[UIAlertAction actionWithTitle:@"Dismiss" style:UIAlertActionStyleCancel handler:nil]];
            orig_presentVC(self, _cmd, cleanAlert, flag, completion);
            return;
        }
    }
    orig_presentVC(self, _cmd, vcToPresent, flag, completion);
}

static void (*orig_didMoveToWindow)(UIView *, SEL) = NULL;
static void hooked_didMoveToWindow(UIView *self, SEL _cmd) {
    orig_didMoveToWindow(self, _cmd);
    if (self.window && gKnownWindows) [gKnownWindows addObject:self.window];
    if (containsVipKeywords(extractViewText(self))) {
        dispatch_async(dispatch_get_main_queue(), ^{
            nukeVipControllerOrView(ashteSafeVipTarget(self));
        });
    }
}

static void scrubLayer(CALayer *layer) {
    if (!layer) return;
    BOOL isHeader = NO;
    if (layer.backgroundColor) {
        UIColor *c = [UIColor colorWithCGColor:layer.backgroundColor];
        if (isMenuRed(c, &isHeader)) {
            CGFloat a = CGColorGetAlpha(layer.backgroundColor);
            layer.backgroundColor = (isHeader ? [UIColor colorWithRed:${HR_FLT} green:${HG_FLT} blue:${HB_FLT} alpha:a]
                                              : [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:a]).CGColor;
        }
    }
    if (layer.borderColor && isMenuRed([UIColor colorWithCGColor:layer.borderColor], NULL)) {
        layer.borderColor = [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:1.0].CGColor;
    }
    if ([layer isKindOfClass:[CAShapeLayer class]]) {
        CAShapeLayer *sl = (CAShapeLayer *)layer;
        if (sl.fillColor && isMenuRed([UIColor colorWithCGColor:sl.fillColor], &isHeader))
            sl.fillColor = [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:1.0].CGColor;
        if (sl.strokeColor && isMenuRed([UIColor colorWithCGColor:sl.strokeColor], &isHeader))
            sl.strokeColor = [UIColor colorWithRed:${HR_FLT} green:${HG_FLT} blue:${HB_FLT} alpha:1.0].CGColor;
    }
    for (CALayer *sub in [layer.sublayers copy]) scrubLayer(sub);
}

static BOOL isMenuBlue(UIColor *color, BOOL *isDark) {
    if (!color) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGColorRef cg = color.CGColor;
        size_t n = CGColorGetNumberOfComponents(cg);
        const CGFloat *c = CGColorGetComponents(cg);
        if (!c || n < 3) return NO;
        r = c[0]; g = c[1]; b = c[2]; a = (n >= 4) ? c[3] : 1.0;
    }
    if (a > 0.15 && b > 0.35 && b > r + 0.20 && b >= g) {
        if (isDark) *isDark = (b < 0.75);
        return YES;
    }
    return NO;
}

static UIColor *ashteBlueRepl(BOOL dark, CGFloat a) {
    return dark ? [UIColor colorWithRed:${HR_FLT} green:${HG_FLT} blue:${HB_FLT} alpha:a]
                : [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:a];
}

static void recolorBlueLayer(CALayer *layer) {
    if (!layer) return;
    BOOL d = NO;
    if (layer.backgroundColor && isMenuBlue([UIColor colorWithCGColor:layer.backgroundColor], &d))
        layer.backgroundColor = ashteBlueRepl(d, CGColorGetAlpha(layer.backgroundColor)).CGColor;
    if ([layer isKindOfClass:[CAGradientLayer class]]) {
        CAGradientLayer *gl = (CAGradientLayer *)layer;
        NSMutableArray *arr = [NSMutableArray array];
        BOOL changed = NO;
        for (id col in gl.colors) {
            CGColorRef cg = (__bridge CGColorRef)col;
            if (isMenuBlue([UIColor colorWithCGColor:cg], &d)) {
                [arr addObject:(id)ashteBlueRepl(d, CGColorGetAlpha(cg)).CGColor]; changed = YES;
            } else [arr addObject:col];
        }
        if (changed) gl.colors = arr;
    }
    if ([layer isKindOfClass:[CAShapeLayer class]]) {
        CAShapeLayer *sl = (CAShapeLayer *)layer;
        if (sl.fillColor && isMenuBlue([UIColor colorWithCGColor:sl.fillColor], &d))
            sl.fillColor = ashteBlueRepl(d, 1.0).CGColor;
    }
    for (CALayer *sub in [layer.sublayers copy]) recolorBlueLayer(sub);
}

static void recolorBlueView(UIView *v) {
    if (!v) return;
    BOOL d = NO;
    if (isMenuBlue(v.backgroundColor, &d)) v.backgroundColor = ashteBlueRepl(d, CGColorGetAlpha(v.backgroundColor.CGColor));
    if (isMenuBlue(v.tintColor, &d)) v.tintColor = ashteBlueRepl(NO, 1.0);
    recolorBlueLayer(v.layer);
    for (UIView *sub in [v.subviews copy]) recolorBlueView(sub);
}

static UIView *findMenuRoot(UIView *label) {
    UIWindow *win = label.window;
    if (!win) return nil;
    CGSize ws = win.bounds.size;
    UIView *best = nil, *p = label.superview;
    while (p && p != win) {
        CGSize s = p.bounds.size;
        if (s.width < ws.width * 0.92 && s.height < ws.height * 0.92) best = p;
        else break;
        p = p.superview;
    }
    return best;
}

static NSHashTable *gAshteStyled = nil;
static BOOL ashteAccentIsLight(void) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [ashteBlueRepl(NO, 1.0) getRed:&r green:&g blue:&b alpha:&a];
    return (0.299 * r + 0.587 * g + 0.114 * b) > 0.62;
}
static BOOL ashteIsDarkText(UIColor *c) {
    if (!c) return YES;
    CGFloat r = 0, g = 0, b = 0, a = 0, w = 0;
    if ([c getRed:&r green:&g blue:&b alpha:&a]) return (0.299 * r + 0.587 * g + 0.114 * b) < 0.35;
    if ([c getWhite:&w alpha:&a]) return w < 0.35;
    return NO;
}
static void ashteStyleTree(UIView *v, UIView *root, BOOL light) {
    if (!v) return;
    if ([v isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)v;
        if (![gAshteStyled containsObject:l]) {
            [gAshteStyled addObject:l];
            NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
            NSString *t = [l.text stringByTrimmingCharactersInSet:ws];
            NSString *nt = [kNewTitle stringByTrimmingCharactersInSet:ws];
            BOOL isTitle = (t.length > 0 && [t caseInsensitiveCompare:nt] == NSOrderedSame);
            CGFloat sz = l.font ? l.font.pointSize : 16.0;
            l.font = [UIFont systemFontOfSize:sz weight:(isTitle ? UIFontWeightBold : UIFontWeightSemibold)];
            if (!light && ashteIsDarkText(l.textColor)) l.textColor = [UIColor whiteColor];
        }
    } else if (v != root && v.bounds.size.height <= 1.6 && v.bounds.size.width >= root.bounds.size.width * 0.5) {
        v.backgroundColor = light ? [UIColor colorWithWhite:0.0 alpha:0.12] : [UIColor colorWithWhite:1.0 alpha:0.28];
    }
    for (UIView *sub in [v.subviews copy]) ashteStyleTree(sub, root, light);
}
static void ashteModernize(UIView *root) {
    if (!root) return;
    @try {
        UIWindow *win = root.window;
        if (!win) return;
        CGSize ws = win.bounds.size, rs = root.bounds.size;
        if (rs.width < 120.0 || rs.height < 80.0 || rs.width > ws.width * 0.92 || rs.height > ws.height * 0.80) return;
        if (!gAshteStyled) gAshteStyled = [NSHashTable weakObjectsHashTable];
        BOOL light = ashteAccentIsLight();
        root.layer.cornerRadius = 18.0; root.layer.masksToBounds = YES;
        root.layer.borderWidth = 1.0; root.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.30].CGColor;
        ashteStyleTree(root, root, light);
    } @catch (NSException *e) {}
}

static BOOL isIOSGodsNoticeText(NSString *s) {
    if (!s || s.length == 0) return NO;
    for (NSString *k in @[@"You must login", @"official topic", @"to activate this cheat", @"Cheats by", @"Hacks by"]) {
        if ([s rangeOfString:k options:NSCaseInsensitiveSearch].location != NSNotFound) return YES;
    }
    return NO;
}

static void ashteSwapHeaderIcon(UIView *v, UIView *root, UIImage *img) {
    if (!v || !root || !img) return;
    CGRect r = [v convertRect:v.bounds toView:root];
    BOOL inHeaderLeft = (r.origin.y < 85.0 && CGRectGetMidX(r) < root.bounds.size.width * 0.55);
    BOOL okSize = (r.size.width >= 18.0 && r.size.width <= 150.0 && r.size.height >= 18.0 && r.size.height <= 170.0);
    if (inHeaderLeft && okSize && ![v isKindOfClass:[UILabel class]]) {
        if ([v isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)v;
            if (iv.image != img) { iv.image = img; iv.contentMode = UIViewContentModeScaleAspectFit; }
            return;
        } else if ([v isKindOfClass:[UIButton class]]) {
            UIButton *b = (UIButton *)v;
            UIImage *cur = [b imageForState:UIControlStateNormal];
            if (cur && cur != img) [b setImage:img forState:UIControlStateNormal];
            return;
        } else if (v.layer.contents) {
            v.layer.contents = (__bridge id)img.CGImage; v.layer.contentsGravity = kCAGravityResizeAspect;
            return;
        }
    }
    for (UIView *s in [v.subviews copy]) ashteSwapHeaderIcon(s, root, img);
}

static BOOL ashteInsideMenuPanel(UIView *view) {
    UIWindow *win = view.window;
    if (!win) return NO;
    CGSize ws = win.bounds.size;
    for (UIView *p = view.superview; p && p != win; p = p.superview) {
        CGSize ps = p.bounds.size;
        if (ps.width >= ws.width * 0.35 && ps.width < ws.width * 0.92 &&
            ps.height >= ws.height * 0.15 && ps.height < ws.height * 0.92) return YES;
    }
    return NO;
}

static BOOL isFloatingModWidget(UIView *view) {
    if (!view || !view.superview || !view.window) return NO;
    if (ashteInsideMenuPanel(view)) return NO;
    CGSize sz = view.bounds.size;
    CGSize winSz = view.window.bounds.size;
    if (sz.width < 24.0 || sz.height < 24.0) return NO;
    if (sz.width > 120.0 || sz.height > 150.0) return NO;
    if (sz.width >= winSz.width * 0.35) return NO;

    NSString *cls = NSStringFromClass([view class]).lowercaseString ?: @"";
    if ([cls containsString:@"menu"] || [cls containsString:@"float"] || [cls containsString:@"mod"] ||
        [cls containsString:@"icon"] || [cls containsString:@"btn"] || [cls containsString:@"button"] ||
        [cls containsString:@"igamegod"] || [cls containsString:@"check0ver"] || [cls containsString:@"logo"]) {
        return YES;
    }
    if (view.gestureRecognizers.count > 0 || view.superview.gestureRecognizers.count > 0) {
        return YES;
    }
    if ([view isKindOfClass:[UIControl class]] || [view.superview isKindOfClass:[UIControl class]]) {
        return YES;
    }
    if (fabs(sz.width - sz.height) <= 25.0 || (sz.height > sz.width && sz.height <= sz.width * 1.85)) {
        return YES;
    }
    return NO;
}

static void scrubViewHierarchy(UIView *view) {
    if (!view || view.hidden) return;
    if (containsVipKeywords(extractViewText(view))) {
        nukeVipControllerOrView(ashteSafeVipTarget(view));
        return;
    }
    if ([view isKindOfClass:[WKWebView class]] && view.tag != 554433) {
        view.tag = 554433;
        WKWebView *wv = (WKWebView *)view;
        [wv evaluateJavaScript:@"document.body ? document.body.innerText : ''" completionHandler:^(id res, NSError *err) {
            if ([res isKindOfClass:[NSString class]] && containsVipKeywords((NSString *)res)) {
                [wv evaluateJavaScript:@"Array.from(document.querySelectorAll('*')).find(e => e.textContent.trim()==='Maybe Later')?.click();" completionHandler:nil];
                nukeVipControllerOrView(wv);
            } else view.tag = 0;
        }];
    }
    BOOL isHeader = NO;
    if (isMenuRed(view.backgroundColor, &isHeader)) {
        CGFloat alpha = CGColorGetAlpha(view.backgroundColor.CGColor);
        view.backgroundColor = isHeader ? [UIColor colorWithRed:${HR_FLT} green:${HG_FLT} blue:${HB_FLT} alpha:alpha]
                                        : [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:alpha];
    }
    if (isMenuRed(view.tintColor, NULL)) view.tintColor = [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:1.0];
    scrubLayer(view.layer);

    if ([view isKindOfClass:[UISlider class]]) {
        UISlider *slider = (UISlider *)view;
        slider.minimumTrackTintColor = [UIColor colorWithRed:${HR_FLT} green:${HG_FLT} blue:${HB_FLT} alpha:1.0];
        slider.thumbTintColor = [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:1.0];
    }
    if ([view isKindOfClass:[UISwitch class]]) ((UISwitch *)view).onTintColor = [UIColor colorWithRed:${R_FLT} green:${G_FLT} blue:${B_FLT} alpha:1.0];

    if ([view isKindOfClass:[UIButton class]]) {
        NSString *bt = extractViewText(view);
        if (bt && [bt rangeOfString:@"More Apps" options:NSCaseInsensitiveSearch].location != NSNotFound) {
            view.hidden = YES; view.alpha = 0.0; view.userInteractionEnabled = NO; [view removeFromSuperview]; return;
        }
        if (bt && ([bt rangeOfString:@"Authenticator FAQ" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                   [bt rangeOfString:@"Menu &" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                   [bt rangeOfString:@"Follow iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                   [bt rangeOfString:@"on X" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                   [bt rangeOfString:@"Twitter" options:NSCaseInsensitiveSearch].location != NSNotFound)) {
            [(UIButton *)view setTitle:@"Telegram" forState:UIControlStateNormal];
        }
    }
    if ([view isKindOfClass:[UILabel class]] || [view isKindOfClass:[UITextView class]]) {
        if (isIOSGodsNoticeText(extractViewText(view))) {
            if ([view isKindOfClass:[UILabel class]]) { ((UILabel *)view).text = @""; ((UILabel *)view).attributedText = nil; }
            else { ((UITextView *)view).text = @""; ((UITextView *)view).attributedText = nil; }
            view.hidden = YES; view.alpha = 0.0; return;
        }
    }
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        NSString *txt = lbl.text ?: lbl.attributedText.string;
        if (txt) {
            NSCharacterSet *wsx = [NSCharacterSet whitespaceAndNewlineCharacterSet];
            NSString *flat = [[txt stringByTrimmingCharactersInSet:wsx] stringByReplacingOccurrencesOfString:@" " withString:@""];
            if ([flat caseInsensitiveCompare:@"AshteMod"] == NSOrderedSame || [flat caseInsensitiveCompare:@"AshteMobile"] == NSOrderedSame) {
                if (![lbl.text isEqualToString:kNewTitle]) lbl.text = kNewTitle;
            } else if ([txt rangeOfString:@"Authenticator FAQ" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"Menu &" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"Follow iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"on X" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"Twitter" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                lbl.text = @"Telegram";
                lbl.attributedText = nil;
            } else if ([txt rangeOfString:@"iGMenu Customizations" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"Check0ver" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"Checkover" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"iOSGods" options:NSCaseInsensitiveSearch].location != NSNotFound ||
                       [txt rangeOfString:@"Made for" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                lbl.text = kNewTitle;
                lbl.attributedText = nil;
            }
        }
    }
    if ([view isKindOfClass:[UILabel class]]) {
        NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
        NSString *tt = [((UILabel *)view).text stringByTrimmingCharactersInSet:ws];
        NSString *nt = [kNewTitle stringByTrimmingCharactersInSet:ws];
        if (tt.length > 0 && nt.length > 0 && [tt caseInsensitiveCompare:nt] == NSOrderedSame) {
            UIView *root = findMenuRoot(view);
            if (!root) root = view.superview.superview;
            if (root) {
                recolorBlueView(root);
                ashteSwapHeaderIcon(root, root, getCustomMenuIcon());
                if (kAshteModern) ashteModernize(root);
            }
        }
    }

    UIImage *customImg = getCustomMenuIcon();
    if (customImg && isFloatingModWidget(view)) {
        if ([view isKindOfClass:[UIImageView class]]) {
            UIImageView *iv = (UIImageView *)view;
            if (iv.image && iv.image != customImg) {
                iv.image = customImg;
                iv.contentMode = UIViewContentModeScaleAspectFit;
                iv.clipsToBounds = YES;
            }
        } else if ([view isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)view;
            UIImage *curImg = [btn imageForState:UIControlStateNormal];
            UIImage *curBg = [btn backgroundImageForState:UIControlStateNormal];
            if ((curImg && curImg != customImg) || (curBg && curBg != customImg)) {
                [btn setImage:customImg forState:UIControlStateNormal];
                [btn setBackgroundImage:nil forState:UIControlStateNormal];
                btn.imageView.contentMode = UIViewContentModeScaleAspectFit;
            }
        } else if (view.layer.contents != nil && view.subviews.count == 0) {
            id targetCG = (__bridge id)customImg.CGImage;
            if (view.layer.contents != targetCG) {
                view.layer.contents = targetCG;
                view.layer.contentsGravity = kCAGravityResizeAspect;
            }
        }
    }

    for (UIView *sub in [view.subviews copy]) scrubViewHierarchy(sub);
}

static NSArray<UIWindow *> *getAllWindows(void) {
    NSMutableSet *set = [NSMutableSet set];
    if (gKnownWindows) for (UIWindow *w in gKnownWindows) if (w) [set addObject:w];
    UIApplication *app = [UIApplication sharedApplication];
    if (app.windows) [set addObjectsFromArray:app.windows];
    if (app.keyWindow) [set addObject:app.keyWindow];
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]] && ((UIWindowScene *)scene).windows)
                [set addObjectsFromArray:((UIWindowScene *)scene).windows];
        }
    }
    return [set allObjects];
}

static void scheduleAutoTelegram(void) {
    static dispatch_once_t autoOnce;
    dispatch_once(&autoOnce, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kAutoTelegramDelay * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            openTelegramChannel();
        });
    });
}

__attribute__((constructor))
static void initAshteHook(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        gKnownWindows = [NSHashTable weakObjectsHashTable];
        {
            __block id autoToken = nil;
            autoToken = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                                           object:nil
                                                                            queue:[NSOperationQueue mainQueue]
                                                                       usingBlock:^(NSNotification * _Nonnull note) {
                if (autoToken) { [[NSNotificationCenter defaultCenter] removeObserver:autoToken]; autoToken = nil; }
                scheduleAutoTelegram();
            }];
        }
        Method mPres = class_getInstanceMethod([UIViewController class], @selector(presentViewController:animated:completion:));
        if (mPres) { orig_presentVC = (void *)method_getImplementation(mPres); method_setImplementation(mPres, (IMP)hooked_presentVC); }
        Method mDidApp = class_getInstanceMethod([UIViewController class], @selector(viewDidAppear:));
        if (mDidApp) { orig_viewDidAppear = (void *)method_getImplementation(mDidApp); method_setImplementation(mDidApp, (IMP)hooked_viewDidAppear); }
        Method mMoveWin = class_getInstanceMethod([UIView class], @selector(didMoveToWindow));
        if (mMoveWin) { orig_didMoveToWindow = (void *)method_getImplementation(mMoveWin); method_setImplementation(mMoveWin, (IMP)hooked_didMoveToWindow); }
        Method mSfCfg = class_getInstanceMethod([SFSafariViewController class], @selector(initWithURL:configuration:));
        if (mSfCfg) { orig_sfInitCfg = (void *)method_getImplementation(mSfCfg); method_setImplementation(mSfCfg, (IMP)hooked_sfInitCfg); }
        Method mSfRd = class_getInstanceMethod([SFSafariViewController class], @selector(initWithURL:entersReaderIfAvailable:));
        if (mSfRd) { orig_sfInitReader = (void *)method_getImplementation(mSfRd); method_setImplementation(mSfRd, (IMP)hooked_sfInitReader); }
        Method mOpenOpts = class_getInstanceMethod([UIApplication class], @selector(openURL:options:completionHandler:));
        if (mOpenOpts) { orig_openURL_opts = (void *)method_getImplementation(mOpenOpts); method_setImplementation(mOpenOpts, (IMP)hooked_openURL_opts); }
        Method mOpen = class_getInstanceMethod([UIApplication class], @selector(openURL:));
        if (mOpen) { orig_openURL = (void *)method_getImplementation(mOpen); method_setImplementation(mOpen, (IMP)hooked_openURL); }
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive) scheduleAutoTelegram();
            [NSTimer scheduledTimerWithTimeInterval:0.08 repeats:YES block:^(NSTimer * _Nonnull timer) {
                for (UIWindow *win in getAllWindows()) scrubViewHierarchy(win);
            }];
        });
    });
}
EOF

echo "== Compiling Universal iOS ARM64 Hook (libashte.dylib) with Embedded Logo"
SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos clang -arch arm64 -dynamiclib \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=12.0 \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -framework QuartzCore -framework WebKit -framework SafariServices \
  -install_name "@executable_path/Frameworks/libashte.dylib" \
  "$WORK/ashte_hook.m" -o "$WORK/libashte.dylib"

mkdir -p dylib_out
cp "$WORK/libashte.dylib" dylib_out/libashte.dylib

if [[ "${DYLIB_ONLY:-false}" == "true" ]]; then
  echo "== DYLIB_ONLY: uploading libashte.dylib to release $TO_TAG and stopping"
  gh release view "$TO_TAG" -R "$REPO" >/dev/null 2>&1 || \
    gh release create "$TO_TAG" -R "$REPO" -t "$TO_TAG" -n "Rebranded IPAs"
  gh release upload "$TO_TAG" dylib_out/libashte.dylib -R "$REPO" --clobber
  echo "Done. Download: https://github.com/$REPO/releases/download/$TO_TAG/libashte.dylib"
  exit 0
fi

gh release view "$TO_TAG" -R "$REPO" >/dev/null 2>&1 || \
  gh release create "$TO_TAG" -R "$REPO" -t "$TO_TAG" -n "Rebranded IPAs"

EXISTING="$WORK/existing.txt"
: > "$EXISTING"
if [[ "$SKIP_EXISTING" == "true" && "$GAME" == "all" ]]; then
  gh release view "$TO_TAG" -R "$REPO" --json assets -q '.assets[].name' >"$EXISTING" 2>/dev/null || true
fi

cat > "$WORK/make_source.py" <<'PYSRC'
import os, sys, json, re, plistlib, hashlib, difflib, datetime
import urllib.request, urllib.parse

WORK = os.environ["WORK"]
REPO = os.environ["REPO"]
TAG = os.environ["TO_TAG"]
BRANCH = os.environ.get("BRANCH", "main")
OUT_JSON = os.environ.get("SOURCE_FILE", "ashte.json")
RAW = "https://raw.githubusercontent.com/%s/%s" % (REPO, BRANCH)
REL = "https://github.com/%s/releases/download/%s" % (REPO, urllib.parse.quote(TAG))
UA = {"User-Agent": "Mozilla/5.0"}
NOW = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S+00:00")

DEFAULTS = {
    "name": "Ashtemobile",
    "subtitle": "A source for all of my apps & games",
    "description": "Welcome to my source! Here you'll find all of my apps.",
    "iconURL": "https://ashtemobile.site/logo.png",
    "website": "https://ashtemobile.site/",
    "patreonURL": "https://ashtemobile.site/Ashtemobile.json",
    "tintColor": "#ff007f",
    "featuredApps": [],
    "headerURL": "https://ashtemobile.site/logo.png",
}

def fetch(url, timeout=40):
    try:
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.read()
    except Exception as e:
        print("  fetch failed: %s (%s)" % (url, e))
        return None

def fetch_json(url):
    b = fetch(url)
    if not b:
        return None
    try:
        return json.loads(b.decode("utf-8"))
    except Exception:
        return None

def save(path, url):
    b = fetch(url)
    if not b:
        return False
    with open(path, "wb") as f:
        f.write(b)
    return True

def norm(s):
    return re.sub(r"[^a-z0-9]", "", (s or "").lower())

def appstore(bundle, name):
    j = fetch_json("https://itunes.apple.com/lookup?bundleId=%s&country=us&entity=software"
                   % urllib.parse.quote(bundle))
    if j and j.get("resultCount"):
        return j["results"][0]
    if name:
        j = fetch_json("https://itunes.apple.com/search?term=%s&country=us&entity=software&limit=5"
                       % urllib.parse.quote(name))
        best, score = None, 0.0
        for r in (j or {}).get("results", []):
            s = difflib.SequenceMatcher(None, norm(name), norm(r.get("trackName"))).ratio()
            if s > score:
                best, score = r, s
        if best and score >= 0.8:
            return best
    return None

def read_info_file(plist_path):
    try:
        with open(plist_path, "rb") as f:
            return plistlib.loads(f.read())
    except Exception as e:
        print("  cannot read Info.plist (%s)" % e)
    return {}

IMG_EXT = (".jpg", ".jpeg", ".png", ".webp")
IMG_RE = r"\.(?:jpe?g|png|webp)(?:$|[?#])"
PAGE_LINK = os.environ.get("PAGE_LINK", "").strip()

def store_by_id(app_id):
    j = fetch_json("https://itunes.apple.com/lookup?id=%s&country=us" % app_id)
    if j and j.get("resultCount"):
        return j["results"][0]
    return None

def meta(html, key):
    k = re.escape(key)
    for pat in (r'<meta[^>]+(?:property|name)=["\']%s["\'][^>]*content=["\']([^"\']+)["\']' % k,
                r'<meta[^>]+content=["\']([^"\']+)["\'][^>]*(?:property|name)=["\']%s["\']' % k):
        m = re.search(pat, html, re.I)
        if m:
            return m.group(1).strip()
    return None

def json_images(node, out):
    if isinstance(node, dict):
        for k, v in node.items():
            if k.lower() in ("image", "screenshot", "screenshots", "thumbnailurl"):
                for s in (v if isinstance(v, list) else [v]):
                    if isinstance(s, str):
                        out.append(s)
                    elif isinstance(s, dict) and isinstance(s.get("url"), str):
                        out.append(s["url"])
            else:
                json_images(v, out)
    elif isinstance(node, list):
        for v in node:
            json_images(v, out)

def scrape_page(url):
    res = {"store": None, "icon": None, "shots": []}
    appid = r"apps\.apple\.com/[^\s\"'<>]*?/id(\d+)"
    m = re.search(appid, url)
    if m:
        res["store"] = store_by_id(m.group(1))
        if res["store"]:
            return res
    b = fetch(url)
    if not b:
        return res
    html = b.decode("utf-8", "ignore")
    m = re.search(appid, html)
    if m:
        res["store"] = store_by_id(m.group(1))

    imgs = []
    ogimg = meta(html, "og:image") or meta(html, "twitter:image")
    for u in re.findall(r'<img[^>]+(?:src|data-src)=["\']([^"\']+)["\']', html, re.I):
        imgs.append(u)
    for blk in re.findall(r'<script[^>]+application/ld\+json[^>]*>(.*?)</script>', html, re.S | re.I):
        try:
            json_images(json.loads(blk), imgs)
        except Exception:
            pass
    seen, clean = set(), []
    for u in imgs:
        u = urllib.parse.urljoin(url, u.strip())
        if u in seen or not re.search(IMG_RE, u, re.I) or re.search(r"logo|favicon|avatar|sprite|banner", u, re.I):
            continue
        seen.add(u)
        clean.append(u)
    icons = [u for u in clean if re.search(r"icon", u, re.I)]
    res["shots"] = [u for u in clean if re.search(r"screen|shot", u, re.I)]
    if icons:
        res["icon"] = icons[0]
    elif ogimg and re.search(IMG_RE, urllib.parse.urljoin(url, ogimg), re.I) and not re.search(r"logo", ogimg, re.I):
        res["icon"] = urllib.parse.urljoin(url, ogimg)
    return res

def get_icon(url, slug):
    ext = os.path.splitext(urllib.parse.urlparse(url).path)[1].lower()
    if ext not in IMG_EXT:
        ext = ".jpg"
    rel = "img/%s%s" % (slug, ext)
    return rel if (os.path.isfile(rel) or save(rel, url)) else ""

def get_shots(urls, slug):
    out = []
    for i, u in enumerate(urls[:5], 1):
        ext = os.path.splitext(urllib.parse.urlparse(u).path)[1].lower()
        if ext not in IMG_EXT:
            ext = ".png"
        rel = "imgg/%s_screen_%d%s" % (slug, i, ext)
        if os.path.isfile(rel) or save(rel, u):
            out.append("%s/%s" % (RAW, rel))
    return out

SUFFIX = os.environ.get("NAME_SUFFIX", " - ashtemobile")
NEW_NAME = os.environ.get("NEW_NAME", "keep").strip()

def resolve_name(bundle, plist_name, page_link=""):
    if NEW_NAME and NEW_NAME.lower() not in ("keep", "my app"):
        return NEW_NAME, True
    store = None
    if page_link:
        store = scrape_page(page_link)["store"]
    if not store:
        store = appstore(bundle, plist_name)
    base = (store or {}).get("trackName") or plist_name or ""
    base = re.split(r"\s+[-–—]\s+", base)[0].strip() or (plist_name or "App")
    if not base.lower().endswith(SUFFIX.strip().lower()):
        base += SUFFIX
    return base, bool(store)

if len(sys.argv) >= 3 and sys.argv[1] == "--name":
    sys.stdout = sys.stderr
    try:
        with open(sys.argv[2], "rb") as f:
            pl = plistlib.load(f)
        nm, _ = resolve_name(pl.get("CFBundleIdentifier", ""),
                             pl.get("CFBundleDisplayName") or pl.get("CFBundleName") or "", PAGE_LINK)
        sys.__stdout__.write(nm + "\n")
    except Exception as e:
        print("name lookup failed: %s" % e)
    sys.exit(0)

os.makedirs("img", exist_ok=True)
os.makedirs("imgg", exist_ok=True)

data = {}
if os.path.isfile(OUT_JSON):
    try:
        with open(OUT_JSON, encoding="utf-8") as f:
            data = json.load(f)
    except Exception:
        data = {}
for k, v in DEFAULTS.items():
    data.setdefault(k, v)

apps = data.get("apps") or []
by_bundle = {a.get("bundleIdentifier"): a for a in apps if a.get("bundleIdentifier")}

sizes = {}
try:
    with open(os.path.join(WORK, "assets.json"), encoding="utf-8") as f:
        for a in json.load(f).get("assets", []):
            sizes[a["name"]] = a.get("size")
except Exception:
    pass

records = []
map_path = os.path.join(WORK, "map.tsv")
if os.path.isfile(map_path):
    with open(map_path, encoding="utf-8") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 3:
                records.append((parts[0], parts[1], parts[2]))

for fname, out, plist_copy in records:
    try:
        print("== JSON: %s" % out)
        info = read_info_file(plist_copy)
        bundle = info.get("CFBundleIdentifier")
        if not bundle:
            print("  no bundle id, skipped")
            continue

        size = sizes.get(out)
        if not size:
            print("  not found in release %s, skipped" % TAG)
            continue

        plist_name = info.get("CFBundleDisplayName") or info.get("CFBundleName") or out[:-4]
        version = str(info.get("CFBundleShortVersionString") or info.get("CFBundleVersion") or "1.0")
        build = info.get("CFBundleVersion")
        min_os = str(info.get("MinimumOSVersion") or "15.0")
        slug = re.sub(r"[^a-z0-9]", "", out[:-4].lower()) or hashlib.md5(bundle.encode()).hexdigest()[:8]
        dl = "%s/%s" % (REL, urllib.parse.quote(out))

        old = by_bundle.get(bundle) or {}

        icon_rel = old.get("icon") or ""
        if icon_rel and not os.path.isfile(icon_rel):
            icon_rel = ""
        shots = list(old.get("screenshotURLs") or [])
        desc = old.get("localizedDescription") or ""
        store = None

        if PAGE_LINK and len(records) == 1:
            page = scrape_page(PAGE_LINK)
            store = page["store"]
            if not icon_rel and page["icon"]:
                icon_rel = get_icon(page["icon"], slug)
            if not shots and page["shots"]:
                shots = get_shots(page["shots"], slug)

        if not (icon_rel and shots and desc):
            if not store:
                store = appstore(bundle, plist_name)
        if not icon_rel and store and store.get("artworkUrl512"):
            icon_rel = get_icon(store["artworkUrl512"], slug)
        if not shots and store:
            shots = get_shots(store.get("screenshotUrls") or store.get("ipadScreenshotUrls") or [], slug)

        genres = [g for g in ((store or {}).get("genres") or []) if g]
        if not desc and genres:
            desc = "Genre: " + ", ".join(genres)

        is_game = bool(store) and ("Games" in genres or store.get("primaryGenreName") == "Games")
        typ = old.get("type") or ("games" if is_game else "apps")

        date = NOW
        for v in old.get("versions") or []:
            if v.get("version") == version and v.get("date"):
                date = v["date"]

        icon_url = ("%s/%s" % (RAW, icon_rel)) if icon_rel else data["iconURL"]
        app_id = old.get("id") or (store or {}).get("trackId") or int(hashlib.md5(bundle.encode()).hexdigest()[:8], 16)

        display, found = resolve_name(bundle, plist_name, PAGE_LINK if len(records) == 1 else "")
        if not found and (old.get("name") or "").endswith(SUFFIX.strip()):
            display = old["name"]

        entry = {
            "id": app_id,
            "name": display,
            "version": version,
            "size": size,
            "icon": icon_rel,
            "badge": old.get("badge", ""),
            "type": typ,
            "install_url": dl,
            "download_url": dl,
            "bundleIdentifier": bundle,
            "marketplaceID": old.get("marketplaceID", ""),
            "developerName": old.get("developerName") or "AshteMobile",
            "subtitle": old.get("subtitle") or "Awesome App",
            "localizedDescription": desc,
            "iconURL": icon_url,
            "tintColor": old.get("tintColor") or "#04ecfc",
            "category": old.get("category") or typ,
            "screenshotURLs": shots,
            "screenshots": shots,
            "versions": [{
                "version": version,
                "date": date,
                "localizedDescription": None,
                "downloadURL": dl,
                "size": size,
                "buildVersion": build,
                "minOSVersion": min_os,
                "screenshots": shots,
            }],
        }
        by_bundle[bundle] = entry
    except Exception as e:
        import traceback
        traceback.print_exc()
        print("  !! skipped %s because of an error: %s" % (out, e))

data["apps"] = sorted(by_bundle.values(), key=lambda a: (a.get("name") or "").lower())
with open(OUT_JSON, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=4, ensure_ascii=False)
    f.write("\n")
print("== %s written: %d app(s)" % (OUT_JSON, len(data["apps"])))
PYSRC

mkdir -p "$WORK/plists"
MAP="$WORK/map.tsv"
: > "$MAP"

process_single_ipa() {
  local ipa="$1"
  local fname="$(basename "$ipa")"
  local idx="$2"

  echo "=========================================="
  echo "== Processing: $fname"
  local T="$WORK/tmp"
  rm -rf "$T"
  mkdir -p "$T"

  if ! unzip -q "$ipa" -d "$T"; then
    echo "  !! Failed to unzip $fname, skipping..."
    rm -f "$ipa"
    return 0
  fi

  local APP="$(ls -d "$T"/Payload/*.app 2>/dev/null | head -n1 || true)"
  if [[ -z "$APP" || ! -f "$APP/Info.plist" ]]; then
    echo "  !! Invalid IPA structure in $fname, skipping..."
    rm -rf "$T" "$ipa"
    return 0
  fi

  local CLEAN="$(python3 - "$APP/Info.plist" "$fname" "$NEW_NAME" <<'PY'
import plistlib, sys, re
path, fname, new_name = sys.argv[1:4]
n = ''
try:
    with open(path, 'rb') as f:
        d = plistlib.load(f)
    n = d.get('CFBundleDisplayName') or d.get('CFBundleName') or ''
except Exception:
    pass
if not n or new_name not in ('', 'keep', 'My App'):
    n = re.sub(r'\.ipa$', '', fname, flags=re.I)
    n = re.sub(r'^[0-9a-f]{32}_', '', n)
    n = re.sub(r'^ashte_', '', n)
    n = re.sub(r'\.signed$', '', n)
    n = re.sub(r'_\d+_com.*$', '', n)
n = re.sub(r'[^A-Za-z0-9._-]+', '_', n).strip('._') or 'app'
print(n + '.ipa')
PY
)"
  echo "== Output name: $CLEAN"

  if [[ "$SKIP_EXISTING" == "true" ]] && grep -Fxq "$CLEAN" "$EXISTING"; then
    echo "== Skipping (already in $TO_TAG): $CLEAN"
    cp "$APP/Info.plist" "$WORK/plists/${idx}.plist"
    printf '%s\t%s\t%s\n' "$fname" "$CLEAN" "$WORK/plists/${idx}.plist" >> "$MAP"
    rm -rf "$T" "$ipa"
    return 0
  fi

  local APPDISP="$(WORK="$WORK" REPO="$REPO" TO_TAG="$TO_TAG" NEW_NAME="$NEW_NAME" PAGE_LINK="${IPA_LINK:+$PAGE_LINK}" \
    python3 "$WORK/make_source.py" --name "$APP/Info.plist" 2>/dev/null || true)"
  if [[ -n "$APPDISP" ]]; then
    echo "== App name: $APPDISP"
    python3 - "$APP/Info.plist" "$APPDISP" <<'PY'
import plistlib, sys
path, name = sys.argv[1:3]
with open(path, 'rb') as f:
    raw = f.read()
is_bin = raw.startswith(b'bplist')
d = plistlib.loads(raw)
d['CFBundleDisplayName'] = name
d['CFBundleName'] = name
with open(path, 'wb') as f:
    plistlib.dump(d, f, fmt=plistlib.FMT_BINARY if is_bin else plistlib.FMT_XML)
PY
  fi

  cp "$APP/Info.plist" "$WORK/plists/${idx}.plist"

  python3 - "$APP" "$MENU_ICON" "$MENU_TITLE" <<'PY'
import sys, os, re, io, base64, struct, zlib
from PIL import Image

app, icon_path, title = sys.argv[1:4]
B64 = re.compile(rb'iVBORw0KGgo[A-Za-z0-9+/]{80,}={0,2}')
MACHO = (b'\xcf\xfa\xed\xfe', b'\xca\xfe\xba\xbe', b'\xbe\xba\xfe\xca')

def chunk(t, d):
    return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)

def png_size(blob):
    i = blob.find(b'IHDR')
    if i < 0 or len(blob) < i + 12:
        return None
    w, h = struct.unpack('>II', blob[i+4:i+12])
    return (w, h) if (16 <= w <= 700 and 16 <= h <= 700) else None

def looks_like_mascot(blob):
    try:
        im = Image.open(io.BytesIO(blob)).convert('RGBA')
    except Exception:
        return False
    colors = im.convert('RGB').getcolors(maxcolors=1 << 24) or []
    return len(colors) >= 12

def make_png(target, w, h):
    src = Image.open(icon_path).convert('RGBA')
    s = 1.0
    while True:
        nw, nh = max(16, int(w * s)), max(16, int(h * s))
        small = src.resize((nw, nh), Image.LANCZOS)
        for im in (small, small.quantize(colors=128, method=Image.FASTOCTREE)):
            buf = io.BytesIO()
            im.save(buf, 'PNG', optimize=True)
            b = buf.getvalue()
            if len(b) == target:
                return b
            if len(b) + 20 <= target:
                pad = target - len(b) - 20
                return b[:-12] + chunk(b'tEXt', b'Comment\x00' + b'x' * pad) + b[-12:]
        if nw <= 16:
            return None
        s *= 0.85

rep20 = title.encode('utf-8')[:20].ljust(20, b' ')

def same_len(old_str, new_title, enc):
    o = old_str.encode(enc)
    unit = 2 if enc == 'utf-16-le' else 1
    t = new_title.encode(enc)[:len(o)]
    t = t + (' '.encode(enc)) * ((len(o) - len(t)) // unit)
    return o, t

NAME_VARIANTS = ("Check0ver Team", "CHECK0VER TEAM", "Check0ver team", "Checkover Team")

for root, _, names in os.walk(app):
    for n in names:
        p = os.path.join(root, n)
        if os.path.islink(p) or not os.path.isfile(p):
            continue
        low = n.lower()
        if not (n.endswith(".dylib") or 'igamegod' in low or 'check0ver' in low or 'checkover' in low):
            continue
        with open(p, 'rb') as f:
            data = f.read()
        if data[:4] not in MACHO:
            continue
        new = bytearray(data)
        patched = 0
        for pat in (b"Made for iOSGods.com", b"made for iosgods.com"):
            if pat in new:
                new = bytearray(bytes(new).replace(pat, rep20))
                patched += 1
        for variant in NAME_VARIANTS:
            for enc in ('utf-8', 'utf-16-le'):
                o, r = same_len(variant, title, enc)
                if o in new:
                    new = bytearray(bytes(new).replace(o, r))
                    patched += 1
        for m in set(B64.findall(data)):
            try:
                orig = base64.b64decode(m)
            except Exception:
                continue
            wh = png_size(orig)
            if wh and looks_like_mascot(orig):
                png = make_png(len(orig), wh[0], wh[1])
                if png:
                    nb = base64.b64encode(png)
                    if len(nb) == len(m):
                        new = bytearray(bytes(new).replace(m, nb))
                        patched += 1
        pos = 0
        while True:
            s_idx = new.find(b'\x89PNG\r\n\x1a\n', pos)
            if s_idx < 0:
                break
            e_idx = new.find(b'IEND\xaeB`\x82', s_idx)
            if e_idx < 0:
                break
            e_idx += 8
            raw_png = bytes(new[s_idx:e_idx])
            wh = png_size(raw_png)
            if wh and looks_like_mascot(raw_png):
                rep_png = make_png(len(raw_png), wh[0], wh[1])
                if rep_png and len(rep_png) == len(raw_png):
                    new[s_idx:e_idx] = rep_png
                    patched += 1
            pos = e_idx
        if bytes(new) != data:
            with open(p, 'wb') as f:
                f.write(bytes(new))
            print(f"  Binary-patched {patched} item(s) in {os.path.relpath(p, app)}")
PY

  mkdir -p "$APP/Frameworks"
  cp "$WORK/libashte.dylib" "$APP/Frameworks/libashte.dylib"
  resize "$MENU_ICON" 120 120 "$APP/ashte_menu_icon.png"

  python3 - "$APP" <<'PY'
import os, sys, plistlib, lief

app = sys.argv[1]
with open(os.path.join(app, "Info.plist"), "rb") as f:
    main_exe = plistlib.load(f).get("CFBundleExecutable", "")

targets = []
for root, _, names in os.walk(app):
    for n in names:
        if n in ("libashte.dylib", "CydiaSubstrate.dylib", "libsubstitute.dylib"):
            continue
        if n.endswith(".dylib") or n == "iGameGod":
            targets.append(os.path.join(root, n))

main_path = os.path.join(app, main_exe)
if os.path.isfile(main_path) and main_path not in targets:
    targets.append(main_path)

for t in targets:
    rel = os.path.relpath(t, app)
    try:
        fat = lief.MachO.parse(t)
        if fat:
            for b in fat:
                if any(getattr(l, "name", "") == "@executable_path/Frameworks/libashte.dylib" for l in b.libraries):
                    continue
                b.add_library("@executable_path/Frameworks/libashte.dylib")
            fat.write(t)
            print(f"  Injected @executable_path/Frameworks/libashte.dylib -> {rel}")
    except Exception as e:
        print(f"  Skipped {rel}: {e}")
PY

  (cd "$T" && zip -qry "$WORK/out/$CLEAN" Payload)
  echo "== Uploading $CLEAN to $TO_TAG..."
  if gh release upload "$TO_TAG" "$WORK/out/$CLEAN" -R "$REPO" --clobber; then
    printf '%s\t%s\t%s\n' "$fname" "$CLEAN" "$WORK/plists/${idx}.plist" >> "$MAP"
    echo "== Uploaded & cleaned up: $CLEAN"
  else
    echo "  !! Upload failed for $CLEAN"
  fi

  rm -rf "$T" "$ipa" "$WORK/out/$CLEAN"
}

download_direct() {
  local url="$1"
  local hdr="$WORK/dl_headers.txt" tmp="$WORK/dl_file.bin"
  rm -f "$hdr" "$tmp"
  url="$(python3 - "$url" <<'PYN'
import sys, re
u = sys.argv[1].strip()
if 'dropbox.com' in u:
    if re.search(r'([?&])dl=0', u):
        u = re.sub(r'([?&])dl=0', r'\1dl=1', u)
    elif 'dl=1' not in u:
        u += ('&' if '?' in u else '?') + 'dl=1'
m = re.search(r'drive\.google\.com/file/d/([A-Za-z0-9_-]+)', u) or re.search(r'drive\.google\.com/.*[?&]id=([A-Za-z0-9_-]+)', u)
if m:
    u = 'https://drive.usercontent.google.com/download?id=%s&export=download&confirm=t' % m.group(1)
print(u)
PYN
)"
  echo "== Downloading: $url"
  curl -L --fail --retry 3 --connect-timeout 30 -A "Mozilla/5.0" -D "$hdr" -o "$tmp" "$url"
  local name
  name="$(python3 - "$hdr" "$url" <<'PYN'
import sys, re, urllib.parse as up
hdr, url = sys.argv[1], sys.argv[2]
name = ''
try:
    txt = open(hdr, encoding='latin-1').read()
    ms = re.findall(r"(?im)^content-disposition:.*$", txt)
    if ms:
        m = re.search(r"filename\*=(?:UTF-8'')?([^;\r\n]+)", ms[-1], re.I) or re.search(r'filename="?([^";\r\n]+)"?', ms[-1], re.I)
        if m:
            name = up.unquote(m.group(1).strip().strip('"'))
except Exception:
    pass
if not name:
    path = up.unquote(up.urlparse(url).path)
    name = path.rstrip('/').split('/')[-1]
name = re.sub(r'[^A-Za-z0-9._-]+', '_', name).strip('._') or 'app'
if not name.lower().endswith('.ipa'):
    name += '.ipa'
print(name)
PYN
)"
  if ! python3 - "$tmp" <<'PYN'
import sys, zipfile
try:
    z = zipfile.ZipFile(sys.argv[1])
    ok = any(n.startswith('Payload/') and n.endswith('.app/Info.plist') for n in z.namelist())
except Exception:
    ok = False
sys.exit(0 if ok else 1)
PYN
  then
    echo "ERROR: the link did not give a real IPA file."
    exit 1
  fi
  mv "$tmp" "$WORK/in/$name"
  process_single_ipa "$WORK/in/$name" "1"
}

if [[ -n "$DIRECT_URL" ]]; then
  download_direct "$DIRECT_URL"
elif [[ -n "$LINK_FILE" ]]; then
  if gh release download "$FROM_TAG" -R "${SRC_REPO:-$REPO}" -p "$LINK_FILE" -D "$WORK/in"; then
    process_single_ipa "$WORK/in/$LINK_FILE" "1"
  else
    download_direct "$IPA_LINK"
  fi
else
  echo "== Fetching asset list from $FROM_TAG..."
  mapfile -t ASSETS < <(gh release view "$FROM_TAG" -R "${SRC_REPO:-$REPO}" --json assets -q '.assets[].name' | grep -i '\.ipa$' || true)
  IDX=0
  for asset in "${ASSETS[@]}"; do
    IDX=$((IDX + 1))
    if [[ "$GAME" != "all" && "$asset" != *"$GAME"* ]]; then
      continue
    fi
    if [[ "$SKIP_EXISTING" == "true" ]] && grep -Fxq "$asset" "$EXISTING"; then
      echo "== Skipping download (already in $TO_TAG): $asset"
      continue
    fi
    echo "== Downloading [$IDX/${#ASSETS[@]}]: $asset"
    if gh release download "$FROM_TAG" -R "${SRC_REPO:-$REPO}" -p "$asset" -D "$WORK/in"; then
      process_single_ipa "$WORK/in/$asset" "$IDX"
    else
      echo "  !! Failed to download $asset, skipping..."
    fi
  done
fi

gh release view "$TO_TAG" -R "$REPO" --json assets > "$WORK/assets.json" 2>/dev/null \
  || echo '{"assets":[]}' > "$WORK/assets.json"

echo "== Building ashte.json"
WORK="$WORK" REPO="$REPO" TO_TAG="$TO_TAG" BRANCH="${BRANCH:-main}" PAGE_LINK="${IPA_LINK:+$PAGE_LINK}" NEW_NAME="$NEW_NAME" SOURCE_FILE="${SOURCE_FILE:-ashte.json}" \
  python3 "$WORK/make_source.py" || echo "WARNING: ashte.json step failed"

rm -rf "$WORK"
echo "Done."
