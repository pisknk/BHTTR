//
//  BHDebugReport.m
//  StaticTableView
//

#import "BHDebugReport.h"
#import "BHHookManifest.h" // generated from Tweak.x by tools/gen_hook_manifest.pl (Makefile before-all)
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>

static const NSUInteger BHMaxDetailedClasses = 300;
static const NSUInteger BHMaxMethodMatches = 5000;
static const NSUInteger BHMaxViewLines = 20000;

// classes whose shared instance answers instance-method getters in the region report
static NSString *const BHSingletonSelectors[] = {
    @"sharedInstance", @"sharedManager", @"defaultManager", @"shared", @"sharedService",
    @"defaultService", @"sharedConfig", @"defaultConfig", @"instance",
};

@implementation BHDebugReport

#pragma mark - plumbing

+ (NSString *)reportHeader:(NSString *)title {
    NSDictionary *info = [NSBundle mainBundle].infoDictionary;
    return [NSString stringWithFormat:@"BHTTR %@\nTikTok %@ (%@) · %@ · iOS %@\n\n", title,
            info[@"CFBundleShortVersionString"], info[@"CFBundleVersion"], info[@"CFBundleIdentifier"],
            [UIDevice currentDevice].systemVersion];
}

+ (void)writeReportNamed:(NSString *)fileName
          mainThreadPart:(NSString *(^)(void))mainThreadPart
          backgroundPart:(NSString *(^)(void))backgroundPart
              completion:(void (^)(NSURL *fileURL))completion {
    // async hop so a progress HUD shown by the caller gets drawn before main-thread work blocks
    dispatch_async(dispatch_get_main_queue(), ^{
        NSMutableString *report = [NSMutableString string];
        if (mainThreadPart) {
            [report appendString:mainThreadPart() ?: @""];
        }
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (backgroundPart) {
                [report appendString:backgroundPart() ?: @""];
            }
            NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:[fileName stringByAppendingPathExtension:@"txt"]];
            NSURL *fileURL = [NSURL fileURLWithPath:path];
            BOOL written = [report writeToURL:fileURL atomically:YES encoding:NSUTF8StringEncoding error:nil];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(written ? fileURL : nil);
            });
        });
    });
}

+ (BOOL)string:(NSString *)string matches:(NSString *)pattern {
    return string && [string rangeOfString:pattern options:NSRegularExpressionSearch | NSCaseInsensitiveSearch].location != NSNotFound;
}

+ (NSString *)indent:(NSUInteger)depth {
    return [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0];
}

+ (UIWindow *)keyWindow {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) {
            continue;
        }
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            if (window.isKeyWindow) {
                return window;
            }
        }
    }
    return [UIApplication sharedApplication].windows.firstObject;
}

+ (UIViewController *)topViewController {
    UIViewController *top = [self keyWindow].rootViewController;
    while (top.presentedViewController) {
        top = top.presentedViewController;
    }
    return top;
}

#pragma mark - TikTok binaries

static void BHImageMarker(void) {}

// TikTok's own Mach-O images (main executable + embedded frameworks), excluding this tweak
+ (NSArray<NSString *> *)tikTokImages {
    NSString *bundlePath = [NSBundle mainBundle].bundlePath;
    Dl_info selfInfo;
    NSString *selfPath = dladdr((const void *)&BHImageMarker, &selfInfo) && selfInfo.dli_fname ? [NSString stringWithUTF8String:selfInfo.dli_fname] : nil;

    NSMutableArray<NSString *> *result = [NSMutableArray array];
    unsigned int count = 0;
    const char **images = objc_copyImageNames(&count);
    for (unsigned int i = 0; i < count; i++) {
        NSString *path = [NSString stringWithUTF8String:images[i]];
        if ([path hasPrefix:bundlePath] && ![path isEqualToString:selfPath]) {
            [result addObject:path];
        }
    }
    free(images);
    return result;
}

+ (NSArray<NSString *> *)classNamesInImage:(NSString *)image {
    unsigned int count = 0;
    const char **names = objc_copyClassNamesForImage(image.UTF8String, &count);
    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:count];
    for (unsigned int i = 0; i < count; i++) {
        [result addObject:[NSString stringWithUTF8String:names[i]]];
    }
    free(names);
    return result;
}

+ (NSString *)shortImageName:(const char *)image {
    return image ? [[NSString stringWithUTF8String:image] lastPathComponent] : @"?";
}

