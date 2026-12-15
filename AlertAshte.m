#import <UIKit/UIKit.h>

@interface AshteAlert : NSObject
@end

@implementation AshteAlert

+ (void)load {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self showAshtePopup];
    });
}

+ (UIWindow *)findActiveWindow {
    UIApplication *app = [UIApplication sharedApplication];
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in app.connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (w.isKeyWindow && w.rootViewController) return w;
                }
                for (UIWindow *w in ws.windows) {
                    if (!w.hidden && w.rootViewController) return w;
                }
            }
        }
    }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (app.keyWindow && app.keyWindow.rootViewController) return app.keyWindow;
    for (UIWindow *w in app.windows) {
        if (!w.hidden && w.rootViewController) return w;
    }
#pragma clang diagnostic pop
    return nil;
}

+ (void)showAshtePopup {
    UIWindow *keyWindow = [self findActiveWindow];
    if (!keyWindow || !keyWindow.rootViewController) {
        // ئەگەر هێشتا شاشەی یارییەکە نەکرابووەوە، دوای ٢ چرکەی تر هەوڵ دەداتەوە
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self showAshtePopup];
        });
        return;
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"\n\n\nAshteMobile"
                                                                   message:@"سوپاس بۆ بەکارهێنانی ستۆری ئاشتی مۆبایل\nبۆ بینینی یاری و بەرنامەی زیاتر سەردانی چەناڵەکەمان بکە"
                                                            preferredStyle:UIAlertControllerStyleAlert];

    UIImageView *logoView = [[UIImageView alloc] initWithFrame:CGRectMake(105, 14, 60, 60)];
    logoView.layer.cornerRadius = 15;
    logoView.clipsToBounds = YES;
    logoView.contentMode = UIViewContentModeScaleAspectFill;
    [alert.view addSubview:logoView];

    UIImage *localLogo = [UIImage imageNamed:@"ashte_logo.png"];
    if (!localLogo) {
        NSString *path = [[NSBundle mainBundle] pathForResource:@"ashte_logo" ofType:@"png"];
        if (path) localLogo = [UIImage imageWithContentsOfFile:path];
    }

    if (localLogo) {
        logoView.image = localLogo;
    } else {
        // داگرتنی لۆگۆ لە باکگراوند بۆ ئەوەی یارییەکە نەبەستێت
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            NSURL *url = [NSURL URLWithString:@"https://ashtemobile.site/logo.png"];
            NSData *data = [NSData dataWithContentsOfURL:url];
            if (data) {
                UIImage *img = [UIImage imageWithData:data];
                if (img) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        logoView.image = img;
                    });
                }
            }
        });
    }

    UIAlertAction *tgAction = [UIAlertAction actionWithTitle:@"تەلەگرام (@ashtemobile)"
                                                       style:UIAlertActionStyleDefault
                                                     handler:^(UIAlertAction * _Nonnull action) {
        NSURL *tgURL = [NSURL URLWithString:@"https://t.me/ashtemobile"];
        [[UIApplication sharedApplication] openURL:tgURL options:@{} completionHandler:nil];
    }];

    UIAlertAction *closeAction = [UIAlertAction actionWithTitle:@"داخستن"
                                                          style:UIAlertActionStyleCancel
                                                        handler:nil];

    [alert addAction:tgAction];
    [alert addAction:closeAction];

    UIViewController *topVC = keyWindow.rootViewController;
    while (topVC.presentedViewController) {
        topVC = topVC.presentedViewController;
    }
    [topVC presentViewController:alert animated:YES completion:nil];
}

@end
