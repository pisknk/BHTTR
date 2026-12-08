//
//  BHTestMode.m
//

#import "BHTestMode.h"
#import "BHDebugReport.h"
#import "BHHookManifest.h" // generated from Tweak.x by tools/gen_hook_manifest.pl (Makefile before-all)
#import <objc/runtime.h>
#import <os/lock.h>

static NSString *const kBHTestModeArmedKey = @"bh_test_mode_armed";

static BOOL gTestModeActive;
static NSDate *gTestModeStarted;
static BHHitSite *gHitSites;              // linked list of hooks that fired at least once
static os_unfair_lock gHitLock = OS_UNFAIR_LOCK_INIT;
static NSMutableDictionary<NSString *, NSMutableDictionary *> *gNotes;
static NSMutableSet<NSString *> *gFlagsRead;

// Runs when the tweak loads, before %ctor: test mode is consumed here, so it lasts one launch.
__attribute__((constructor)) static void BHTestModeLoad(void) {
    @autoreleasepool {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        if ([defaults boolForKey:kBHTestModeArmedKey]) {
            [defaults removeObjectForKey:kBHTestModeArmedKey];
            gTestModeActive = YES;
            gTestModeStarted = [NSDate date];
            gNotes = [NSMutableDictionary dictionary];
            gFlagsRead = [NSMutableSet set];
        }
    }
}

BOOL BHTestModeActive(void) {
    return gTestModeActive;
}

void BHTestModeArmForNextLaunch(BOOL armed) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (armed) {
        [defaults setBool:YES forKey:kBHTestModeArmedKey];
    } else {
        [defaults removeObjectForKey:kBHTestModeArmedKey];
    }
}

BOOL BHTestModeArmedForNextLaunch(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:kBHTestModeArmedKey];
}

NSSet<NSString *> *BHTestModeExcludedKeys(void) {
    static NSSet<NSString *> *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = [NSSet setWithArray:@[
            @"padlock",         // App Lock: would lock TikTok behind Face ID during the test
            @"en_region",       // region spoof changes what TikTok sends to its servers
            @"spoof_tz_locale", // time zone / locale spoof, same reason; also read before %init
        ]];
    });
    return keys;
}

BOOL BHTestModeFlag(NSString *key) {
    if (gTestModeActive) {
        @synchronized (gFlagsRead) {
            [gFlagsRead addObject:key];
        }
        if (![BHTestModeExcludedKeys() containsObject:key]) {
            return YES;
        }
    }
    return [[NSUserDefaults standardUserDefaults] boolForKey:key];
}

void BHRecordHit(BHHitSite *site, const char *function) {
    if (!gTestModeActive) return;
    atomic_fetch_add_explicit(&site->count, 1, memory_order_relaxed);
    if (atomic_load_explicit(&site->registered, memory_order_acquire)) return;
    os_unfair_lock_lock(&gHitLock);
    if (!atomic_load_explicit(&site->registered, memory_order_relaxed)) {
        site->function = function;
        site->next = gHitSites;
        gHitSites = site;
        atomic_store_explicit(&site->registered, 1, memory_order_release);
    }
    os_unfair_lock_unlock(&gHitLock);
}

void BHTestNote(NSString *key, NSString *value) {
    if (!gTestModeActive || key == nil) return;
    @synchronized (gNotes) {
        NSMutableDictionary *note = gNotes[key];
        if (note == nil) {
            note = [NSMutableDictionary dictionaryWithObject:@0 forKey:@"count"];
            gNotes[key] = note;
        }
        note[@"count"] = @([note[@"count"] integerValue] + 1);
        note[@"last"] = value ?: @"(nil)";
    }
}

// "_logos_method$_ungrouped$TUXLabel$setText$"      -> "-[TUXLabel setText:]"
// "_logos_meta_method$_ungrouped$Foo$bar"            -> "+[Foo bar]"
static NSString *BHHookKeyForFunction(const char *function) {
    NSString *name = [NSString stringWithUTF8String:function ?: ""];
    BOOL isClass = [name hasPrefix:@"_logos_meta_method$"];
    if (!isClass && ![name hasPrefix:@"_logos_method$"]) return name;
    NSArray<NSString *> *parts = [name componentsSeparatedByString:@"$"];
    if (parts.count < 4) return name;
    NSString *className = parts[2];
    NSString *selector = [[parts subarrayWithRange:NSMakeRange(3, parts.count - 3)] componentsJoinedByString:@":"];
    return [NSString stringWithFormat:@"%c[%@ %@]", isClass ? '+' : '-', className, selector];
}

static NSString *BHHookKeyForEntry(BHHookManifestEntry entry) {
    return [NSString stringWithFormat:@"%c[%s %s]", entry.isClassMethod ? '+' : '-', entry.className, entry.selector];
}

static BOOL BHHookAttaches(BHHookManifestEntry entry) {
    Class cls = objc_getClass(entry.className);
    if (cls == Nil) return NO;
    SEL selector = sel_registerName(entry.selector);
    return (entry.isClassMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector)) != NULL;
}