#pragma mark - class dump

+ (void)appendMethodsOfClass:(Class)cls prefix:(NSString *)prefix to:(NSMutableString *)out {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithCapacity:count];
    for (unsigned int i = 0; i < count; i++) {
        const char *types = method_getTypeEncoding(methods[i]);
        [lines addObject:[NSString stringWithFormat:@"%@ %@    [%s]", prefix, NSStringFromSelector(method_getName(methods[i])), types ?: ""]];
    }
    free(methods);
    for (NSString *line in [lines sortedArrayUsingSelector:@selector(compare:)]) {
        [out appendFormat:@"  %@\n", line];
    }
}

// class-dump style: superclass chain, protocols, ivars, properties, class + instance methods
+ (void)appendClassDump:(Class)cls to:(NSMutableString *)out {
    NSMutableArray<NSString *> *chain = [NSMutableArray array];
    for (Class c = class_getSuperclass(cls); c; c = class_getSuperclass(c)) {
        [chain addObject:NSStringFromClass(c)];
    }
    [out appendFormat:@"\n@interface %@ : %@    // %@\n", NSStringFromClass(cls), [chain componentsJoinedByString:@" : "], [self shortImageName:class_getImageName(cls)]];

    unsigned int count = 0;
    Protocol * __unsafe_unretained *protocols = class_copyProtocolList(cls, &count);
    if (count > 0) {
        NSMutableArray<NSString *> *names = [NSMutableArray array];
        for (unsigned int i = 0; i < count; i++) {
            [names addObject:[NSString stringWithUTF8String:protocol_getName(protocols[i])]];
        }
        [out appendFormat:@"  <%@>\n", [names componentsJoinedByString:@", "]];
    }
    free(protocols);

    Ivar *ivars = class_copyIvarList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        [out appendFormat:@"  ivar %s    [%s]\n", ivar_getName(ivars[i]) ?: "?", ivar_getTypeEncoding(ivars[i]) ?: ""];
    }
    free(ivars);

    objc_property_t *properties = class_copyPropertyList(cls, &count);
    for (unsigned int i = 0; i < count; i++) {
        [out appendFormat:@"  @property %s    [%s]\n", property_getName(properties[i]), property_getAttributes(properties[i]) ?: ""];
    }
    free(properties);

    [self appendMethodsOfClass:object_getClass(cls) prefix:@"+" to:out];
    [self appendMethodsOfClass:cls prefix:@"-" to:out];
    [out appendString:@"@end\n"];
}

+ (NSString *)classSearchReport:(NSString *)pattern {
    return [self classSearchReport:pattern dumpPattern:nil];
}

+ (NSString *)classSearchReport:(NSString *)pattern dumpPattern:(NSString *)dumpPattern {
    NSMutableString *out = [NSMutableString string];
    NSMutableArray<NSString *> *matches = [NSMutableArray array];
    for (NSString *image in [self tikTokImages]) {
        for (NSString *name in [self classNamesInImage:image]) {
            if ([self string:name matches:pattern]) {
                [matches addObject:name];
            }
        }
    }
    [matches sortUsingSelector:@selector(compare:)];

    [out appendFormat:@"== Classes matching /%@/ (%lu) ==\n", pattern, (unsigned long)matches.count];
    for (NSString *name in matches) {
        [out appendFormat:@"%@\n", name];
    }
    // only dump the classes that matter when a broad listing pattern is narrowed for dumps
    NSMutableArray<NSString *> *toDump = [NSMutableArray array];
    for (NSString *name in matches) {
        if (!dumpPattern || [self string:name matches:dumpPattern]) {
            [toDump addObject:name];
        }
    }
    [out appendFormat:@"\n== Class dumps%@ (%lu of %lu) ==\n", dumpPattern ? [NSString stringWithFormat:@" matching /%@/", dumpPattern] : @"", (unsigned long)MIN(toDump.count, BHMaxDetailedClasses), (unsigned long)toDump.count];
    NSUInteger dumped = 0;
    for (NSString *name in toDump) {
        if (dumped++ >= BHMaxDetailedClasses) {
            [out appendString:@"\n... truncated: narrow the pattern to dump the rest\n"];
            break;
        }
        Class cls = objc_getClass(name.UTF8String);
        if (cls) {
            [self appendClassDump:cls to:out];
        }
    }
    return out;
}

