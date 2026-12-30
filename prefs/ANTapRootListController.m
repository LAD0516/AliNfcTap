#import <Preferences/PSListController.h>
#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>

// AliNfcTap 0.1.5 设置页（自绘原生风格）
static NSString *const kDomain = @"com.gna1j.alincftap";
static const double kCDMin = 5.0, kCDMax = 30.0, kCDDef = 8.0;

static double anClamp(double v, double lo, double hi) {
    if (!isfinite(v)) return lo;
    return v < lo ? lo : (v > hi ? hi : v);
}
static id anPref(NSString *key) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    CFPropertyListRef v = CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain);
    return v ? (__bridge_transfer id)v : nil;
}
static void anSetPref(NSString *key, id value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.gna1j.alincftap.prefsChanged"), NULL, NULL, true);
}
static BOOL anBool(NSString *key, BOOL def) {
    id v = anPref(key);
    return v ? [v boolValue] : def;
}
static double anCDGet(void) {
    id v = anPref(@"cooldown");
    return round(anClamp(v ? [v doubleValue] : kCDDef, kCDMin, kCDMax));
}
static void anCDSet(double c) { anSetPref(@"cooldown", @(round(anClamp(c, kCDMin, kCDMax)))); }

static CGFloat anTopInset(UIViewController *vc) {
    UINavigationBar *bar = vc.navigationController.navigationBar;
    if (bar && bar.superview && !bar.hidden) {
        CGFloat y = CGRectGetMaxY([vc.view convertRect:bar.frame fromView:bar.superview]);
        if (y > 0) return y;
    }
    CGFloat top = vc.view.safeAreaInsets.top;
    return top > 0 ? top : MAX(64.0f, [UIApplication sharedApplication].statusBarFrame.size.height + 44.0f);
}

@interface ANRootListController : PSListController {
    UIScrollView *_scroll;
    UISlider *_slider;
    UILabel *_valueLabel;
}
@end

@implementation ANRootListController

- (NSArray *)specifiers { return @[]; }
- (void)reloadSpecifiers { }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"AliNfcTap";
    UIView *v = self.view;
    if ([v isKindOfClass:[UIScrollView class]]) {
        UIView *c = [[UIView alloc] initWithFrame:v.frame];
        c.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        c.backgroundColor = [UIColor systemGroupedBackgroundColor];
        v.hidden = YES;
        v.userInteractionEnabled = NO;
        [c addSubview:v];
        self.view = (UITableView *)c;
    }
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self buildUI];
}

- (CGRect)contentFrame {
    CGRect b = self.view.bounds;
    CGFloat top = anTopInset(self);
    if (b.size.height > top) { b.origin.y = top; b.size.height -= top; }
    return b;
}

- (UIScrollView *)contentScrollView { return _scroll; }

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!_scroll) return;
    CGRect b = [self contentFrame];
    _scroll.frame = b;
    CGFloat w = b.size.width - 40.0f;
    for (UIView *v in _scroll.subviews) {
        if (v.tag == 9001) {
            CGRect f = v.frame;
            f.origin.x = 20.0f;
            f.size.width = w;
            v.frame = f;
        }
    }
    _scroll.contentSize = CGSizeMake(b.size.width, _scroll.contentSize.height);
}

