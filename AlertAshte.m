#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// گۆڕینی وێنە بچووکەکەی ناو مینیوەکە (لۆگۆی Check0ver) بۆ لۆگۆی menu_icon.png ـی خۆت
static void replaceMenuLogo(UIView *view) {
    for (UIView *subview in view.subviews) {
        if ([subview isKindOfClass:[UIImageView class]]) {
            UIImageView *imgView = (UIImageView *)subview;
            // پشکنین بۆ ئەو لۆگۆ بچووکەی سەرەوەی مینیوەکە
            if (imgView.frame.size.width > 15 && imgView.frame.size.width < 65 &&
                imgView.frame.size.height > 15 && imgView.frame.size.height < 65) {
                UIImage *myLogo = [UIImage imageNamed:@"menu_icon.png"];
                if (myLogo) {
                    imgView.image = myLogo;
                    imgView.layer.cornerRadius = 8.0;
                    imgView.clipsToBounds = YES;
                }
            }
        }
        replaceMenuLogo(subview);
    }
}

__attribute__((constructor))
static void initializeAshteAlert(void) {
    // دواخستن بۆ ٣.٥ چرکە تا لەگەڵ Julb.dylib تێکنەچێت و یارییەکە کرەش نەکات
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIWindow *keyWindow = nil;
        for (UIWindow *window in [UIApplication sharedApplication].windows) {
            if (window.isKeyWindow) {
                keyWindow = window;
                break;
            }
        }
        if (!keyWindow) keyWindow = [UIApplication sharedApplication].windows.firstObject;
        UIViewController *rootVC = keyWindow.rootViewController;
        while (rootVC.presentedViewController) {
            rootVC = rootVC.presentedViewController;
        }
        if (!rootVC) return;

        // دروستکردنی پەنجەرەی جوانی AshteMobile لە جێگای Check0ver Team
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"\n\n\nAshteMobile"
                                                                       message:@"Telegram: @ashtemobile\nWebsite: ashtemobile.site"
                                                                preferredStyle:UIAlertControllerStyleAlert];

        // دانانی لۆگۆی menu_icon.png لە سەرەوەی پەنجەرەکە
        UIImage *logo = [UIImage imageNamed:@"menu_icon.png"];
        if (logo) {
            UIImageView *imageView = [[UIImageView alloc] initWithFrame:CGRectMake(105, 15, 60, 60)];
            imageView.image = logo;
            imageView.contentMode = UIViewContentModeScaleAspectFill;
            imageView.layer.cornerRadius = 14.0;
            imageView.clipsToBounds = YES;
            [alert.view addSubview:imageView];
        }

        UIAlertAction *tgAction = [UIAlertAction actionWithTitle:@"Telegram (@ashtemobile)"
                                                           style:UIAlertActionStyleDefault
                                                         handler:^(UIAlertAction *action) {
            NSURL *url = [NSURL URLWithString:@"https://t.me/ashtemobile"];
            [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        }];

        UIAlertAction *closeAction = [UIAlertAction actionWithTitle:@"داخستن / Close"
                                                              style:UIAlertActionStyleCancel
                                                            handler:nil];

        [alert addAction:tgAction];
        [alert addAction:closeAction];
        [rootVC presentViewController:alert animated:YES completion:nil];

        // هەموو ٢ چرکە جارێک پشکنین دەکات تا لۆگۆکەی ناو مینیوەکەش بگۆڕێت بۆ لۆگۆی تۆ
        [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
            for (UIWindow *win in [UIApplication sharedApplication].windows) {
                replaceMenuLogo(win);
            }
        }];
    });
}