+ (NSString *)methodSearchReport:(NSString *)query {
    NSMutableArray<NSString *> *matches = [NSMutableArray array];
    BOOL truncated = NO;
    for (NSString *image in [self tikTokImages]) {
        for (NSString *name in [self classNamesInImage:image]) {
            Class cls = objc_getClass(name.UTF8String);
            if (!cls) {
                continue;
            }
            for (int pass = 0; pass < 2; pass++) {
                Class target = pass == 0 ? object_getClass(cls) : cls;
                unsigned int count = 0;
                Method *methods = class_copyMethodList(target, &count);
                for (unsigned int i = 0; i < count; i++) {
                    NSString *selector = NSStringFromSelector(method_getName(methods[i]));
                    if ([selector rangeOfString:query options:NSCaseInsensitiveSearch].location != NSNotFound) {
                        [matches addObject:[NSString stringWithFormat:@"%@[%@ %@]    [%s]    // %@", pass == 0 ? @"+" : @"-", name, selector, method_getTypeEncoding(methods[i]) ?: "", image.lastPathComponent]];
                    }
                }
                free(methods);
            }
            if (matches.count >= BHMaxMethodMatches) {
                truncated = YES;
                break;
            }
        }
        if (truncated) {
            break;
        }
    }
    [matches sortUsingSelector:@selector(compare:)];
    NSMutableString *out = [NSMutableString stringWithFormat:@"== Methods containing \"%@\" (%lu%@) ==\n", query, (unsigned long)matches.count, truncated ? @"+, truncated" : @""];
    for (NSString *line in matches) {
        [out appendFormat:@"%@\n", line];
    }
    return out;
}

+ (NSString *)allClassNamesReport {
    NSMutableString *out = [NSMutableString string];
    for (NSString *image in [self tikTokImages]) {
        NSArray<NSString *> *names = [[self classNamesInImage:image] sortedArrayUsingSelector:@selector(compare:)];
        [out appendFormat:@"== %@ (%lu classes) ==\n", image.lastPathComponent, (unsigned long)names.count];
        for (NSString *name in names) {
            [out appendFormat:@"%@\n", name];
        }
        [out appendString:@"\n"];
    }
    return out;
}

#pragma mark - hook health

+ (NSString *)hookHealthReport {
    NSMutableString *out = [NSMutableString stringWithString:[self reportHeader:@"hook health check"]];
    id<UIApplicationDelegate> delegate = [UIApplication sharedApplication].delegate;
    [out appendFormat:@"App delegate class: %@ (Tweak.x hooks \"AppDelegate\")\n", delegate ? NSStringFromClass([delegate class]) : @"none"];
    [out appendFormat:@"Tweak image: %@\n\n", [self tweakImagePath] ?: @"?"];

    NSUInteger total = sizeof(BHHookManifest) / sizeof(BHHookManifest[0]);
    NSMutableString *missing = [NSMutableString string];
    NSMutableString *ok = [NSMutableString string];
    NSUInteger missingClasses = 0, missingMethods = 0;
    for (NSUInteger i = 0; i < total; i++) {
        BHHookManifestEntry entry = BHHookManifest[i];
        NSString *line = [NSString stringWithFormat:@"%c[%s %s]  (Tweak.x:%d%@%s)", entry.isClassMethod ? '+' : '-', entry.className, entry.selector, entry.line, entry.feature[0] ? @" · " : @"", entry.feature];
        Class cls = objc_getClass(entry.className);
        if (!cls) {
            missingClasses++;
            [missing appendFormat:@"NO CLASS   %@\n", line];
            continue;
        }
        SEL selector = sel_registerName(entry.selector);
        Method method = entry.isClassMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector);
        if (!method) {
            missingMethods++;
            [missing appendFormat:@"NO METHOD  %@\n", line];
            continue;
        }
        [ok appendFormat:@"ok         %@    // %@\n", line, [self shortImageName:class_getImageName(cls)]];
    }
    [out appendFormat:@"%lu hooked methods: %lu ok, %lu class missing, %lu method missing\n", (unsigned long)total, (unsigned long)(total - missingClasses - missingMethods), (unsigned long)missingClasses, (unsigned long)missingMethods];
    [out appendString:@"(a missing class/method means that hook does nothing in this TikTok version)\n\n"];
    [out appendFormat:@"== Not attached ==\n%@\n== Attached ==\n%@\n", missing.length ? missing : @"(none)\n", ok];

    [out appendString:@"== Classes referenced with %c() ==\n"];
    NSUInteger referenced = sizeof(BHReferencedClasses) / sizeof(BHReferencedClasses[0]);
    for (NSUInteger i = 0; i < referenced; i++) {
        Class cls = objc_getClass(BHReferencedClasses[i]);
        [out appendFormat:@"%@  %s%@\n", cls ? @"ok        " : @"MISSING   ", BHReferencedClasses[i], cls ? [@"    // " stringByAppendingString:[self shortImageName:class_getImageName(cls)]] : @""];
    }
    return out;
}