- (void)buildUI {
    if (_scroll) { [_scroll removeFromSuperview]; _scroll = nil; }
    _slider = nil;
    _valueLabel = nil;

    CGRect b = [self contentFrame];
    if (b.size.width <= 0) b = [UIScreen mainScreen].bounds;
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    UIScrollView *sv = [[UIScrollView alloc] initWithFrame:b];
    sv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    sv.alwaysBounceVertical = YES;
    sv.backgroundColor = [UIColor systemGroupedBackgroundColor];
    [self.view addSubview:sv];
    _scroll = sv;

    __block CGFloat y = 8.0f;
    CGFloat W = b.size.width, w = W - 40.0f;
    CGFloat sep = 1.0f / MAX(2.0f, [UIScreen mainScreen].scale);

    UILabel *(^label)(NSString *, UIFont *, UIColor *, CGRect) = ^UILabel *(NSString *text, UIFont *font, UIColor *color, CGRect frame) {
        UILabel *l = [[UILabel alloc] initWithFrame:frame];
        l.text = text;
        l.font = font;
        l.textColor = color;
        [sv addSubview:l];
        return l;
    };

    void (^header)(NSString *) = ^(NSString *title) {
        y += 18.0f;
        label(title, [UIFont systemFontOfSize:12.0f], [UIColor secondaryLabelColor], CGRectMake(32.0f, y, W - 64.0f, 16.0f));
        y += 18.0f;
    };
    void (^footer)(NSString *) = ^(NSString *text) {
        y += 8.0f;
        UILabel *l = label(text, [UIFont systemFontOfSize:12.0f], [UIColor secondaryLabelColor], CGRectMake(32.0f, y, W - 64.0f, 10.0f));
        l.numberOfLines = 0;
        [l sizeToFit];
        CGRect f = l.frame;
        f.origin.x = 32.0f;
        f.size.width = W - 64.0f;
        l.frame = f;
        y += f.size.height + 8.0f;
    };
    void (^card)(NSArray *) = ^(NSArray *rows) {
        CGFloat h = 0.0f;
        for (UIView *r in rows) h += r.bounds.size.height;
        UIView *c = [[UIView alloc] initWithFrame:CGRectMake(20.0f, y, w, h)];
        c.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        c.layer.cornerRadius = 10.0f;
        c.layer.masksToBounds = YES;
        c.tag = 9001;
        CGFloat cy = 0.0f;
        for (NSUInteger i = 0; i < rows.count; i++) {
            UIView *r = rows[i];
            CGRect f = r.frame;
            f.origin = CGPointMake(0, cy);
            f.size.width = w;
            r.frame = f;
            [c addSubview:r];
            if (i + 1 < rows.count) {
                UIView *s = [[UIView alloc] initWithFrame:CGRectMake(16.0f, cy + f.size.height - sep, w - 16.0f, sep)];
                s.backgroundColor = [UIColor separatorColor];
                [c addSubview:s];
            }
            cy += f.size.height;
        }
        [sv addSubview:c];
        y += h;
    };

    UIView *(^rowSwitch)(NSString *, NSString *, BOOL) = ^UIView *(NSString *title, NSString *key, BOOL def) {
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 44.0f)];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16.0f, 0, w - 110.0f, 44.0f)];
        l.text = title;
        l.font = [UIFont systemFontOfSize:15.0f];
        l.textColor = [UIColor labelColor];
        [r addSubview:l];
        UISwitch *sw = [[UISwitch alloc] init];
        CGRect f = sw.frame;
        f.origin = CGPointMake(w - f.size.width - 16.0f, (44.0f - f.size.height) / 2.0f);
        sw.frame = f;
        sw.on = anBool(key, def);
        objc_setAssociatedObject(sw, "ankey", key, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [sw addTarget:self action:@selector(switchChanged:) forControlEvents:UIControlEventValueChanged];
        [r addSubview:sw];
        return r;
    };

    UIView *(^rowCooldown)(void) = ^UIView *{
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 44.0f)];
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(16.0f, 0, 80.0f, 44.0f)];
        l.text = @"冷却时间";
        l.font = [UIFont systemFontOfSize:15.0f];
        l.textColor = [UIColor labelColor];
        [r addSubview:l];

        CGFloat vw = 62.0f, vx = w - 16.0f - vw;
        UISlider *sl = [[UISlider alloc] init];
        sl.minimumValue = (float)kCDMin;
        sl.maximumValue = (float)kCDMax;
        sl.value = (float)anCDGet();
        sl.frame = CGRectMake(100.0f, 7.0f, MAX(60.0f, vx - 6.0f - 100.0f), 30.0f);
        [sl addTarget:self action:@selector(cooldownChanged:) forControlEvents:UIControlEventValueChanged];
        [sl addTarget:self action:@selector(cooldownCommitted:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
        [r addSubview:sl];
        _slider = sl;

        UILabel *val = [[UILabel alloc] initWithFrame:CGRectMake(vx, 0, vw, 44.0f)];
        val.font = [UIFont systemFontOfSize:14.0f];
        val.textColor = [UIColor secondaryLabelColor];
        val.textAlignment = NSTextAlignmentRight;
        val.text = [NSString stringWithFormat:@"%.0f 秒", anCDGet()];
        [r addSubview:val];
        _valueLabel = val;

        UIButton *tap = [UIButton buttonWithType:UIButtonTypeCustom];
        tap.frame = CGRectMake(vx - 8.0f, 0, w - vx + 8.0f, 44.0f);
        [tap addTarget:self action:@selector(cooldownTapInput) forControlEvents:UIControlEventTouchUpInside];
        [r addSubview:tap];
        return r;
    };

    UIView *(^rowAction)(NSString *, SEL) = ^UIView *(NSString *title, SEL act) {
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 44.0f)];
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
        btn.frame = CGRectMake(16.0f, 0, w - 16.0f, 44.0f);
        btn.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        btn.titleLabel.font = [UIFont systemFontOfSize:15.0f];
        [btn setTitle:title forState:UIControlStateNormal];
        [btn addTarget:self action:act forControlEvents:UIControlEventTouchUpInside];
        [r addSubview:btn];
        return r;
    };

    UIView *(^rowLink)(NSString *, NSString *, NSString *) = ^UIView *(NSString *title, NSString *icon, NSString *url) {
        UIView *r = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 44.0f)];
        NSBundle *bundle = [NSBundle bundleForClass:[self class]];
        UIImageView *av = [[UIImageView alloc] initWithImage:[UIImage imageNamed:icon inBundle:bundle compatibleWithTraitCollection:nil]];
        av.frame = CGRectMake(16.0f, 7.0f, 30.0f, 30.0f);
        av.contentMode = UIViewContentModeScaleAspectFill;
        av.clipsToBounds = YES;
        av.layer.cornerRadius = 15.0f;
        av.layer.masksToBounds = YES;
        [r addSubview:av];

        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(58.0f, 0, w - 58.0f - 52.0f, 44.0f)];
        l.text = title;
        l.font = [UIFont systemFontOfSize:15.0f weight:UIFontWeightMedium];
        l.textColor = [UIColor systemBlueColor];
        l.adjustsFontSizeToFitWidth = YES;
        l.minimumScaleFactor = 0.78f;
        [r addSubview:l];

        UIImage *safari = [UIImage systemImageNamed:@"safari"];
        if (safari) {
            UIImageView *si = [[UIImageView alloc] initWithImage:safari];
            si.tintColor = [UIColor secondaryLabelColor];
            si.frame = CGRectMake(w - 38.0f, 12.0f, 20.0f, 20.0f);
            [r addSubview:si];
        }
        UIButton *tap = [UIButton buttonWithType:UIButtonTypeCustom];
        tap.frame = r.bounds;
        objc_setAssociatedObject(tap, "anurl", url, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [tap addTarget:self action:@selector(openLinkButton:) forControlEvents:UIControlEventTouchUpInside];
        [r addSubview:tap];
        return r;
    };

    header(@"碰一碰自动打开");
    card(@[rowSwitch(@"启用自动打开", @"enabled", YES)]);
    footer(@"关闭后碰一碰不再自动打开支付宝。");

    header(@"重复触发冷却");
    card(@[rowCooldown()]);
    footer(@"同一张卡片在此时间内被重复识别不会再次打开；点右侧数字可手动输入（5～30 秒）。");

    header(@"日志");
    card(@[rowSwitch(@"记录诊断日志", @"logEnabled", NO),
           rowAction(@"在 Filza 中查看日志", @selector(openLogInFilza)),
           rowAction(@"删除日志", @selector(confirmDeleteLog))]);
    footer(@"记录触发过程到 /var/mobile/Documents/AliNfcTap.log（300KB 自动清空）。");

    header(@"关于");
    card(@[rowLink(@"源代码", @"GitHub", @"https://github.com/LAD0516/AliNfcTap"),
           rowLink(@"GnA1J源", @"GnA1J", @"https://LAD0516.github.io/repo/")]);
    footer(@"AliNfcTap v0.1.8 @GnA1J");

    sv.contentSize = CGSizeMake(W, y + 24.0f);
}