NSString *BHTestModeReport(void) {
    NSMutableString *report = [[BHDebugReport reportHeader:@"test mode"] mutableCopy];
    if (!gTestModeActive) {
        [report appendString:@"\nTest mode is not running in this launch.\n"
                             @"Turn on Diagnostics -> Test Mode, fully close TikTok, open it again, use the app for a minute, then export this report.\n"];
        return report;
    }
    [report appendFormat:@"\nTest mode running for %.0f s (since %@)\n", -[gTestModeStarted timeIntervalSinceNow], gTestModeStarted];

    // hooks: fired / never fired
    NSMutableDictionary<NSString *, NSNumber *> *hits = [NSMutableDictionary dictionary];
    os_unfair_lock_lock(&gHitLock);
    for (BHHitSite *site = gHitSites; site != NULL; site = site->next) {
        NSString *key = BHHookKeyForFunction(site->function);
        hits[key] = @([hits[key] longLongValue] + atomic_load_explicit(&site->count, memory_order_relaxed));
    }
    os_unfair_lock_unlock(&gHitLock);

    NSUInteger total = sizeof(BHHookManifest) / sizeof(BHHookManifest[0]);
    NSMutableArray<NSString *> *fired = [NSMutableArray array];
    NSMutableArray<NSString *> *silent = [NSMutableArray array];
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSUInteger i = 0; i < total; i++) {
        BHHookManifestEntry entry = BHHookManifest[i];
        NSString *key = BHHookKeyForEntry(entry);
        [seen addObject:key];
        NSString *feature = strlen(entry.feature) > 0 ? [NSString stringWithFormat:@"  // %s", entry.feature] : @"";
        long long count = [hits[key] longLongValue];
        if (count > 0) {
            [fired addObject:[NSString stringWithFormat:@"  %8lld  %@  (line %d)%@", count, key, entry.line, feature]];
        } else if (BHHookAttaches(entry)) {
            [silent addObject:[NSString stringWithFormat:@"            %@  (line %d)%@", key, entry.line, feature]];
        } else {
            [missing addObject:[NSString stringWithFormat:@"            %@  (line %d)%@", key, entry.line, feature]];
        }
    }
    [fired sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [b compare:a options:NSNumericSearch]; }];

    [report appendFormat:@"\n== Hooks: %lu total, %lu fired, %lu attached but never fired, %lu not attached ==\n",
        (unsigned long)total, (unsigned long)fired.count, (unsigned long)silent.count, (unsigned long)missing.count];
    [report appendString:@"\n-- Fired (calls) --\n"];
    [report appendString:fired.count ? [[fired componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] : @"  (none)\n"];
    [report appendString:@"\n-- Attached but never fired: TikTok didn't call these while you used the app --\n"];
    [report appendString:silent.count ? [[silent componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] : @"  (none)\n"];
    [report appendString:@"\n-- Not attached: class or method missing in this TikTok --\n"];
    [report appendString:missing.count ? [[missing componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"] : @"  (none)\n"];

    NSMutableArray<NSString *> *unknown = [NSMutableArray array];
    for (NSString *key in hits) {
        if (![seen containsObject:key]) [unknown addObject:[NSString stringWithFormat:@"  %8lld  %@", [hits[key] longLongValue], key]];
    }
    if (unknown.count) {
        [report appendString:@"\n-- Fired but not in the hook manifest (rebuild to refresh it) --\n"];
        [report appendString:[[unknown sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@"\n"]];
        [report appendString:@"\n"];
    }

    // settings
    NSArray<NSString *> *flags;
    @synchronized (gFlagsRead) {
        flags = [[gFlagsRead allObjects] sortedArrayUsingSelector:@selector(compare:)];
    }
    NSMutableArray<NSString *> *forced = [NSMutableArray array];
    NSMutableArray<NSString *> *kept = [NSMutableArray array];
    for (NSString *key in flags) {
        if ([BHTestModeExcludedKeys() containsObject:key]) {
            [kept addObject:[NSString stringWithFormat:@"%@ = %@ (saved value)", key, [[NSUserDefaults standardUserDefaults] boolForKey:key] ? @"on" : @"off"]];
        } else {
            [forced addObject:key];
        }
    }
    [report appendFormat:@"\n== Settings read during the test ==\nForced on: %@\nLeft as saved: %@\n",
        forced.count ? [forced componentsJoinedByString:@", "] : @"(none)",
        kept.count ? [kept componentsJoinedByString:@", "] : @"(none)"];

    // feature notes
    [report appendString:@"\n== What features did (latest value, times recorded) ==\n"];
    @synchronized (gNotes) {
        if (gNotes.count == 0) {
            [report appendString:@"  (nothing recorded)\n"];
        }
        for (NSString *key in [[gNotes allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
            [report appendFormat:@"  %@ (x%@): %@\n", key, gNotes[key][@"count"], gNotes[key][@"last"]];
        }
    }
    return report;
}