+ (NSString *)tweakImagePath {
    Dl_info info;
    return dladdr((const void *)&BHImageMarker, &info) && info.dli_fname ? [NSString stringWithUTF8String:info.dli_fname] : nil;
}

#pragma mark - region

// calls a no-argument getter and describes the result, whatever its return type
+ (NSString *)describeGetter:(SEL)selector on:(id)target {
    @try {
        NSMethodSignature *signature = [target methodSignatureForSelector:selector];
        if (!signature || signature.numberOfArguments != 2) {
            return @"(not a getter)";
        }
        NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
        invocation.selector = selector;
        [invocation invokeWithTarget:target];
        const char *type = signature.methodReturnType;
        switch (type[0]) {
            case '@': {
                __unsafe_unretained id value = nil;
                [invocation getReturnValue:&value];
                return value ? [NSString stringWithFormat:@"%@ (%@)", value, NSStringFromClass([value class])] : @"nil";
            }
            case 'B': case 'c': case 'C': {
                char value = 0;
                [invocation getReturnValue:&value];
                return value ? @"YES" : @"NO";
            }
            case 'i': case 'I': case 's': case 'S': case 'l': case 'L': case 'q': case 'Q': {
                long long value = 0;
                [invocation getReturnValue:&value];
                return [NSString stringWithFormat:@"%lld", value];
            }
            case 'v':
                return @"(void)";
            default:
                return [NSString stringWithFormat:@"(return type %s)", type];
        }
    } @catch (NSException *exception) {
        return [NSString stringWithFormat:@"(threw %@)", exception.name];
    }
}

+ (id)sharedInstanceOfClass:(Class)cls {
    for (NSUInteger i = 0; i < sizeof(BHSingletonSelectors) / sizeof(BHSingletonSelectors[0]); i++) {
        SEL selector = NSSelectorFromString(BHSingletonSelectors[i]);
        if (![cls respondsToSelector:selector]) {
            continue;
        }
        @try {
            id instance = ((id (*)(id, SEL))objc_msgSend)(cls, selector);
            if ([instance isKindOfClass:cls]) {
                return instance;
            }
        } @catch (__unused NSException *exception) {}
    }
    return nil;
}

