#import <UIKit/UIKit.h>

@interface AshteAlert : NSObject
@end

@implementation AshteAlert

+ (void)load {
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                      object:nil
                                                       queue:[NSOperationQueue mainQueue]
                                                  usingBlock:^(NSNotification * _Nonnull note) {
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self showAshtePopup];
            });
        });
    }];
}

+ (void)showAshtePopup {
    UIWindow *win = nil;
    if (@available(iOS 13.0, *)) {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
                UIWindowScene *ws = (UIWindowScene *)scene;
                for (UIWindow *w in ws.windows) {
                    if (!w.hidden && w.rootViewController) { win = w; break; }
                }
            }
        }
    }
    if (!win) {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (!w.hidden && w.rootViewController) { win = w; break; }
        }
    }
    if (!win) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"\n\n\nAshteMobile"
                                                                   message:@"سوپاس بۆ بەکارهێنانی ستۆری ئاشتی مۆبایل\nبۆ بینینی یاری و بەرنامەی زیاتر سەردانی چەناڵەکەمان بکە"
                                                            preferredStyle:UIAlertControllerStyleAlert];

    UIImageView *logoView = [[UIImageView alloc] initWithFrame:CGRectMake(105, 14, 60, 60)];
    logoView.layer.cornerRadius = 15;
    logoView.clipsToBounds = YES;
    logoView.contentMode = UIViewContentModeScaleAspectFill;

    NSString *path = [[NSBundle mainBundle] pathForResource:@"ashte_logo" ofType:@"png"];
    if (path) {
        logoView.image = [UIImage imageWithContentsOfFile:path];
    }
    [alert.view addSubview:logoView];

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

    UIViewController *topVC = win.rootViewController;
    while (topVC.presentedViewController) {
        topVC = topVC.presentedViewController;
    }
    [topVC presentViewController:alert animated:YES completion:nil];
}

@end
