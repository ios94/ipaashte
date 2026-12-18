#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static NSString *const kAshteTitle = @"AshteMobile";
static NSString *const kAshteColorHex = @"1E64E8";
static const NSInteger kAshteBadgeTag = 949494;

static UIColor *AshteColorFromHex(NSString *hex) {
    NSString *clean = [[hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] uppercaseString];
    if ([clean hasPrefix:@"#"]) {
        clean = [clean substringFromIndex:1];
    }
    unsigned int rgb = 0;
    if (clean.length == 6 && [[NSScanner scannerWithString:clean] scanHexInt:&rgb]) {
        return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                               green:((rgb >> 8) & 0xFF) / 255.0
                                blue:(rgb & 0xFF) / 255.0
                               alpha:0.95];
    }
    return [UIColor colorWithRed:0.12 green:0.39 blue:0.91 alpha:0.95];
}

static UIWindow *AshteActiveWindow(void) {
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (w.isKeyWindow && !w.hidden) return w;
                }
                return ws.windows.firstObject;
            }
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return UIApplication.sharedApplication.keyWindow;
#pragma clang diagnostic pop
}

static UIImage *AshteLoadLogo(void) {
    NSArray<NSString *> *names = @[@"AshteLogo", @"menu_icon", @"logo"];
    for (NSString *name in names) {
        NSString *path = [[NSBundle mainBundle] pathForResource:name ofType:@"png"];
        if (path) {
            UIImage *img = [UIImage imageWithContentsOfFile:path];
            if (img) return img;
        }
    }
    return nil;
}

static void AshtePatchViewHierarchy(UIView *root) {
    if (!root || root.hidden || root.alpha < 0.05) return;

    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *lbl = (UILabel *)sub;
            NSString *txt = lbl.text ?: @"";
            if ([txt containsString:@"CHECKOVER"]) {
                lbl.text = kAshteTitle;
                lbl.textColor = UIColor.whiteColor;
            }
        }
        AshtePatchViewHierarchy(sub);
    }
}

static void AshteEnsureBadgeOnWindow(UIWindow *win) {
    if (!win) return;

    AshtePatchViewHierarchy(win);

    UIView *existing = [win viewWithTag:kAshteBadgeTag];
    if (existing) {
        [win bringSubviewToFront:existing];
        return;
    }

    UIView *badge = [[UIView alloc] initWithFrame:CGRectMake(14, 54, 152, 34)];
    badge.tag = kAshteBadgeTag;
    badge.backgroundColor = AshteColorFromHex(kAshteColorHex);
    badge.layer.cornerRadius = 17.0;
    badge.layer.masksToBounds = YES;
    badge.userInteractionEnabled = NO;

    UIImage *logo = AshteLoadLogo();
    CGFloat textX = 10.0;

    if (logo) {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(5, 5, 24, 24)];
        iv.image = logo;
        iv.contentMode = UIViewContentModeScaleAspectFit;
        iv.layer.cornerRadius = 12.0;
        iv.layer.masksToBounds = YES;
        [badge addSubview:iv];
        textX = 35.0;
    }

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(textX, 0, badge.bounds.size.width - textX - 8, 34)];
    title.text = kAshteTitle;
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont boldSystemFontOfSize:13.0];
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.75;
    [badge addSubview:title];

    [win addSubview:badge];
}

static void AshteTick(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            UIWindow *win = AshteActiveWindow();
            AshteEnsureBadgeOnWindow(win);
        } @catch (__unused NSException *e) {
        }
    });
}

__attribute__((constructor))
static void AshteInit(void) {
    AshteTick();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ AshteTick(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ AshteTick(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ AshteTick(); });
}