+ (NSString *)regionReport {
    NSMutableString *out = [NSMutableString stringWithString:[self reportHeader:@"region report"]];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [out appendString:@"== Tweak settings ==\n"];
    [out appendFormat:@"en_region = %@\nregion = %@\nshow_region_change_option = %@\n\n", [defaults boolForKey:@"en_region"] ? @"YES" : @"NO", [defaults dictionaryForKey:@"region"] ?: @"(none)", [defaults boolForKey:@"show_region_change_option"] ? @"YES" : @"NO"];

    [out appendFormat:@"spoof_tz_locale = %@ (applies from the next launch)\n\n", [defaults boolForKey:@"spoof_tz_locale"] ? @"YES" : @"NO"];
    [out appendString:@"== System as TikTok sees it (spoofed when Spoof Time Zone & Locale was on at launch) ==\n"];
    NSLocale *locale = [NSLocale currentLocale];
    [out appendFormat:@"locale = %@, countryCode = %@\n", locale.localeIdentifier, [locale objectForKey:NSLocaleCountryCode]];
    [out appendFormat:@"preferredLanguages = %@\n", [[NSLocale preferredLanguages] componentsJoinedByString:@", "]];
    [out appendFormat:@"timeZone = %@\n", [NSTimeZone localTimeZone].name];

    // CTCarrier values pass through the tweak's CTCarrier hooks, so they show the spoofed values
    Class networkInfoClass = NSClassFromString(@"CTTelephonyNetworkInfo");
    id networkInfo = networkInfoClass ? [networkInfoClass new] : nil;
    NSDictionary *providers = nil;
    @try {
        providers = [networkInfo valueForKey:@"serviceSubscriberCellularProviders"];
    } @catch (__unused NSException *exception) {}
    if (providers.count == 0) {
        [out appendString:@"carriers = (none reported)\n"];
    }
    for (id key in providers) {
        id carrier = providers[key];
        [out appendFormat:@"carrier[%@]: name=%@ mcc=%@ mnc=%@ iso=%@\n", key,
            [self describeGetter:NSSelectorFromString(@"carrierName") on:carrier],
            [self describeGetter:NSSelectorFromString(@"mobileCountryCode") on:carrier],
            [self describeGetter:NSSelectorFromString(@"mobileNetworkCode") on:carrier],
            [self describeGetter:NSSelectorFromString(@"isoCountryCode") on:carrier]];
    }

    [out appendString:@"\n== TikTok region getters hooked by the tweak ==\n"];
    NSUInteger total = sizeof(BHHookManifest) / sizeof(BHHookManifest[0]);
    for (NSUInteger i = 0; i < total; i++) {
        BHHookManifestEntry entry = BHHookManifest[i];
        if (strchr(entry.selector, ':') || strcmp(entry.className, "CTCarrier") == 0) {
            continue; // setters/methods with arguments; CTCarrier covered above
        }
        if (![self string:[NSString stringWithUTF8String:entry.className] matches:@"region"] && ![self string:[NSString stringWithUTF8String:entry.selector] matches:@"region"]) {
            continue;
        }
        Class cls = objc_getClass(entry.className);
        NSString *call = [NSString stringWithFormat:@"%c[%s %s]", entry.isClassMethod ? '+' : '-', entry.className, entry.selector];
        if (!cls) {
            [out appendFormat:@"%@ = (class not in this TikTok)\n", call];
            continue;
        }
        id target = entry.isClassMethod ? cls : [self sharedInstanceOfClass:cls];
        if (!target) {
            [out appendFormat:@"%@ = (no shared instance found)\n", call];
            continue;
        }
        SEL selector = sel_registerName(entry.selector);
        if (![target respondsToSelector:selector]) {
            [out appendFormat:@"%@ = (method not in this TikTok)\n", call];
            continue;
        }
        [out appendFormat:@"%@ = %@\n", call, [self describeGetter:selector on:target]];
    }
    return out;
}

#pragma mark - screen

+ (void)appendController:(UIViewController *)controller depth:(NSUInteger)depth to:(NSMutableString *)out {
    if (!controller || depth > 12) {
        return;
    }
    [out appendFormat:@"%@%@", [self indent:depth], NSStringFromClass([controller class])];
    if (controller.title.length > 0) {
        [out appendFormat:@" title=\"%@\"", controller.title];
    }
    if (controller.tabBarItem.title.length > 0) {
        [out appendFormat:@" tabBarItem=\"%@\"", controller.tabBarItem.title];
    }
    if (controller.isViewLoaded && controller.view.window) {
        [out appendString:@" (on screen)"];
    }
    [out appendString:@"\n"];

    NSMutableArray<UIViewController *> *children = [controller.childViewControllers mutableCopy];
    if ([controller isKindOfClass:[UITabBarController class]]) {
        for (UIViewController *tab in ((UITabBarController *)controller).viewControllers) {
            if (![children containsObject:tab]) {
                [children addObject:tab];
            }
        }
    }
    for (UIViewController *child in children) {
        [self appendController:child depth:depth + 1 to:out];
    }
    if (controller.presentedViewController && controller.presentedViewController.presentingViewController == controller) {
        [out appendFormat:@"%@presents:\n", [self indent:depth + 1]];
        [self appendController:controller.presentedViewController depth:depth + 2 to:out];
    }
}