#pragma mark - 交互

- (void)switchChanged:(UISwitch *)sw {
    NSString *key = objc_getAssociatedObject(sw, "ankey");
    if (key.length) anSetPref(key, @(sw.isOn));
}

- (void)cooldownChanged:(UISlider *)sl {
    sl.value = roundf(sl.value);
    _valueLabel.text = [NSString stringWithFormat:@"%.0f 秒", sl.value];
}

- (void)cooldownCommitted:(UISlider *)sl {
    [self cooldownChanged:sl];
    anCDSet((double)sl.value);
}

- (void)cooldownTapInput {
    double cur = anCDGet();
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"冷却时间" message:@"范围 5～30 秒" preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.keyboardType = UIKeyboardTypeNumberPad;
        tf.text = [NSString stringWithFormat:@"%.0f", cur];
        tf.textAlignment = NSTextAlignmentCenter;
    }];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *act) {
        NSString *t = [a.textFields.firstObject.text ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        double v = 0.0;
        if ([[NSScanner scannerWithString:t] scanDouble:&v] && isfinite(v)) anCDSet(v);
        dispatch_async(dispatch_get_main_queue(), ^{
            ANRootListController *s = weakSelf;
            if (!s || !s->_slider) return;
            double c = anCDGet();
            s->_slider.value = (float)c;
            s->_valueLabel.text = [NSString stringWithFormat:@"%.0f 秒", c];
        });
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)openLinkButton:(UIButton *)btn {
    NSString *url = objc_getAssociatedObject(btn, "anurl");
    if (url.length == 0) return;
    [[UIApplication sharedApplication] openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil];
}

- (void)openLogInFilza {
    NSURL *u = [NSURL URLWithString:@"filza://view/var/mobile/Documents/AliNfcTap.log"];
    [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
}

- (void)confirmDeleteLog {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"删除日志" message:@"确定要删除 AliNfcTap.log 吗？此操作不可撤销。" preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [a addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *act) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf deleteLogNow]; });
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (void)deleteLogNow {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *paths = @[@"/var/mobile/Documents/AliNfcTap.log", @"/private/var/mobile/Documents/AliNfcTap.log", @"/rootfs/private/var/mobile/Documents/AliNfcTap.log"];
    BOOL found = NO, ok = YES;
    for (NSString *p in paths) {
        if (![fm fileExistsAtPath:p]) continue;
        found = YES;
        if (![fm removeItemAtPath:p error:nil]) ok = NO;
    }
    NSString *msg = !found ? @"没有找到日志文件。" : (ok ? @"日志已删除。" : @"删除失败。");
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"删除日志" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    dispatch_async(dispatch_get_main_queue(), ^{ [self presentViewController:a animated:YES completion:nil]; });
}

@end
