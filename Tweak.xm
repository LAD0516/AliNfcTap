#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#import <objc/message.h>

// AliNfcTap 0.1.8
// 支付宝碰一碰「NFC标签」通知 -> 无感执行默认动作打开；冷却内重复读卡直接丢弃不投递。
static NSString *const kLogPath = @"/var/mobile/Documents/AliNfcTap.log";
static NSString *const kDomain  = @"com.gna1j.alincftap";
static const double kCDMin = 5.0, kCDMax = 30.0;
static const NSTimeInterval kFresh = 8.0;

static BOOL   gLoaded = NO, gEnabled = YES, gLog = NO;
static double gCooldown = 8.0;
static NSMutableSet *gHandled = nil, *gBlocked = nil;
static NSDate *gLastFire = nil;
static id gDest = nil;

static double anClamp(double v, double lo, double hi) {
    if (!isfinite(v)) return lo;
    return v < lo ? lo : (v > hi ? hi : v);
}

static void anReloadPrefs(void) {
    @try {
        NSDictionary *d = nil;
        NSString *f = [kDomain stringByAppendingPathExtension:@"plist"];
        for (NSString *dir in @[@"/var/mobile/Library/Preferences", @"/var/jb/var/mobile/Library/Preferences"]) {
            d = [NSDictionary dictionaryWithContentsOfFile:[dir stringByAppendingPathComponent:f]];
            if (d.count) break;
        }
        if (!d.count) {
            NSArray *keys = @[@"enabled", @"cooldown", @"logEnabled"];
            CFDictionaryRef cf = CFPreferencesCopyMultiple((__bridge CFArrayRef)keys, (__bridge CFStringRef)kDomain,
                                                            kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
            d = cf ? (__bridge_transfer NSDictionary *)cf : @{};
        }
        gEnabled  = d[@"enabled"]    ? [d[@"enabled"] boolValue]    : YES;
        gLog      = d[@"logEnabled"] ? [d[@"logEnabled"] boolValue] : NO;
        gCooldown = anClamp(d[@"cooldown"] ? [d[@"cooldown"] doubleValue] : 8.0, kCDMin, kCDMax);
        gLoaded = YES;
    } @catch (id e) {}
}

static void anLog(NSString *fmt, ...) {
    if (!gLoaded) anReloadPrefs();
    if (!gLog) return;
    @try {
        va_list ap; va_start(ap, fmt);
        NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
        va_end(ap);
        NSDateFormatter *df = [NSDateFormatter new];
        df.dateFormat = @"HH:mm:ss.SSS";
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [df stringFromDate:[NSDate date]], msg];
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:kLogPath]) {
            [fm createFileAtPath:kLogPath contents:nil attributes:@{NSFilePosixPermissions: @0666}];
        } else if ([fm attributesOfItemAtPath:kLogPath error:nil].fileSize > 300 * 1024) {
            [@"" writeToFile:kLogPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        NSFileHandle *h = [NSFileHandle fileHandleForWritingAtPath:kLogPath];
        [h seekToEndOfFile];
        [h writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [h closeFile];
    } @catch (id e) {}
}

static BOOL anMine(id req) {
    @try {
        NSString *sec = [req valueForKey:@"_sectionIdentifier"];
        NSString *cat = [req valueForKey:@"_categoryIdentifier"];
        if (![sec isEqualToString:@"com.apple.barcodesupport.nfc"] &&
            ![cat isEqualToString:@"barcodeNotificationDefaultViewCategory"]) return NO;
        NSString *title = [[req valueForKey:@"_content"] valueForKey:@"_title"];
        if (![title isKindOfClass:[NSString class]]) return NO;
        if (![title containsString:@"NFC"] && ![title containsString:@"nfc"]) return NO;
        return [title containsString:@"支付宝"] || [title containsString:@"Alipay"] || [title containsString:@"ALIPAY"];
    } @catch (id e) { return NO; }
}

static NSTimeInterval anAge(id req) {
    @try {
        id ts = [req valueForKey:@"_timestamp"];
        if ([ts isKindOfClass:[NSDate class]]) return [[NSDate date] timeIntervalSinceDate:ts];
    } @catch (id e) {}
    return 1e9;
}

static NSString *anId(id req) {
    @try {
        NSString *x = [req valueForKey:@"_notificationIdentifier"];
        if ([x isKindOfClass:[NSString class]]) return x;
    } @catch (id e) {}
    return @"";
}

static BOOL anHas(NSMutableSet *set, NSString *key) {
    if (!key.length) return NO;
    @synchronized(set) { return set && [set containsObject:key]; }
}

static void anBlock(NSString *key) {
    if (!key.length) return;
    @synchronized(gBlocked) {
        if (!gBlocked) gBlocked = [NSMutableSet set];
        [gBlocked addObject:key];
        if (gBlocked.count > 60) [gBlocked removeAllObjects];
    }
}

static BOOL anCooling(void) {
    return gLastFire && -[gLastFire timeIntervalSinceNow] < gCooldown;
}

static void anWithdraw(id d, id req, NSString *why) {
    @try {
        if (d && [d respondsToSelector:@selector(withdrawNotificationWithRequest:)]) {
            ((void (*)(id, SEL, id))objc_msgSend)(d, @selector(withdrawNotificationWithRequest:), req);
            anLog(@"WITHDRAW(%@) id=%@", why, anId(req));
        }
    } @catch (id e) {}
}

static id anBannerDest(id d) {
    if (gDest) return gDest;
    @try {
        id dest = [[d valueForKey:@"_delegate"] valueForKey:@"bannerDestination"];
        if (dest) gDest = dest;
        return dest;
    } @catch (id e) { return nil; }
}

static void anFire(id d, id dest, id req, NSString *phase) {
    if (!anMine(req) || !gEnabled) return;
    NSTimeInterval age = anAge(req);
    if (age < -2.0 || age > kFresh) return;
    NSString *key = anId(req);
    if (anHas(gBlocked, key)) { anLog(@"skip suppressed id=%@", key); return; }
    if (anHas(gHandled, key)) { anLog(@"skip dup id=%@", key); return; }
    if (anCooling()) { anBlock(key); anLog(@"SUPPRESS(cooldown) id=%@", key); return; }

    @synchronized(gHandled) {
        if (!gHandled) gHandled = [NSMutableSet set];
        [gHandled addObject:key];
        if (gHandled.count > 60) [gHandled removeAllObjects];
    }
    gLastFire = [NSDate date];
    anLog(@"REPLAY %@ id=%@", phase, key);

    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            if (!gEnabled) return;
            id action = [req valueForKey:@"_defaultAction"];
            id notif  = [req valueForKey:@"_userNotification"];
            if (!action || !notif || !d || !dest) { anLog(@"abort missing id=%@", key); return; }
            id resp = ((id (*)(id, SEL, id, id))objc_msgSend)(NSClassFromString(@"UNNotificationResponse"),
                        @selector(responseWithNotification:actionIdentifier:), notif,
                        @"com.apple.UNNotificationDefaultActionIdentifier");
            NSData *arch = [NSKeyedArchiver archivedDataWithRootObject:resp requiringSecureCoding:NO error:nil];
            if (!arch) { anLog(@"abort archive id=%@", key); return; }
            ((void (*)(id, SEL, id, id, id, BOOL, id, id))objc_msgSend)(d,
                @selector(destination:executeAction:forNotificationRequest:requestAuthentication:withParameters:completion:),
                dest, action, req, YES, @{@"UNResponseContextArchivedUserNotificationKey": arch}, nil);
            anLog(@"executeAction id=%@", key);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                anWithdraw(d, req, @"open");
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.30 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    anWithdraw(d, req, @"open2");
                });
            });
        } @catch (id e) { anLog(@"fire err %@", e); }
    });
}