+ (void)appendView:(UIView *)view depth:(NSUInteger)depth maxDepth:(NSUInteger)maxDepth lines:(NSUInteger *)lines to:(NSMutableString *)out {
    if (*lines >= BHMaxViewLines) {
        return;
    }
    (*lines)++;
    [out appendFormat:@"%@%@ %@", [self indent:depth], NSStringFromClass([view class]), NSStringFromCGRect(view.frame)];
    if ([view.nextResponder isKindOfClass:[UIViewController class]]) {
        [out appendFormat:@" [view of %@]", NSStringFromClass([view.nextResponder class])];
    }
    if (view.hidden) {
        [out appendString:@" hidden"];
    }
    if (view.alpha < 1.0) {
        [out appendFormat:@" alpha=%.2f", view.alpha];
    }
    if (view.tag != 0) {
        [out appendFormat:@" tag=%ld", (long)view.tag];
    }
    if (view.accessibilityLabel.length > 0) {
        [out appendFormat:@" label=\"%@\"", view.accessibilityLabel];
    }
    if (view.accessibilityIdentifier.length > 0) {
        [out appendFormat:@" id=\"%@\"", view.accessibilityIdentifier];
    }
    if ([view isKindOfClass:[UIButton class]] && ((UIButton *)view).currentTitle.length > 0) {
        [out appendFormat:@" title=\"%@\"", ((UIButton *)view).currentTitle];
    }
    if ([view isKindOfClass:[UILabel class]] && ((UILabel *)view).text.length > 0) {
        [out appendFormat:@" text=\"%@\"", ((UILabel *)view).text];
    }
    if ([view isKindOfClass:[UIControl class]]) {
        for (id target in ((UIControl *)view).allTargets) {
            NSArray *actions = [(UIControl *)view actionsForTarget:target forControlEvent:UIControlEventTouchUpInside];
            [out appendFormat:@" target=%@ actions=%@", NSStringFromClass([target class]), [actions componentsJoinedByString:@","]];
        }
    }
    for (UIGestureRecognizer *gesture in view.gestureRecognizers) {
        [out appendFormat:@" gesture=%@", NSStringFromClass([gesture class])];
    }
    [out appendString:@"\n"];
    if (depth >= maxDepth) {
        return;
    }
    for (UIView *subview in view.subviews) {
        [self appendView:subview depth:depth + 1 maxDepth:maxDepth lines:lines to:out];
    }
}

+ (NSString *)screenReport {
    NSMutableString *out = [NSMutableString stringWithString:[self reportHeader:@"screen snapshot"]];
    UIWindow *window = [self keyWindow];
    [out appendString:@"== View controllers ==\n"];
    [self appendController:window.rootViewController depth:0 to:out];
    [out appendString:@"\n== View hierarchy (key window) ==\n"];
    NSUInteger lines = 0;
    [self appendView:window depth:0 maxDepth:60 lines:&lines to:out];
    if (lines >= BHMaxViewLines) {
        [out appendString:@"... truncated\n"];
    }
    return out;
}

// every tab-bar-like view (by class name) with its subtree, without nesting duplicates
+ (void)appendTabBarViewsIn:(UIView *)view to:(NSMutableString *)out {
    if ([self string:NSStringFromClass([view class]) matches:@"tab.?bar"] || [view isKindOfClass:[UITabBar class]]) {
        NSUInteger lines = 0;
        [self appendView:view depth:0 maxDepth:6 lines:&lines to:out];
        [out appendString:@"\n"];
        return;
    }
    for (UIView *subview in view.subviews) {
        [self appendTabBarViewsIn:subview to:out];
    }
}

