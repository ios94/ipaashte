#import <UIKit/UIKit.h>

@interface AshteAlert : NSObject
@end

@implementation AshteAlert

+ (void)load {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self showAshtePopup];
    });
}

+ (void)showAshtePopup {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            UIWindowScene *windowScene = (UIWindowScene *)scene;
            for (UIWindow *w in windowScene.windows) {
                if (w.isKeyWindow) { keyWindow = w; break; }
            }
        }
    }
    if (!keyWindow || !keyWindow.rootViewController) return;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"\n\nAshteMobile"
                                                                   message:@"سوپاس بۆ بەکارهێنانی ستۆری ئاشتی مۆبایل\nبۆ بینینی یاری و بەرنامەی زیاتر سەردانی چەناڵەکەمان بکە"
                                                            preferredStyle:UIAlertControllerStyleAlert];

    // دانانی لۆگۆی خۆت (دەتوانیت لینکی وێنەکەت بگۆڕیت یان فایلی logo.png بخەیتە ناو بەرنامەکە)
    UIImageView *logoView = [[UIImageView alloc] initWithFrame:CGRectMake(105, 12, 60, 60)];
    logoView.layer.cornerRadius = 15;
    logoView.clipsToBounds = YES;
    logoView.contentMode = UIViewContentModeScaleAspectFill;
    
    UIImage *localLogo = [UIImage imageNamed:@"ashte_logo.png"];
    if (localLogo) {
        logoView.image = localLogo;
    } else {
        // ئەگەر وێنەی ناوخۆیی نەبوو، لە ماڵپەڕەکەتەوە دەیخوێنێتەوە
        NSURL *url = [NSURL URLWithString:@"https://ashtemobile.site/logo.png"];
        NSData *data = [NSData dataWithContentsOfURL:url];
        if (data) logoView.image = [UIImage imageWithData:data];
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

    UIViewController *topVC = keyWindow.rootViewController;
    while (topVC.presentedViewController) {
        topVC = topVC.presentedViewController;
    }
    [topVC presentViewController:alert animated:YES completion:nil];
}

@end