%hook NCNotificationDispatcher

- (void)postNotificationWithRequest:(id)request {
    BOOL mine = anMine(request);
    if (mine) {
        anReloadPrefs();
        NSString *key = anId(request);
        if (anAge(request) > kFresh) {
            %orig;
            anLog(@"CLEANUP old id=%@", key);
            __weak id weakSelf = self;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                anWithdraw(weakSelf, request, @"cleanup");
            });
            return;
        }
        if (gEnabled && !anHas(gHandled, key) && (anHas(gBlocked, key) || anCooling())) {
            anBlock(key);
            anLog(@"DROP id=%@", key);
            return; // 不调 %orig：系统收不到该通知，不会出现横幅
        }
    }
    %orig;
    if (!mine || !gEnabled) return;
    if (!anHas(gHandled, anId(request))) {
        id dest = anBannerDest(self);
        if (dest) anFire(self, dest, request, @"post");
    }
}

- (void)destination:(id)destination didPresentNotificationRequest:(id)request {
    %orig;
    if (destination) gDest = destination;
    if (!anMine(request)) return;
    anReloadPrefs();
    if (gEnabled) anFire(self, destination, request, @"didPresent");
}

%end

%hook SBNCNotificationDispatcherDelegate
- (void)setBannerDestination:(id)destination {
    if (destination) gDest = destination;
    %orig;
}
%end

%ctor {
    anReloadPrefs();
    anLog(@"===== AliNfcTap 0.1.8 loaded pid=%d enabled=%d log=%d cooldown=%.0f =====",
          getpid(), gEnabled, gLog, gCooldown);
}