// live tab bar state: the TTKTabBarManager (the tab bar controller's dataSource), the per-slot
// selectors' decisions, the configuration generator, and tab-related saved preferences
+ (void)appendTabBarStateFrom:(UIViewController *)root to:(NSMutableString *)out {
    [out appendString:@"== Tab bar manager ==\n"];
    id manager = nil;
    @try {
        if ([root respondsToSelector:NSSelectorFromString(@"dataSource")]) {
            manager = [root valueForKey:@"dataSource"];
        }
    } @catch (__unused NSException *exception) {}
    if (!manager) {
        [out appendFormat:@"(root %@ has no dataSource)\n", NSStringFromClass([root class])];
    } else {
        [out appendFormat:@"dataSource class: %@\n", NSStringFromClass([manager class])];
        for (NSString *name in @[@"tabBarButtonTypes", @"visibleTabContentTypes", @"dynamicTabTypeList", @"selectedButtonType", @"lastTabbarTypeKey", @"p_tabbarTypeKey", @"tabBarConfigration", @"currentButtons"]) {
            SEL selector = NSSelectorFromString(name);
            [out appendFormat:@"%@ = %@\n", name, [manager respondsToSelector:selector] ? [self describeGetter:selector on:manager] : @"(not implemented)"];
        }
    }

    [out appendString:@"\n== Slot selectors (fresh instances; decisions include the tweak's hook) ==\n"];
    for (NSString *name in @[@"TTKTabbarSecondTabSelector", @"TTKTabBarItemThirdTabSelector", @"TTKTabbarFourthTabSelector", @"TTKTabbarFifthTabSelector"]) {
        Class cls = NSClassFromString(name);
        if (!cls) {
            [out appendFormat:@"%@: (class not in this TikTok)\n", name];
            continue;
        }
        id selectorObject = nil;
        @try {
            selectorObject = [cls new];
        } @catch (__unused NSException *exception) {}
        [out appendFormat:@"%@:", name];
        for (NSString *getter in @[@"targetTabIndex", @"defaultItemType", @"relatedItemTypes", @"typeToPriorityMap", @"decisionItemType"]) {
            SEL selector = NSSelectorFromString(getter);
            if ([selectorObject respondsToSelector:selector]) {
                NSString *value = [[self describeGetter:selector on:selectorObject] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
                [out appendFormat:@" %@=%@", getter, value];
            }
        }
        [out appendString:@"\n"];
    }

    [out appendString:@"\n== TTKTabBarConfigrationGenerator ==\n"];
    Class generator = NSClassFromString(@"TTKTabBarConfigrationGenerator");
    for (NSString *name in @[@"tabBarConfigration", @"itemSelectModelsForIphone", @"originItemSelectModels", @"baseItemSelectModels"]) {
        SEL selector = NSSelectorFromString(name);
        [out appendFormat:@"+%@ = %@\n", name, [generator respondsToSelector:selector] ? [self describeGetter:selector on:generator] : @"(not implemented)"];
    }

    [out appendString:@"\n== Saved preferences mentioning the tab bar ==\n"];
    NSDictionary *defaults = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
    for (NSString *key in [[defaults allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![key isKindOfClass:[NSString class]] || ![self string:key matches:@"tab.?bar|bottom.?tab|tab.?type|second.?tab|friends.?tab|mall.?tab"]) {
            continue;
        }
        NSString *value = [[defaults[key] description] stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
        if (value.length > 300) {
            value = [[value substringToIndex:300] stringByAppendingString:@"…"];
        }
        [out appendFormat:@"%@ = %@\n", key, value];
    }
    [out appendString:@"\n"];
}

+ (NSString *)tabBarViewsReport {
    NSMutableString *out = [NSMutableString stringWithString:[self reportHeader:@"tab bar report"]];
    [out appendFormat:@"replace_shop_with_friends = %@ (applies from the next launch)\n\n", [[NSUserDefaults standardUserDefaults] boolForKey:@"replace_shop_with_friends"] ? @"YES" : @"NO"];
    [out appendString:@"== Tab items (shared instances) ==\n"];
    for (NSString *name in @[@"TTKTabBarHomepageItem", @"TTKTabBarFriendsItem", @"TTKTabBarMallItem", @"TTKTabBarShootItem", @"TTKTabBarInboxItem", @"TTKTabBarProfileItem", @"TTKTabBarDiscoverItem", @"TTKTabBarDramaTabItem", @"TTKTabBarCoinItem"]) {
        Class cls = NSClassFromString(name);
        id item = cls ? [self sharedInstanceOfClass:cls] : nil;
        if (!item) {
            [out appendFormat:@"%@: %@\n", name, cls ? @"(no shared instance)" : @"(class not in this TikTok)"];
            continue;
        }
        [out appendFormat:@"%@: itemType=%@", name, [self describeGetter:NSSelectorFromString(@"itemType") on:item]];
        if ([item respondsToSelector:NSSelectorFromString(@"enableSecondTabMallEntrance")]) {
            [out appendFormat:@" enableSecondTabMallEntrance=%@", [self describeGetter:NSSelectorFromString(@"enableSecondTabMallEntrance") on:item]];
        }
        [out appendString:@"\n"];
    }
    [out appendString:@"\n"];
    UIWindow *window = [self keyWindow];
    [self appendTabBarStateFrom:window.rootViewController to:out];
    [out appendString:@"== View controllers ==\n"];
    [self appendController:window.rootViewController depth:0 to:out];
    [out appendString:@"\n== Tab bar views ==\n"];
    [self appendTabBarViewsIn:window to:out];
    [out appendString:@"\n"];
    return out;
}

@end
