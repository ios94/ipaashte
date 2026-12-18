#import <UIKit/UIKit.h>

static NSString *const kAshteTitle = @"AshteMobile";
static NSString *const kAshteColorHex = @"1E64E8";
static const NSInteger kAshteBadgeTag = 949494;
static NSString *const kAshteEmbeddedLogoB64 = @"";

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
    if (kAshteEmbeddedLogoB64.length > 32) {
        NSData *data = [[NSData alloc] initWithBase64EncodedString:kAshteEmbeddedLogoB64
                                                         options:NSDataBase64DecodingIgnoreUnknownCharacters];
        if (data.length > 0) {
            UIImage *img = [UIImage imageWithData:data];
            if (img) return img;
        }
    }

    NSBundle *mainBundle = [NSBundle mainBundle];
    NSArray<NSString *> *names = @[@"menu_icon", @"AshteLogo", @"logo"];
    for (NSString *name in names) {
        NSString *p = [mainBundle pathForResource:name ofType:@"png"];
        if (p) {
            UIImage *img = [UIImage imageWithContentsOfFile:p];
            if (img) return img;
        }
    }
    return nil;
}

static BOOL AshteMatchesOldBrand(NSString *txt) {
    if (!txt.length) return NO;
    NSString *norm = [[txt lowercaseString] stringByReplacingOccurrencesOfString:@"0" withString:@"o"];
    return [norm containsString:@"checkover"];
}

static void AshtePatchViewHierarchy(UIView *root) {
    if (!root || root.hidden || root.alpha < 0.05) return;

    for (UIView *sub in root.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) {
            UILabel *lbl = (UILabel *)sub;
            if (AshteMatchesOldBrand(lbl.text)) {
                lbl.text = kAshteTitle;
                lbl.textColor = UIColor.whiteColor;
            }
        } else if ([sub isKindOfClass:[UIButton class]]) {
            UIButton *btn = (UIButton *)sub;
            NSString *t = [btn titleForState:UIControlStateNormal];
            if (AshteMatchesOldBrand(t)) {
                [btn setTitle:kAshteTitle forState:UIControlStateNormal];
            }
        }
        AshtePatchViewHierarchy(sub);
    }
}

static void AshteEnsureBadgeOnWindow(UIWindow *win, UIImage *logo) {
    if (!win) return;
    AshtePatchViewHierarchy(win);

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

    CGFloat textX = 12.0;
    if (logo) {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(5, 5, 26, 26)];
        iv.image = logo;
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.layer.cornerRadius = 13.0;
        iv.layer.masksToBounds = YES;
        [badge addSubview:iv];
        textX = 37.0;
    }

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(textX, 0, badge.bounds.size.width - textX - 8, 36)];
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
            UIImage *logo = AshteLoadLogo();
            for (UIWindow *win in AshteAllWindows()) {
                AshteEnsureBadgeOnWindow(win, logo);
            }
        } @catch (__unused NSException *e) {
        }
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
