#import "TikTokHeaders.h"
#import "Settings/BHTestMode.h"
#import <objc/runtime.h>

NSSet<NSString *> *jailbreakPaths;

static void showConfirmation(void (^okHandler)(void)) {
  [%c(AWEUIAlertView) showAlertWithTitle:@"BHTikTok, Hi" description:@"Are you sure?" image:nil actionButtonTitle:@"Yes" cancelButtonTitle:@"No" actionBlock:^{
    okHandler();
  } cancelBlock:nil];
}

// HD downloads come from tikwm.com, a third-party service that receives the video's ID.
// Ask once before the first HD download and remember the answer.
static void withHDDownloadConsent(void (^proceed)(void)) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if ([defaults boolForKey:@"hd_download_consent"]) {
        proceed();
        return;
    }
    [%c(AWEUIAlertView) showAlertWithTitle:@"Download HD Video" description:@"HD videos are downloaded through tikwm.com, a third-party service that will receive this video's ID. Continue?" image:nil actionButtonTitle:@"Continue" cancelButtonTitle:@"Cancel" actionBlock:^{
        [defaults setBool:YES forKey:@"hd_download_consent"];
        proceed();
    } cancelBlock:nil];
}

// The @handle. 48.1.0: socialName returns the display name when TIKTOKRegionManager isInRegions:
// matches TikTok's list, so it is not reliable. uniqueIDForShow is customID, or shortID if that is empty.
static NSString *BHUsernameForUser(AWEUserModel *user) {
    if (user == nil) return nil;
    NSString *name = nil;
    if ([user respondsToSelector:@selector(uniqueIDForShow)]) name = [user uniqueIDForShow];
    if (![name isKindOfClass:[NSString class]] || name.length == 0) {
        name = [user respondsToSelector:@selector(customID)] ? user.customID : nil;
    }
    if (![name isKindOfClass:[NSString class]] || name.length == 0) name = user.socialName;
    return [name isKindOfClass:[NSString class]] && name.length > 0 ? name : nil;
}

static void showDownloadFailure(NSError *error) {
    [%c(AWEUIAlertView) showAlertWithTitle:@"Download failed" description:error.localizedDescription ?: @"Unknown error" image:nil actionButtonTitle:@"OK" cancelButtonTitle:nil actionBlock:nil cancelBlock:nil];
}

// ---------------------------------------------------------------------------------------------
// 48.1.0 features: local stores for "Hide Videos You've Seen" and "Resume Where You Left Off".
// Both live in NSUserDefaults on this device only and are written in batches, plus when TikTok
// goes to the background.
// ---------------------------------------------------------------------------------------------
static NSString *const kBHSeenIDsKey = @"bh_seen_item_ids";
static NSString *const kBHResumeKey = @"bh_resume_positions";
static NSString *const kBHClearSeenNotification = @"com.bhttr.clear-seen-videos";
static const NSUInteger kBHSeenLimit = 5000;
static const NSUInteger kBHResumeLimit = 300;
static NSObject *gBHStoreLock;
static NSMutableOrderedSet<NSString *> *gBHSeenIDs;
static NSMutableOrderedSet<NSString *> *gBHResumeOrder;
static NSMutableDictionary<NSString *, NSNumber *> *gBHResumeTimes;
static NSUInteger gBHUnsavedChanges;

static void BHSaveLocalStores(void) {
    NSArray *seen = nil;
    NSMutableArray *resume = nil;
    @synchronized (gBHStoreLock) {
        if (gBHSeenIDs == nil) return;
        seen = gBHSeenIDs.array;
        resume = [NSMutableArray arrayWithCapacity:gBHResumeOrder.count];
        for (NSString *itemID in gBHResumeOrder) {
            NSNumber *time = gBHResumeTimes[itemID];
            if (time != nil) [resume addObject:@{@"id": itemID, @"t": time}];
        }
        gBHUnsavedChanges = 0;
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:seen forKey:kBHSeenIDsKey];
    [defaults setObject:resume forKey:kBHResumeKey];
}

static void BHLoadLocalStores(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gBHStoreLock = [NSObject new];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        gBHSeenIDs = [NSMutableOrderedSet orderedSet];
        for (id itemID in [defaults arrayForKey:kBHSeenIDsKey] ?: @[]) {
            if ([itemID isKindOfClass:[NSString class]]) [gBHSeenIDs addObject:itemID];
        }
        gBHResumeOrder = [NSMutableOrderedSet orderedSet];
        gBHResumeTimes = [NSMutableDictionary dictionary];
        for (id entry in [defaults arrayForKey:kBHResumeKey] ?: @[]) {
            if (![entry isKindOfClass:[NSDictionary class]]) continue;
            NSString *itemID = entry[@"id"];
            NSNumber *time = entry[@"t"];
            if ([itemID isKindOfClass:[NSString class]] && [time isKindOfClass:[NSNumber class]]) {
                [gBHResumeOrder addObject:itemID];
                gBHResumeTimes[itemID] = time;
            }
        }
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            BHSaveLocalStores();
        }];
        // posted by Settings > Feed > Clear Seen Videos
        [center addObserverForName:kBHClearSeenNotification object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) {
            @synchronized (gBHStoreLock) { [gBHSeenIDs removeAllObjects]; }
            BHSaveLocalStores();
        }];
    });
}

static void BHNoteStoreChange(void) {
    BOOL save = NO;
    @synchronized (gBHStoreLock) { save = ++gBHUnsavedChanges >= 10; }
    if (save) BHSaveLocalStores();
}

static BOOL BHHasSeenItem(NSString *itemID) {
    if (![itemID isKindOfClass:[NSString class]] || itemID.length == 0) return NO;
    BHLoadLocalStores();
    @synchronized (gBHStoreLock) { return [gBHSeenIDs containsObject:itemID]; }
}

static void BHMarkItemSeen(NSString *itemID) {
    if (![itemID isKindOfClass:[NSString class]] || itemID.length == 0) return;
    BHLoadLocalStores();
    @synchronized (gBHStoreLock) {
        [gBHSeenIDs removeObject:itemID];
        [gBHSeenIDs addObject:itemID];
        while (gBHSeenIDs.count > kBHSeenLimit) [gBHSeenIDs removeObjectAtIndex:0];
    }
    BHNoteStoreChange();
}

static double BHResumeTimeForItem(NSString *itemID) {
    if (![itemID isKindOfClass:[NSString class]] || itemID.length == 0) return 0;
    BHLoadLocalStores();
    @synchronized (gBHStoreLock) { return [gBHResumeTimes[itemID] doubleValue]; }
}

static void BHSetResumeTimeForItem(NSString *itemID, double time) {
    if (![itemID isKindOfClass:[NSString class]] || itemID.length == 0) return;
    BHLoadLocalStores();
    @synchronized (gBHStoreLock) {
        [gBHResumeOrder removeObject:itemID];
        if (time > 0) {
            [gBHResumeOrder addObject:itemID];
            gBHResumeTimes[itemID] = @(time);
        } else {
            [gBHResumeTimes removeObjectForKey:itemID];
        }
        while (gBHResumeOrder.count > kBHResumeLimit) {
            [gBHResumeTimes removeObjectForKey:gBHResumeOrder.firstObject];
            [gBHResumeOrder removeObjectAtIndex:0];
        }
    }
    BHNoteStoreChange();
}

// two-letter region code -> flag emoji, or nil
static NSString *BHFlagEmoji(NSString *code) {
    if (![code isKindOfClass:[NSString class]] || code.length != 2) return nil;
    NSString *upper = code.uppercaseString;
    NSMutableString *flag = [NSMutableString string];
    for (NSUInteger i = 0; i < 2; i++) {
        unichar c = [upper characterAtIndex:i];
        if (c < 'A' || c > 'Z') return nil;
        uint32_t scalar = 0x1F1E6 + (c - 'A');
        NSString *part = [[NSString alloc] initWithBytes:&scalar length:4 encoding:NSUTF32LittleEndianStringEncoding];
        if (part == nil) return nil;
        [flag appendString:part];
    }
    return flag;
}

// Feed filter. The For You feed arrives through AWEFeedPbResponseSerializer as an
// AWEAwemeResponseModel, so only that list is filtered: profiles, links, search and DMs are untouched.
static BOOL BHIsShopVideo(AWEAwemeModel *model) {
    if ([model respondsToSelector:@selector(productData)] && [model productData] != nil) return YES;
    if ([model respondsToSelector:@selector(hasProductsOfVSA)] && [model hasProductsOfVSA]) return YES;
    return NO;
}

static BOOL BHIsAIVideo(AWEAwemeModel *model) {
    id info = [model respondsToSelector:@selector(aigcInfoModel)] ? [model aigcInfoModel] : nil;
    if ([info respondsToSelector:@selector(createByAI)] && [(TTKAIGCInfoModel *)info createByAI]) return YES;
    if ([info respondsToSelector:@selector(aigcLabelType)] && [(TTKAIGCInfoModel *)info aigcLabelType] > 0) return YES;
    id moderation = [model respondsToSelector:@selector(moderationAigcInfoModel)] ? [model moderationAigcInfoModel] : nil;
    if ([moderation respondsToSelector:@selector(moderationAigcLabelType)] && [(TTKModerationAIGCInfoModel *)moderation moderationAigcLabelType] > 0) return YES;
    if ([moderation respondsToSelector:@selector(hasLikelyAIEditedLabel)] && [(TTKModerationAIGCInfoModel *)moderation hasLikelyAIEditedLabel]) return YES;
    return NO;
}

static void BHFilterFeedResponse(id response) {
    BOOL hideShop = [BHIManager feedHideShop], hideAI = [BHIManager feedHideAI], hideSeen = [BHIManager feedHideSeen];
    if (!hideShop && !hideAI && !hideSeen) return;
    if (![response respondsToSelector:@selector(awemeList)] || ![response respondsToSelector:@selector(setAwemeList:)]) return;
    NSArray *list = [(AWEAwemeResponseModel *)response awemeList];
    if (![list isKindOfClass:[NSArray class]] || list.count == 0) return;
    Class awemeClass = %c(AWEAwemeModel);
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:list.count];
    NSUInteger shop = 0, ai = 0, seen = 0;
    for (id item in list) {
        if ([item isKindOfClass:awemeClass]) {
            AWEAwemeModel *model = item;
            if (hideShop && BHIsShopVideo(model)) { shop++; continue; }
            if (hideAI && BHIsAIVideo(model)) { ai++; continue; }
            if (hideSeen && BHHasSeenItem(model.itemID)) { seen++; continue; }
        }
        [kept addObject:item];
    }
    NSString *summary = [NSString stringWithFormat:@"page of %lu: removed %lu Shop, %lu AI, %lu seen", (unsigned long)list.count, (unsigned long)shop, (unsigned long)ai, (unsigned long)seen];
    if (kept.count == 0) {
        // an empty page can make the feed stop loading, so keep this one as it is
        BHTestNote(@"feed.filter", [summary stringByAppendingString:@" (would empty the page, so kept it)"]);
        return;
    }
    BHTestNote(@"feed.filter", summary);
    if (kept.count != list.count) [(AWEAwemeResponseModel *)response setAwemeList:kept];
}

static NSString *BHExactCount(NSInteger number) {
    static NSNumberFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        formatter = [NSNumberFormatter new];
        formatter.numberStyle = NSNumberFormatterDecimalStyle;
    });
    @synchronized (formatter) { return [formatter stringFromNumber:@(number)]; }
}

static id BHFilterComments(id comments) {
    if (![BHIManager commentFilter] || ![comments isKindOfClass:[NSArray class]]) return comments;
    NSArray<NSString *> *words = [BHIManager commentFilterWords];
    if (words.count == 0) return comments;
    Class commentClass = %c(AWECommentModel);
    NSMutableArray *kept = [NSMutableArray arrayWithCapacity:[comments count]];
    NSUInteger removed = 0;
    for (id comment in comments) {
        NSString *text = [comment isKindOfClass:commentClass] ? [(AWECommentModel *)comment content] : nil;
        BOOL hide = NO;
        if ([text isKindOfClass:[NSString class]]) {
            NSString *lower = text.lowercaseString;
            for (NSString *word in words) {
                if ([lower containsString:word]) { hide = YES; break; }
            }
        }
        if (hide) removed++; else [kept addObject:comment];
    }
    BHTestNote(@"comments.filter", [NSString stringWithFormat:@"hid %lu of %lu comments", (unsigned long)removed, (unsigned long)[comments count]]);
    return removed > 0 ? kept : comments;
}

// copied tiktok.com links: drop the query (sharer IDs, tracking). Only TikTok's own page hosts, so
// signed CDN download links keep their query. Short vm/vt links stay as they are.
static NSString *BHCleanTikTokLink(NSString *string) {
    if (![string isKindOfClass:[NSString class]] || string.length > 2048) return string;
    NSString *trimmed = [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSURLComponents *components = [NSURLComponents componentsWithString:trimmed];
    NSString *host = components.host.lowercaseString;
    if (components == nil || host == nil || components.query.length == 0) return string;
    if (![@[@"tiktok.com", @"www.tiktok.com", @"m.tiktok.com"] containsObject:host]) return string;
    components.query = nil;
    components.fragment = nil;
    return components.string ?: string;
}

%hook AppDelegate
- (_Bool)application:(UIApplication *)application didFinishLaunchingWithOptions:(id)arg2 {
    BH_HIT();
    %orig;
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"flex_enebaled"]) {
        [[%c(FLEXManager) performSelector:@selector(sharedManager)] performSelector:@selector(showExplorer)];
    }
    if (![[NSUserDefaults standardUserDefaults] objectForKey:@"BHTikTokFirstRun"]) {
        [[NSUserDefaults standardUserDefaults] setValue:@"BHTikTokFirstRun" forKey:@"BHTikTokFirstRun"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"hide_ads"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"download_button"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"remove_elements_button"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"show_porgress_bar"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"save_profile"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"copy_profile_information"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"extended_bio"];
        [[NSUserDefaults standardUserDefaults] setBool:true forKey:@"extendedComment"];
    }
    // Labs: re-apply A/B overrides through TikTok's own debug-override mock layer
    // (AWEABTestManager debugOverride_* API, verified present in MusicallyCore 46.5.0).
    // The %hook backstops below cover readers that bypass the mock layer.
    NSDictionary *abOverrides = [BHIManager abOverrides];
    if (abOverrides.count > 0) {
        [%c(AWEABTestManager) debugOverride_EnabledMock:YES];
        for (NSString *abKey in abOverrides) {
            [%c(AWEABTestManager) debugOverride_SetMockValue:abOverrides[abKey] forKey:abKey];
        }
    }
    [BHIManager cleanCache];
    return true;
}

static BOOL isAuthenticationShowed = FALSE;
- (void)applicationDidBecomeActive:(id)arg1 { BH_HIT(); // old app lock TODO: add face-id
  %orig;

  if ([BHIManager appLock] && !isAuthenticationShowed) {
    UIViewController *rootController = [[self window] rootViewController];
    SecurityViewController *securityViewController = [SecurityViewController new];
    securityViewController.modalPresentationStyle = UIModalPresentationOverFullScreen;
    [rootController presentViewController:securityViewController animated:YES completion:nil];
    isAuthenticationShowed = TRUE;
  }
}

- (void)applicationWillEnterForeground:(id)arg1 {
    BH_HIT();
  %orig;
  isAuthenticationShowed = FALSE;
}
%end

%hook TTKMediaSpeedControlService
- (void)setPlaybackRate:(CGFloat)arg1 {
    BH_HIT();
    // bug fix: with the toggle on but no speed picked yet, every rate change used to be
    // swallowed (no %orig on that path), freezing TikTok's own speed menu
    NSNumber *speed = [BHIManager selectedSpeed];
    if ([BHIManager speedEnabled] && speed != nil && ![speed isEqualToNumber:@1]) {
        return %orig([speed floatValue]);
    }
    return %orig;
}
%end

%hook AWEUserWorkCollectionViewCell
- (void)configWithModel:(id)arg1 isMine:(BOOL)arg2 { BH_HIT(); // Video like count & upload date lables
    %orig;
    if ([BHIManager videoLikeCount] || [BHIManager videoUploadDate]) {
        for (int i = 0; i < [[self.contentView subviews] count]; i ++) {
            UIView *j = [[self.contentView subviews] objectAtIndex:i];
            if (j.tag == 1001) {
                [j removeFromSuperview];
            } 
            else if (j.tag == 1002) {
                [j removeFromSuperview];
            }
        }

        AWEAwemeModel *model = [self model];
        AWEAwemeStatisticsModel *statistics = [model statistics];
        NSNumber *createTime = [model createTime];
        NSNumber *likeCount = [statistics diggCount];
        NSString *likeCountFormatted = [self formattedNumber:[likeCount integerValue]];
        NSString *formattedDate = [self formattedDateStringFromTimestamp:[createTime doubleValue]];

        UILabel *likeCountLabel = [UILabel new];
        likeCountLabel.text = likeCountFormatted;
        likeCountLabel.textColor = [UIColor whiteColor];
        likeCountLabel.font = [UIFont boldSystemFontOfSize:13.0];
        likeCountLabel.tag = 1001;
        [likeCountLabel setTranslatesAutoresizingMaskIntoConstraints:false];
        
        UIImageView *heartImage = [UIImageView new];
        heartImage.image = [UIImage systemImageNamed:@"heart"];
        heartImage.tintColor = [UIColor whiteColor];
        [heartImage setTranslatesAutoresizingMaskIntoConstraints:false];

        UILabel *uploadDateLabel = [UILabel new];
        uploadDateLabel.text = formattedDate;
        uploadDateLabel.textColor = [UIColor whiteColor];
        uploadDateLabel.font = [UIFont boldSystemFontOfSize:13.0];
        uploadDateLabel.tag = 1002;
        [uploadDateLabel setTranslatesAutoresizingMaskIntoConstraints:false];

        UIImageView *clockImage = [UIImageView new];
        clockImage.image = [UIImage systemImageNamed:@"clock"];
        clockImage.tintColor = [UIColor whiteColor];
        [clockImage setTranslatesAutoresizingMaskIntoConstraints:false];
        

        for (int i = 0; i < [[self.contentView subviews] count]; i ++) {
            UIView *j = [[self.contentView subviews] objectAtIndex:i];
            if (j.tag == 1001) {
                [j removeFromSuperview];
            } 
            else if (j.tag == 1002) {
                [j removeFromSuperview];
            }
        }
        if ([BHIManager videoLikeCount]) {
        [self.contentView addSubview:heartImage];
        [NSLayoutConstraint activateConstraints:@[
                [heartImage.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:110],
                [heartImage.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:4],
                [heartImage.widthAnchor constraintEqualToConstant:16],
                [heartImage.heightAnchor constraintEqualToConstant:16],
            ]];
        [self.contentView addSubview:likeCountLabel];
        [NSLayoutConstraint activateConstraints:@[
                [likeCountLabel.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:109],
                [likeCountLabel.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:23],
                [likeCountLabel.widthAnchor constraintEqualToConstant:200],
                [likeCountLabel.heightAnchor constraintEqualToConstant:16],
            ]];
        }
        if ([BHIManager videoUploadDate]) {
        [self.contentView addSubview:clockImage];
        [NSLayoutConstraint activateConstraints:@[
                [clockImage.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:128],
                [clockImage.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:4],
                [clockImage.widthAnchor constraintEqualToConstant:16],
                [clockImage.heightAnchor constraintEqualToConstant:16],
            ]];
        [self.contentView addSubview:uploadDateLabel];
        [NSLayoutConstraint activateConstraints:@[
                [uploadDateLabel.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:127],
                [uploadDateLabel.leadingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leadingAnchor constant:23],
                [uploadDateLabel.widthAnchor constraintEqualToConstant:200],
                [uploadDateLabel.heightAnchor constraintEqualToConstant:16],
            ]];
        }
    }
}
%new - (NSString *)formattedNumber:(NSInteger)number {

    if (number >= 1000000) {
        return [NSString stringWithFormat:@"%.1fm", number / 1000000.0];
    } else if (number >= 1000) {
        return [NSString stringWithFormat:@"%.1fk", number / 1000.0];
    } else {
        return [NSString stringWithFormat:@"%ld", (long)number];
    }

}
%new - (NSString *)formattedDateStringFromTimestamp:(NSTimeInterval)timestamp {

    NSDate *date = [NSDate dateWithTimeIntervalSince1970:timestamp];
    NSDateFormatter *dateFormatter = [[NSDateFormatter alloc] init];
    dateFormatter.dateFormat = @"dd.MM.yy"; 
    return [dateFormatter stringFromDate:date];

}
%end

%hook TTKProfileRootView
- (void)layoutSubviews { BH_HIT(); // Video count
    %orig;
    if ([BHIManager profileVideoCount]){
        TTKProfileOtherViewController *rootVC = [self yy_viewController];
        AWEUserModel *user = [rootVC user];
        NSNumber *userVideoCount = [user visibleVideosCount];
        // bug fix: reuse one tagged label instead of adding a new one on every layout pass
        UILabel *userVideoCountLabel = (UILabel *)[self viewWithTag:1003];
        if (userVideoCount){
            if (![userVideoCountLabel isKindOfClass:[UILabel class]]) {
                userVideoCountLabel = [[UILabel alloc] initWithFrame:CGRectMake(0,2,100,20.5)];
                userVideoCountLabel.tag = 1003;
                userVideoCountLabel.font = [UIFont systemFontOfSize:9.0];
                [self addSubview:userVideoCountLabel];
            }
            userVideoCountLabel.text = [NSString stringWithFormat:@"Video Count: %@", userVideoCount];
        } else {
            [userVideoCountLabel removeFromSuperview];
        }
    } else {
        [[self viewWithTag:1003] removeFromSuperview];
    }
}

// copy profile information (46.5.0: TIKTOKProfileHeaderView was removed by TikTok,
// so the long-press gesture now lives on the profile root view)
- (id)initWithFrame:(CGRect)frame {
    BH_HIT();
    self = %orig;
    if ([BHIManager profileCopy]) {
        [self addHandleLongPress];
    }
    return self;
}
%new - (void)addHandleLongPress {
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.5;
    [self addGestureRecognizer:longPress];
}
%new - (void)handleLongPress:(UILongPressGestureRecognizer *)sender {
    if (sender.state == UIGestureRecognizerStateBegan) {
        id rootVC = [self yy_viewController];
        if (![rootVC respondsToSelector:@selector(user)]) { return; }
        AWEUserModel *user = [rootVC user];
        if (!user) { return; }
        NSString *profileInfo = [NSString stringWithFormat:@"Nickname: %@\nUsername: @%@\nFollowers: %@\nFollowing: %@\nBio: %@", user.nickname ?: @"", BHUsernameForUser(user) ?: @"", [user followerCount] ?: @0, [user followingCount] ?: @0, user.signature ?: @""];
        [%c(AWEUIAlertView) showAlertWithTitle:@"Copy profile information" description:@"Do you want to copy profile information to clipboard?" image:nil actionButtonTitle:@"Yes" cancelButtonTitle:@"No" actionBlock:^{
            UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
            pasteboard.string = profileInfo;
        } cancelBlock:nil];
    }
}
%end

%hook BDImageView
%property (nonatomic, assign) BOOL bhLongPressAdded;
- (void)layoutSubviews { BH_HIT(); // Profile save
    %orig;
    // bug fix: add the gesture once, not on every layout pass
    if ([BHIManager profileSave] && !self.bhLongPressAdded) {
        [self addHandleLongPress];
        self.bhLongPressAdded = YES;
    }
}
%new - (void)addHandleLongPress {
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.3;
    [self addGestureRecognizer:longPress];
}
%new - (void)handleLongPress:(UILongPressGestureRecognizer *)sender {
    if (sender.state == UIGestureRecognizerStateBegan && [BHIManager profileSave]) {
        [%c(AWEUIAlertView) showAlertWithTitle:@"Save profile image" description:@"Do you want to save this image" image:nil actionButtonTitle:@"Yes" cancelButtonTitle:@"No" actionBlock:^{
            UIImageWriteToSavedPhotosAlbum([self bd_baseImage], self, @selector(image:didFinishSavingWithError:contextInfo:), nil);
  } cancelBlock:nil];
    }
}
%new - (void)image:(UIImage *)image didFinishSavingWithError:(NSError *)error contextInfo:(void *)contextInfo {
    if (error) {
        NSLog(@"Error saving image: %@", error.localizedDescription);
    } else {
        NSLog(@"Image successfully saved to Photos app");
    }
}
%end

%hook AWEUserNameLabel // fake verification
- (void)layoutSubviews {
    BH_HIT();
    %orig;
    if ([self.yy_viewController isKindOfClass:(%c(TTKProfileHomeViewController))] && [BHIManager fakeVerified]) {
        [self addVerifiedIcon:true];
    }
}
%end

%hook TTTAttributedLabel // copy profile decription
%property (nonatomic, assign) BOOL bhLongPressAdded;
- (void)layoutSubviews {
    BH_HIT();
    %orig;
    // bug fix: add the gesture once, not on every layout pass
    if ([BHIManager profileCopy] && !self.bhLongPressAdded){
        [self addHandleLongPress];
        self.bhLongPressAdded = YES;
    }
}
%new - (void)addHandleLongPress {
    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    longPress.minimumPressDuration = 0.3;
    [self addGestureRecognizer:longPress];
}
%new - (void)handleLongPress:(UILongPressGestureRecognizer *)sender {
    if (sender.state == UIGestureRecognizerStateBegan && [BHIManager profileCopy]) {
        NSString *profileDescription = [self text];
        [%c(AWEUIAlertView) showAlertWithTitle:@"Copy bio" description:@"Do you want to copy this text to clipboard" image:nil actionButtonTitle:@"Yes" cancelButtonTitle:@"No" actionBlock:^{
             if (profileDescription) {
                                                                    UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
                                                                    pasteboard.string = profileDescription;
                                                                }
  } cancelBlock:nil];
    }
}
%end

static void openTweakSettings(void) {
    UIViewController *top = topMostController();
    // already showing: don't stack a second copy on top
    if ([top.navigationController.viewControllers.firstObject isKindOfClass:[ViewController class]]) {
        return;
    }
    UINavigationController *BHTikTokSettings = [[UINavigationController alloc] initWithRootViewController:[[ViewController alloc] init]];
    [top presentViewController:BHTikTokSettings animated:true completion:nil];
}

// Fallback way into the tweak settings that does not depend on TikTok's settings screen
// (whose private structure changes between versions): a three-finger long press anywhere.
@interface BHSettingsLongPressGesture : UILongPressGestureRecognizer <UIGestureRecognizerDelegate>
@end
@implementation BHSettingsLongPressGesture
- (instancetype)init {
    self = [super initWithTarget:self action:@selector(handlePress:)];
    if (self) {
        self.numberOfTouchesRequired = 3;
        self.minimumPressDuration = 0.5;
        self.cancelsTouchesInView = NO;
        self.delegate = self;
    }
    return self;
}
- (void)handlePress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        openTweakSettings();
    }
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer {
    return YES;
}
@end

%hook UIWindow
- (void)becomeKeyWindow {
    BH_HIT();
    %orig;
    for (UIGestureRecognizer *gesture in self.gestureRecognizers) {
        if ([gesture isKindOfClass:[BHSettingsLongPressGesture class]]) {
            return;
        }
    }
    [self addGestureRecognizer:[BHSettingsLongPressGesture new]];
}
%end

%hook TTKSettingsBaseCellPlugin
- (void)didSelectItemAtIndex:(NSInteger)index {
    BH_HIT();
    if ([self.itemModel.identifier isEqualToString:@"bhtiktok_settings"]) {
        openTweakSettings();
    } else {
        return %orig;
    }
}
%end

%hook AWESettingsNormalSectionViewModel
%property (nonatomic, strong) TTKSettingsBaseCellPlugin *bhtiktokCell;

// bug fix: the settings row used to be inserted once in viewDidLoad, but TikTok rebuilds the
// section's models array asynchronously afterwards, wiping it. Injecting in the modelsArray
// getter instead makes the row self-healing across every rebuild (with dedupe + cached cell).
- (NSArray *)modelsArray {
    BH_HIT();
    NSArray *orig = %orig;
    // match the Account section by identifier, or by its header title in case the identifier
    // changes between TikTok versions (respondsToSelector: guards against renamed properties)
    BOOL isAccountSection = [self respondsToSelector:@selector(sectionIdentifier)] && [self.sectionIdentifier isEqualToString:@"account"];
    if (!isAccountSection && [self respondsToSelector:@selector(sectionHeaderTitle)]) {
        // nil-safe: messaging a nil title would return 0 == NSOrderedSame
        isAccountSection = [[self.sectionHeaderTitle lowercaseString] isEqualToString:@"account"];
    }
    if (!isAccountSection) {
        return orig;
    }
    for (id model in orig) {
        if ([model isKindOfClass:%c(TTKSettingsBaseCellPlugin)]) {
            TTKSettingsBaseCellPlugin *plugin = (TTKSettingsBaseCellPlugin *)model;
            if ([plugin.itemModel.identifier isEqualToString:@"bhtiktok_settings"]) {
                return orig;
            }
        }
    }
    if (!self.bhtiktokCell) {
        TTKSettingsBaseCellPlugin *BHTikTokSettingsPluginCell = [[%c(TTKSettingsBaseCellPlugin) alloc] initWithPluginContext:self.context];

        AWESettingItemModel *BHTikTokSettingsItemModel = [[%c(AWESettingItemModel) alloc] initWithIdentifier:@"bhtiktok_settings"];
        [BHTikTokSettingsItemModel setTitle:@"BHTikTok++ settings"];
        [BHTikTokSettingsItemModel setDetail:@"BHTikTok++ settings"];
        [BHTikTokSettingsItemModel setIconImage:[UIImage systemImageNamed:@"gear"]];
        [BHTikTokSettingsItemModel setType:99];

        [BHTikTokSettingsPluginCell setItemModel:BHTikTokSettingsItemModel];
        self.bhtiktokCell = BHTikTokSettingsPluginCell;
    }
    NSMutableArray *modified = [orig mutableCopy];
    [modified insertObject:self.bhtiktokCell atIndex:0];
    return [modified copy];
}
%end

%hook SparkViewController // alwaysOpenSafari
- (void)viewWillAppear:(BOOL)animated {
    BH_HIT();
    if (![BHIManager alwaysOpenSafari]) {
        return %orig;
    }
    
    // NSURL *url = self.originURL;
    NSURLComponents *components = [NSURLComponents componentsWithURL:self.originURL resolvingAgainstBaseURL:NO];
    NSString *searchParameter = @"url";
    NSString *searchValue = nil;
    
    for (NSURLQueryItem *queryItem in components.queryItems) {
        if ([queryItem.name isEqualToString:searchParameter]) {
            searchValue = queryItem.value;
            break;
        }
    }
    
    // In-app browser is used for two-factor authentication with security key,
    // login will not complete successfully if it's redirected to Safari
    // if ([urlStr containsString:@"twitter.com/account/"] || [urlStr containsString:@"twitter.com/i/flow/"]) {
    //     return %orig;
    // }

    if (searchValue) {
        [[UIApplication sharedApplication] openURL:[NSURL URLWithString:searchValue] options:@{} completionHandler:nil];
        [self didTapCloseButton];
    } else {
        return %orig;
    }
}
%end

%hook CTCarrier // changes country 
- (NSString *)mobileCountryCode {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"mcc"];
        }
        return %orig;
    }
    return %orig;
}

- (void)setIsoCountryCode:(NSString *)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}

- (NSString *)isoCountryCode {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}

- (NSString *)mobileNetworkCode {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"mnc"];
        }
        return %orig;
    }
    return %orig;
}
%end
%hook TTKStoreRegionService
- (id)storeRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (id)getStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (void)setStoreRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig([selectedRegion[@"code"] lowercaseString]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
%end
%hook TIKTOKRegionManager
+ (NSString *)systemRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
+ (id)region {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
+ (id)mccmnc {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [NSString stringWithFormat:@"%@%@", selectedRegion[@"mcc"], selectedRegion[@"mnc"]];
        }
        return %orig;
    }
    return %orig;
}
+ (id)storeRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
+ (id)currentRegionV2 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
+ (id)localRegion {
    BH_HIT();
        if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}

%end

// 46.5.0: belt-and-braces coverage for the newer store-region managers found in the 46.5.0
// binary. Same spoofing pattern as the other region hooks; any selector a class does not
// actually implement simply fails to hook (harmless no-op).
%hook TTKStoreRegionManager
- (id)storeRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (void)setStoreRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig([selectedRegion[@"code"] lowercaseString]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
- (id)getStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (id)getStoreRegionUpperCase {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (id)appStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setAppStoreRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
- (id)appSettingStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (id)userStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (id)ttStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (id)individualAccountStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setIndividualAccountStoreRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
%end

%hook TTRegionManager
- (id)region {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
- (id)systemRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (id)localRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (id)currentAppRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setCurrentAppRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
- (id)storeRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (void)setStoreRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig([selectedRegion[@"code"] lowercaseString]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
- (id)getStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (id)appStoreRegion {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setAppStoreRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
%end

// 46.5.0: surface TikTok's hidden official account-region-change entry (PNSChangeRegion SDK).
// Hook targets verified by walking the ObjC metadata of MusicallyCore (46.5.0): the gates are
// ObjC properties on these exact classes. (Earlier attempts hooked TTK* manager names, which are
// pure Swift classes invisible to objc_getClass — those hooks were silent no-ops.)
// The server still validates the actual migration (IP/eligibility/cooldown); this only reveals the UI.
%hook PNSChangeRegionSettingsModel
- (BOOL)isChangeRegionEnabled {
    BH_HIT();
    if ([BHIManager showRegionChangeOption]) {
        return YES;
    }
    return %orig;
}
%end

%hook PNSChangeRegionSettingsModelV2
- (BOOL)isChangeRegionEnabled {
    BH_HIT();
    if ([BHIManager showRegionChangeOption]) {
        return YES;
    }
    return %orig;
}
%end

%hook PNSChangeRegionCountryModelV2
- (BOOL)hasEntranceShowInfo {
    BH_HIT();
    if ([BHIManager showRegionChangeOption]) {
        return YES;
    }
    return %orig;
}
- (NSInteger)entranceShowType {
    BH_HIT();
    if ([BHIManager showRegionChangeOption]) {
        NSInteger orig = %orig;
        return orig == 0 ? 1 : orig;
    }
    return %orig;
}
%end

// 46.5.0: TTKPassportAppStoreRegionModel was removed by TikTok (replaced by PNSAppStoreRegion*
// network response DTOs, which are not consulted for region). Region spoofing remains covered by
// the CTCarrier / TTKStoreRegionService / TIKTOKRegionManager / ATSRegionCacheManager /
// TTKStoreRegionModel / TTInstallIDManager / BDInstallGlobalConfig hooks in this file.

// "Spoof Time Zone & Locale" (Region page): TikTok reports the device time zone and locale region
// to its servers next to the carrier/store region, so a spoofed region with the real time zone
// (e.g. Asia/Manila) is inconsistent. Values are computed once in %ctor, before these hooks exist,
// so the hooks never call back into NSUserDefaults/NSLocale. Read at launch: restart to apply.
static NSTimeZone *gSpoofTimeZone;
static NSLocale *gSpoofLocale;
static NSArray<NSString *> *gSpoofPreferredLanguages;

static void BHPrepareTimeZoneLocaleSpoof(void) {
    NSDictionary *region = [BHIManager selectedRegion];
    NSString *code = region[@"code"];
    if (![BHIManager regionChangingEnabled] || ![BHIManager spoofTimeZoneLocale] || code.length != 2) {
        return;
    }
    NSString *zoneName = [BHIManager timeZoneNameForRegionCode:code];
    gSpoofTimeZone = zoneName ? [NSTimeZone timeZoneWithName:zoneName] : nil;

    // keep the user's languages, only swap the region part: en-US -> en-GB
    NSMutableArray<NSString *> *languages = [NSMutableArray array];
    for (NSString *language in [NSLocale preferredLanguages]) {
        NSMutableDictionary *components = [[NSLocale componentsFromLocaleIdentifier:language] mutableCopy];
        components[NSLocaleCountryCode] = code;
        [languages addObject:[[NSLocale localeIdentifierFromComponents:components] stringByReplacingOccurrencesOfString:@"_" withString:@"-"]];
    }
    gSpoofPreferredLanguages = languages.count > 0 ? languages : nil;

    NSMutableDictionary *localeComponents = [[NSLocale componentsFromLocaleIdentifier:[NSLocale currentLocale].localeIdentifier] mutableCopy];
    localeComponents[NSLocaleCountryCode] = code;
    gSpoofLocale = [NSLocale localeWithLocaleIdentifier:[NSLocale localeIdentifierFromComponents:localeComponents]];
}

%hook NSTimeZone
+ (NSTimeZone *)localTimeZone {
    BH_HIT();
    return gSpoofTimeZone ?: %orig;
}
+ (NSTimeZone *)systemTimeZone {
    BH_HIT();
    return gSpoofTimeZone ?: %orig;
}
+ (NSTimeZone *)defaultTimeZone {
    BH_HIT();
    return gSpoofTimeZone ?: %orig;
}
%end

%hook NSLocale
+ (NSLocale *)currentLocale {
    BH_HIT();
    return gSpoofLocale ?: %orig;
}
+ (NSLocale *)autoupdatingCurrentLocale {
    BH_HIT();
    return gSpoofLocale ?: %orig;
}
+ (NSArray<NSString *> *)preferredLanguages {
    BH_HIT();
    return gSpoofPreferredLanguages ?: %orig;
}
%end

%hook ATSRegionCacheManager
- (id)getRegion {
    BH_HIT();
 if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (id)storeRegionFromCache {
    BH_HIT();
 if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (id)storeRegionFromTTNetNotification:(id)arg1 {
    BH_HIT();
 if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
- (void)setRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig([selectedRegion[@"code"] lowercaseString]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
- (id)region {
    BH_HIT();
 if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return [selectedRegion[@"code"] lowercaseString];
        }
        return %orig;
    }
    return %orig;
}
%end

%hook TTKStoreRegionModel
- (id)storeRegion {
    BH_HIT();
 if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setStoreRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
%end

// 48.1.0: server-facing region values.
// Ghidra decompile of -[AWENetworkCommonParamUtilites buildDynamicCommonParamsWithAuthStatus:]
// shows the region values sent with every request come from places the hooks above never touch:
//   account_region = currentUser.passport_region, else [TTNetworkManager shareInstance].userRegion
//   residence      = AWEStorage "User_Residence_Region", else setting "region_of_residence"
//   current_region = server setting via -[AWEBaseSettings stringForKeyPath:defaultValue:]
// +[TIKTOKRegionManager currentRegionV2] also prefers the server setting "priority_region".
// The hooks below cover those sources and rewrite the finished parameter dictionaries.
// Not covered: TTNet's C++ layer still sends the store-region cookies and the x-tt-store-region
// header that the server set; Objective-C hooks cannot reach that code.

static NSString *BHSpoofRegionCode(void) {
    if (![BHIManager regionChangingEnabled]) return nil;
    NSDictionary *selectedRegion = [BHIManager selectedRegion];
    id code = selectedRegion[@"code"];
    return ([code isKindOfClass:[NSString class]] && [code length] > 0) ? code : nil;
}

// keep the case TikTok used for each value (some parameters are lowercase)
static NSString *BHRegionLikeOriginal(NSString *code, id original) {
    if ([original isKindOfClass:[NSString class]] && [original length] > 0 &&
        [original isEqualToString:[original lowercaseString]]) {
        return [code lowercaseString];
    }
    return [code uppercaseString];
}

static id BHPatchRegionParams(id params) {
    NSString *code = BHSpoofRegionCode();
    if (code == nil && BHTestModeActive()) {
        BHTestNote(@"region.params", @"not changed: region changing is off or no region is picked");
    }
    if (code == nil || ![params isKindOfClass:[NSDictionary class]]) return params;
    static NSArray<NSString *> *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[@"account_region", @"residence", @"current_region", @"region", @"sys_region",
                 @"carrier_region", @"op_region", @"store_region"];
    });
    BOOL isMutable = [params isKindOfClass:[NSMutableDictionary class]];
    NSMutableDictionary *patched = isMutable ? (NSMutableDictionary *)params : [params mutableCopy];
    NSMutableArray<NSString *> *changes = BHTestModeActive() ? [NSMutableArray array] : nil;
    for (NSString *key in keys) {
        id value = patched[key];
        if (value != nil) { // only replace values TikTok already sends; never add new keys
            patched[key] = BHRegionLikeOriginal(code, value);
            [changes addObject:[NSString stringWithFormat:@"%@ %@->%@", key, value, patched[key]]];
        }
    }
    if (changes != nil) {
        BHTestNote(@"region.params", changes.count ? [changes componentsJoinedByString:@", "]
                                                    : @"no region keys in this parameter set");
    }
    return isMutable ? patched : [patched copy];
}

%hook AWENetworkCommonParamUtilites
+ (id)commonParameters {
    BH_HIT();
    id params = %orig;
    return BHPatchRegionParams(params);
}
+ (id)commonParametersForURLString:(id)urlString { BH_HIT(); // TTNet asks for params per URL here
    id params = %orig;
    return BHPatchRegionParams(params);
}
- (id)commonParams {
    BH_HIT();
    id params = %orig;
    return BHPatchRegionParams(params);
}
- (id)commonParamsForURLString:(id)urlString {
    BH_HIT();
    id params = %orig;
    return BHPatchRegionParams(params);
}
- (id)buildDynamicCommonParamsWithAuthStatus:(NSInteger)authStatus {
    BH_HIT();
    id params = %orig;
    return BHPatchRegionParams(params);
}
%end

%hook TTNetworkManagerChromium
- (id)userRegion { BH_HIT(); // fallback for account_region; also read by TIKTOKRegionManager.storeRegion
    id original = %orig;
    NSString *code = BHSpoofRegionCode();
    return code ? BHRegionLikeOriginal(code, original) : original;
}
%end

%hook AWEBaseSettings
- (id)stringForKeyPath:(id)keyPath defaultValue:(id)defaultValue {
    BH_HIT();
    id original = %orig;
    NSString *code = BHSpoofRegionCode();
    if (code != nil && [keyPath isKindOfClass:[NSString class]] &&
        ([keyPath isEqualToString:@"current_region"] || [keyPath isEqualToString:@"region_of_residence"] ||
         [keyPath isEqualToString:@"priority_region"])) {
        return BHRegionLikeOriginal(code, original);
    }
    return original;
}
%end

%hook TTInstallIDManager
- (id)currentAppRegion {
    BH_HIT();
 if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setCurrentAppRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
%end

%hook BDInstallGlobalConfig
- (id)currentAppRegion {
    BH_HIT();
 if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return selectedRegion[@"code"];
        }
        return %orig;
    }
    return %orig;
}
- (void)setCurrentAppRegion:(id)arg1 {
    BH_HIT();
    if ([BHIManager regionChangingEnabled]) {
        if ([BHIManager selectedRegion]) {
            NSDictionary *selectedRegion = [BHIManager selectedRegion];
            return %orig(selectedRegion[@"code"]);
        }
        return %orig(arg1);
    }
    return %orig(arg1);
}
%end

%hook ACCCreationPublishAction
- (BOOL)is_open_hd {
    BH_HIT();
    if ([BHIManager uploadHD]) {
        return 1;
    }
    return %orig;
}
- (void)setIs_open_hd:(BOOL)arg1 {
    BH_HIT();
    if ([BHIManager uploadHD]) {
        %orig(1);
    }
    else {
        return %orig;
    }
}
- (BOOL)is_have_hd {
    BH_HIT();
    if ([BHIManager uploadHD]) {
        return 1;
    }
    return %orig;
}
- (void)setIs_have_hd:(BOOL)arg1 {
    BH_HIT();
    if ([BHIManager uploadHD]) {
        %orig(1);
    }
    else {
        return %orig;
    }
}

%end

%hook TTKCommentPanelViewController
- (void)viewDidLoad {
    BH_HIT();
    %orig;
    if ([BHIManager transparentCommnet]){
        UIView *commnetView = [self view];
        [commnetView setAlpha:0.90];
    }
}
%end

%hook AWEAwemeModel // no ads, show porgress bar
- (id)initWithDictionary:(id)arg1 error:(id *)arg2 {
    BH_HIT();
    id orig = %orig;
    return [BHIManager hideAds] && self.isAds ? nil : orig;
}
- (id)init {
    BH_HIT();
    id orig = %orig;
    return [BHIManager hideAds] && self.isAds ? nil : orig;
}

- (BOOL)progressBarDraggable {
    BH_HIT();
    return [BHIManager progressBar] || %orig;
}
- (BOOL)progressBarVisible {
    BH_HIT();
    return [BHIManager progressBar] || %orig;
}
- (void)live_callInitWithDictyCategoryMethod:(id)arg1 {
    BH_HIT();
    if (![BHIManager disableLive]) {
        %orig;
    }
}
+ (id)liveStreamURLJSONTransformer {
    BH_HIT();
    if ([BHIManager disableLive]) {
        return nil;
    }
    return %orig;
}
+ (id)relatedLiveJSONTransformer {
    BH_HIT();
    if ([BHIManager disableLive]) {
        return nil;
    }
    return %orig;
}
+ (id)rawModelFromLiveRoomModel:(id)arg1 {
    BH_HIT();
    if ([BHIManager disableLive]) {
        return nil;
    }
    return %orig;
}
+ (id)aweLiveRoom_subModelPropertyKey {
    BH_HIT();
    if ([BHIManager disableLive]) {
        return nil;
    }
    return %orig;
}
%end

%hook AWEPlayInteractionWarningElementView
- (id)warningImage {
    BH_HIT();
    if ([BHIManager disableWarnings]) {
        return nil;
    }
    return %orig;
}
- (id)warningLabel {
    BH_HIT();
    if ([BHIManager disableWarnings]) {
        return nil;
    }
    return %orig;
}
%end

// 48.1.0: the feed sets the name via authorButton.authorLabel (AWEUserNameLabel).nameLabel, and
// AWEUserNameLabel now has a containerView, so the label is no longer exactly two levels below
// AWEPlayInteractionAuthorUserNameButton. Search a few levels up instead of assuming the depth.
static UIView *BHAuthorNameButtonAbove(UIView *view) {
    Class buttonClass = %c(AWEPlayInteractionAuthorUserNameButton);
    UIView *current = view.superview;
    for (int depth = 0; current != nil && depth < 5; depth++, current = current.superview) {
        if ([current isKindOfClass:buttonClass]) return current;
    }
    return nil;
}

// the video this name belongs to: the nearest view controller (or its parents) with an AWEAwemeModel
static AWEAwemeModel *BHAwemeModelForView(UIView *view) {
    UIViewController *controller = [view yy_viewController];
    for (int depth = 0; controller != nil && depth < 6; depth++, controller = controller.parentViewController) {
        if ([controller respondsToSelector:@selector(model)]) {
            id model = [(AWEFeedCellViewController *)controller model];
            if ([model isKindOfClass:%c(AWEAwemeModel)]) return model;
        }
    }
    return nil;
}

// creator's country: the author's account region (not where the video was uploaded, which
// "Upload Region" shows). TikTok doesn't always send it for other people's accounts.
static NSString *BHCreatorFlag(AWEUserModel *author) {
    for (NSString *selectorName in @[@"region", @"accountRegion", @"countryCode"]) {
        SEL selector = NSSelectorFromString(selectorName);
        if (![author respondsToSelector:selector]) continue;
        id value = ((id (*)(id, SEL))objc_msgSend)(author, selector);
        NSString *flag = BHFlagEmoji(value);
        if (flag != nil) return flag;
    }
    return nil;
}

%hook TUXLabel
- (void)setText:(NSString*)arg1 {
    BH_HIT();
    BOOL wantUsername = [BHIManager showUsername];
    BOOL wantCountry = [BHIManager creatorCountry];
    if ((wantUsername || wantCountry) && [arg1 isKindOfClass:[NSString class]]) {
        UIView *button = BHAuthorNameButtonAbove(self);
        if (button != nil) {
            AWEAwemeModel *model = BHAwemeModelForView(button);
            NSString *text = arg1;
            if (wantUsername) {
                NSString *username = BHUsernameForUser(model.author);
                if (username != nil) {
                    BHTestNote(@"username.feedLabel", [NSString stringWithFormat:@"showing \"%@\" instead of \"%@\"", username, arg1]);
                    text = username;
                } else {
                    BHTestNote(@"username.feedLabel", model == nil ? @"author button found, but no video model above it"
                                                                   : @"video model found, but the author has no username");
                }
            }
            if (wantCountry) {
                NSString *flag = BHCreatorFlag(model.author);
                BHTestNote(@"creator.country", flag != nil ? [NSString stringWithFormat:@"showing %@", flag]
                                                           : @"the author has no region in this video's data");
                if (flag != nil) text = [NSString stringWithFormat:@"%@ %@", text, flag];
            }
            if (text != arg1) {
                %orig(text);
                return;
            }
        }
    }
    %orig;
}
%end

%hook AWENewFeedTableViewController
- (BOOL)disablePullToRefreshGestureRecognizer {
    BH_HIT();
    if ([BHIManager disablePullToRefresh]){
        return 1;
    }
    return %orig;
}

%end

// auto play next video, stop looping, skip recommendations. TikTok 47.x replaced
// AWEPlayVideoPlayerController with TTKMediaVideoPlayerController (same container property and
// selectors), so both classes are hooked and share these helpers; whichever exists attaches.
static AWENewFeedTableViewController *BHFeedControllerForContainer(AWEAwemeBaseViewController *container) {
    UIViewController *parent = container.parentViewController;
    return [parent isKindOfClass:%c(AWENewFeedTableViewController)] ? (AWENewFeedTableViewController *)parent : nil;
}

// returns YES when it scrolled to the next video instead of letting the current one loop
static BOOL BHAutoPlayNextInsteadOfLooping(AWEAwemeBaseViewController *container) {
    AWENewFeedTableViewController *feed = BHFeedControllerForContainer(container);
    if ([BHIManager autoPlay] && feed) {
        [feed scrollToNextVideo];
        return YES;
    }
    return NO;
}

static void BHSkipRecommendationCardIfNeeded(AWEAwemeBaseViewController *container) {
    AWENewFeedTableViewController *feed = BHFeedControllerForContainer(container);
    if ([BHIManager skipRecommendations] && feed && [[feed currentAweme] isUserRecommendBigCard]) {
        [feed scrollToNextVideo];
    }
}

%hook AWEPlayVideoPlayerController // auto play next video and stop looping video
- (void)playerWillLoopPlaying:(id)arg1 {
    BH_HIT();
    if (BHAutoPlayNextInsteadOfLooping(self.container)) {
        return;
    }
    %orig;
}
- (BOOL)loop {
    BH_HIT();
    if ([BHIManager stopPlay]) {
        return 0;
    }
    return %orig; 
}
- (void)setLoop:(BOOL)arg1 {
    BH_HIT();
    if ([BHIManager stopPlay]) {
        %orig(0);
    }else {
        %orig;
    }
}
%end

%hook AWEMaskInfoModel // Disable Unsensitive Content
- (BOOL)showMask {
    BH_HIT();
    if ([BHIManager disableUnsensitive]) {
        return 0;
    }
    return %orig;
}
- (void)setShowMask:(BOOL)arg1 {
    BH_HIT();
    if ([BHIManager disableUnsensitive]) {
        %orig(0);
    }
    else {
        %orig;
    }
}
%end

%hook NSNotificationCenter // bypass screenshot detection (feature #4)
// TikTok registers its screenshot handlers (live/chat detection, "share this screenshot"
// popup) via UIApplicationUserDidTakeScreenshotNotification. Blocking the registration
// means those handlers never fire: no detection toasts, no share popup, app-wide.
- (void)addObserver:(id)observer selector:(SEL)selector name:(NSString *)name object:(id)object {
    BH_HIT();
    if ([BHIManager disableScreenshotDetection] && [name isEqualToString:@"UIApplicationUserDidTakeScreenshotNotification"]) {
        return;
    }
    %orig;
}
- (id)addObserverForName:(id)name object:(id)object queue:(id)queue usingBlock:(id)block {
    BH_HIT();
    if ([BHIManager disableScreenshotDetection] && [name isEqualToString:@"UIApplicationUserDidTakeScreenshotNotification"]) {
        return nil;
    }
    return %orig;
}
%end

%hook AWEIMMessageReadComponent // ghost mode: read receipts (feature #2)
// stops the "mark as read" sync to TikTok's servers; messages still appear read locally
- (void)p_markReadSyncToServerWithMessage:(id)arg1 {
    BH_HIT();
    if ([BHIManager ghostReadReceipts]) {
        return;
    }
    %orig;
}
%end

%hook AWEIMMessageDataController // ghost mode: read receipts (belt-and-braces, same selector)
- (void)p_markReadSyncToServerWithMessage:(id)arg1 {
    BH_HIT();
    if ([BHIManager ghostReadReceipts]) {
        return;
    }
    %orig;
}
%end

%hook TIMInputStatusManager // ghost mode: typing indicators (feature #2)
// blocks the input-status ("typing...") signal at the IM SDK layer
- (void)sendInputStatusWithConversationID:(id)arg1 inputStatus:(long long)arg2 {
    BH_HIT();
    if ([BHIManager ghostTyping]) {
        return;
    }
    %orig;
}
%end

%hook AWEAwemeACLItem // remove default watermark
- (void)setWatermarkType:(NSUInteger)arg1 {
    BH_HIT();
    if ([BHIManager removeWatermark]){
        %orig(1);
    }
    else { 
        %orig;
    }
    
}
- (NSUInteger)watermarkType {
    BH_HIT();
    if ([BHIManager removeWatermark]){
        return 1;
    }
    return %orig;
}
%end

// Follow confirmation (48.1.0). -[UIButton _onTouchUpInside] no longer exists, so hook TikTok's
// own follow actions instead (language-independent):
//   profile: main Follow button, the new profile component (followFrom: -> followBySource:) and the
//            navigation bar button (onFollowBtnClick -> followFrom:) all call relationBtnClicked:source:
//   lists:   search results, follower lists and suggestions use TTKRelationButtonViewModel follow
//   feed:    AWEPlayInteractionUserAvatarElement onFollowViewClicked: below
%hook TIKTOKProfileCTARelationItem
- (void)relationBtnClicked:(id)button source:(NSInteger)source {
    BH_HIT();
    AWEUserModel *user = [self respondsToSelector:@selector(user)] ? [self user] : nil;
    BOOL notFollowing = user == nil || ![user respondsToSelector:@selector(followStatus)] || user.followStatus == 0;
    if ([BHIManager followConfirmation] && notFollowing) {
        BHTestNote(@"follow.profile", @"asked before following from a profile");
        showConfirmation(^(void) {
            %orig;
        });
        return;
    }
    %orig;
}
%end
%hook TTKRelationButtonViewModel
- (void)follow {
    BH_HIT();
    if ([BHIManager followConfirmation]) {
        BHTestNote(@"follow.list", @"asked before following from a list or search result");
        showConfirmation(^(void) {
            %orig;
        });
        return;
    }
    %orig;
}
%end
%hook AWEPlayInteractionUserAvatarElement
- (void)onFollowViewClicked:(id)sender {
    BH_HIT();
    if ([BHIManager followConfirmation]) {
        showConfirmation(^(void) {
            %orig;
        });
    } else {
        return %orig;
    }
}
%end

%hook TTKProfileBaseComponentModel // Fake Followers, Fake Following and FakeVerified.

- (NSDictionary *)bizData {
    BH_HIT();
	if ([BHIManager fakeChangesEnabled]) {
		NSDictionary *originalData = %orig;
		NSMutableDictionary *modifiedData = [originalData mutableCopy];
		
		NSNumber *fakeFollowingCount = [self numberFromUserDefaultsForKey:@"following_count"];
		NSNumber *fakeFollowersCount = [self numberFromUserDefaultsForKey:@"follower_count"];
		
		if ([self.componentID isEqualToString:@"relation_info_follower"]) {
			modifiedData[@"follower_count"] = fakeFollowersCount ?: @0; 
		} else if ([self.componentID isEqualToString:@"relation_info_following"]) {
			modifiedData[@"following_count"] = fakeFollowingCount ?: @0; 
			modifiedData[@"formatted_number"] = [self formattedStringFromNumber:fakeFollowingCount ?: @0];
		} 
		return [modifiedData copy];
	}
	return %orig;
}

- (NSArray *)components {
    BH_HIT();
	if ([BHIManager fakeVerified]) {
		NSArray *originalComponents = %orig;
		if ([self.componentID isEqualToString:@"user_account_base_info"] && originalComponents.count == 1) {
			NSMutableArray *modifiedComponents = [originalComponents mutableCopy];
			TTKProfileBaseComponentModel *fakeVerify = [%c(TTKProfileBaseComponentModel) new];
			fakeVerify.componentID = @"user_account_verify";
			fakeVerify.name = @"user_account_verify";
			[modifiedComponents addObject:fakeVerify];
			return [modifiedComponents copy];
		}
	}
	return %orig;
}

%new - (NSNumber *)numberFromUserDefaultsForKey:(NSString *)key {
    NSString *stringValue = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    return (stringValue.length > 0) ? @([stringValue doubleValue]) : @0; 
}

%new - (NSString *)formattedStringFromNumber:(NSNumber *)number {
    if (!number) return @"0"; 

    double value = [number doubleValue];
    if (value == 0) return @"0"; 

    NSString *formattedString;
    if (value >= 1e9) {
        formattedString = [NSString stringWithFormat:@"%.1fB", value / 1e9];
    } else if (value >= 1e6) {
        formattedString = [NSString stringWithFormat:@"%.1fM", value / 1e6];
    } else if (value >= 1e3) {
        formattedString = [NSString stringWithFormat:@"%.1fk", value / 1e3];
    } else {
        formattedString = [NSString stringWithFormat:@"%.0f", value];
    }

    return formattedString;
}

%end

%hook AWEFeedVideoButton // like feed confirmation
- (void)_onTouchUpInside {
    BH_HIT();
    // match TikTok's like-icon family instead of one exact asset name that changes between versions
    if ([BHIManager likeConfirmation] && [self.imageNameString hasPrefix:@"ic_like"]) {
        showConfirmation(^(void) {
            %orig;
        });
    } else {
        %orig;
    }
}
%end
%hook AWECommentPanelCell // like/dislike comment confirmation
- (void)onLikeAction:(id)arg1 {
    BH_HIT();
    if ([BHIManager likeCommentConfirmation]) {
        showConfirmation(^(void) {
            %orig;
        });
    } else {
        return %orig;
    }
}
- (void)onDislikeAction:(id)arg1 {
    BH_HIT();
    if ([BHIManager dislikeCommentConfirmation]) {
        showConfirmation(^(void) {
            %orig;
        });
    } else {
        return %orig;
    }
}
%end

%hook AWEUserModel // follower, following Count fake  
- (NSNumber *)followerCount {
    BH_HIT();
    if ([BHIManager fakeChangesEnabled]) {
        NSString *fakeCountString = [[NSUserDefaults standardUserDefaults] stringForKey:@"follower_count"];
        if (!(fakeCountString.length == 0)) {
            NSInteger fakeCount = [fakeCountString integerValue];
            return @(fakeCount); // bug fix: numberWithInt: truncated counts above INT_MAX
        }

        return %orig;
    }

    return %orig;
}
- (NSNumber *)followingCount {
    BH_HIT();
    if ([BHIManager fakeChangesEnabled]) {
        NSString *fakeCountString = [[NSUserDefaults standardUserDefaults] stringForKey:@"following_count"];
        if (!(fakeCountString.length == 0)) {
            NSInteger fakeCount = [fakeCountString integerValue];
            return @(fakeCount); // bug fix: numberWithInt: truncated counts above INT_MAX
        }

        return %orig;
    }

    return %orig;
}
%end

%hook AWETextInputController
- (NSUInteger)maxLength {
    BH_HIT();
    if ([BHIManager extendedComment]) {
        return 500;
    }

    return %orig;
}
%end
%hook AWEPlayVideoPlayerController
- (void)containerDidFullyDisplayWithReason:(NSInteger)arg1 {
    BH_HIT();
    // bug fix: %orig used to be skipped for every feed video while this toggle was on
    %orig;
    BHSkipRecommendationCardIfNeeded(self.container);
}
%end

// Seen videos and resume positions, from the 48.1 player. A video counts as seen after 2 seconds
// on screen. A position is kept for videos of a minute or longer, stopped more than 10 seconds
// from either end.
static char kBHDisplayStartKey;

static NSString *BHPlayerItemID(TTKMediaVideoPlayerController *player) {
    id model = [player respondsToSelector:@selector(model)] ? [player model] : nil;
    if (![model isKindOfClass:%c(AWEAwemeModel)]) return nil;
    NSString *itemID = [(AWEAwemeModel *)model itemID];
    return [itemID isKindOfClass:[NSString class]] && itemID.length > 0 ? itemID : nil;
}

static void BHPlayerDidStartDisplay(TTKMediaVideoPlayerController *player) {
    objc_setAssociatedObject(player, &kBHDisplayStartKey, [NSDate date], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (![BHIManager resumePlayback]) return;
    NSString *itemID = BHPlayerItemID(player);
    double saved = BHResumeTimeForItem(itemID);
    if (saved <= 0) return;
    __weak TTKMediaVideoPlayerController *weakPlayer = player;
    // the player may not have its duration yet when the cell appears
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        TTKMediaVideoPlayerController *strongPlayer = weakPlayer;
        if (strongPlayer == nil || ![itemID isEqualToString:BHPlayerItemID(strongPlayer)]) return;
        double duration = [strongPlayer duration];
        double current = [strongPlayer currentPlaybackTime];
        if (duration > 0 && saved > duration - 10) return;
        if (current > saved - 2) return;
        [strongPlayer seekToTime:saved completion:nil];
        BHTestNote(@"playback.resume", [NSString stringWithFormat:@"resumed a video at %.0f s of %.0f s", saved, duration]);
    });
}

static void BHPlayerDidEndDisplay(TTKMediaVideoPlayerController *player) {
    NSString *itemID = BHPlayerItemID(player);
    if (itemID == nil) return;
    NSDate *start = objc_getAssociatedObject(player, &kBHDisplayStartKey);
    objc_setAssociatedObject(player, &kBHDisplayStartKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if ([BHIManager feedHideSeen] && start != nil && -[start timeIntervalSinceNow] >= 2) {
        BHMarkItemSeen(itemID);
        BHTestNote(@"feed.seen", @"remembered a watched video");
    }
    if ([BHIManager resumePlayback]) {
        double duration = [player duration];
        double current = [player currentPlaybackTime];
        BOOL keep = duration >= 60 && current >= 10 && current <= duration - 10;
        BHSetResumeTimeForItem(itemID, keep ? current : 0);
        if (keep) BHTestNote(@"playback.resume.saved", [NSString stringWithFormat:@"saved %.0f s of %.0f s", current, duration]);
    }
}

%hook TTKMediaVideoPlayerController // 47.x player: auto play next, stop looping, skip recommendations
- (void)playerWillLoopPlaying:(id)arg1 {
    BH_HIT();
    if (BHAutoPlayNextInsteadOfLooping(self.container)) {
        return;
    }
    %orig;
}
- (BOOL)loop {
    BH_HIT();
    if ([BHIManager stopPlay]) {
        return NO;
    }
    return %orig;
}
- (void)setLoop:(BOOL)arg1 {
    BH_HIT();
    %orig([BHIManager stopPlay] ? NO : arg1);
}
- (void)containerDidFullyDisplayWithReason:(NSInteger)arg1 {
    BH_HIT();
    %orig;
    BHSkipRecommendationCardIfNeeded(self.container);
    BHPlayerDidStartDisplay(self);
}
- (void)containerDidEndDisplaying {
    BH_HIT();
    BHPlayerDidEndDisplay(self); // before %orig, while the player still has its position
    %orig;
}
%end

// Shop -> Friends. Each bottom-bar slot is filled by a TTKTabBarItemBaseSelector subclass
// (TTKTabbarSecondTabSelector for slot 2, where Shop sits) whose decisionItemType returns the type
// of the item to show. With "Replace Shop with Friends" on, a slot that resolves to the Mall (Shop)
// item gets the Friends item instead. Item types are read from the items themselves, never
// hardcoded. Verified against TikTok 47.1.0 runtime class dumps. Read at launch: restart to apply.
static NSInteger BHTabItemType(NSString *className) {
    Class cls = NSClassFromString(className);
    if (![cls respondsToSelector:@selector(sharedInstance)]) {
        return NSNotFound;
    }
    id item = ((id (*)(id, SEL))objc_msgSend)(cls, @selector(sharedInstance));
    if (![item respondsToSelector:@selector(itemType)]) {
        return NSNotFound;
    }
    return ((NSInteger (*)(id, SEL))objc_msgSend)(item, @selector(itemType));
}

static NSInteger BHReplaceShopItemType(NSInteger type) {
    static NSInteger mallType = NSNotFound, friendsType = NSNotFound;
    static BOOL resolved = NO, resolving = NO;
    if (![BHIManager replaceShopWithFriends]) {
        return type;
    }
    if (!resolved) {
        if (resolving) {
            return type; // creating an item re-entered a selector: answer stock for that call
        }
        resolving = YES;
        mallType = BHTabItemType(@"TTKTabBarMallItem");
        friendsType = BHTabItemType(@"TTKTabBarFriendsItem");
        resolving = NO;
        resolved = YES;
    }
    return (mallType != NSNotFound && friendsType != NSNotFound && type == mallType) ? friendsType : type;
}

%hook TTKTabBarItemBaseSelector
- (NSInteger)decisionItemType {
    BH_HIT();
    NSInteger type = %orig;
    return BHReplaceShopItemType(type);
}
- (NSInteger)tryDecisionItemType {
    BH_HIT();
    NSInteger type = %orig;
    return BHReplaceShopItemType(type);
}
- (NSInteger)decisionItemTypeWhenNotInFCP {
    BH_HIT();
    NSInteger type = %orig;
    return BHReplaceShopItemType(type);
}
%end

%hook TTKTabBarMallItem
- (BOOL)enableSecondTabMallEntrance {
    BH_HIT();
    return [BHIManager replaceShopWithFriends] ? NO : %orig;
}
- (BOOL)canBeUsedWithTabIndex:(NSInteger)index {
    BH_HIT();
    return [BHIManager replaceShopWithFriends] ? NO : %orig;
}
%end

%hook TTKTabBarFriendsItem
- (BOOL)canBeUsedWithTabIndex:(NSInteger)index {
    BH_HIT();
    return [BHIManager replaceShopWithFriends] ? YES : %orig;
}
%end
%hook AWEProfileEditTextViewController
- (NSInteger)maxTextLength {
    BH_HIT();
    if ([BHIManager extendedBio]) {
        return 222;
    }

    return %orig;
}
%end
%hook AWEPlayInteractionAuthorView
%new - (NSString *)emojiForCountryCode:(NSString *)countryCode {
    // Convert the country code to uppercase
    NSString *uppercaseCountryCode = [countryCode uppercaseString];
    
    // Ensure the country code has exactly two characters
    if (uppercaseCountryCode.length != 2) {
        return nil;
    }
    
    // Convert the country code to the regional indicator symbols
    uint32_t firstLetter = [uppercaseCountryCode characterAtIndex:0] + 0x1F1E6 - 'A';
    uint32_t secondLetter = [uppercaseCountryCode characterAtIndex:1] + 0x1F1E6 - 'A';
    
    // Create the emoji using the regional indicator symbols
    NSString *flagEmoji = [[NSString alloc] initWithBytes:&firstLetter length:4 encoding:NSUTF32LittleEndianStringEncoding];
    flagEmoji = [flagEmoji stringByAppendingString:[[NSString alloc] initWithBytes:&secondLetter length:4 encoding:NSUTF32LittleEndianStringEncoding]];
    
    return flagEmoji;
}

- (void)layoutSubviews {
    BH_HIT();
    %orig;
    if ([BHIManager uploadRegion]){
        for (int i = 0; i < [[self subviews] count]; i ++){
            id j = [[self subviews] objectAtIndex:i];
            if ([j isKindOfClass:%c(UIStackView)]){
                CGRect frame = [j frame];
                frame.origin.x = 39.5; 
                [j setFrame:frame];
            }else {
                [[self viewWithTag:666] removeFromSuperview];
            }
        }
        [[self viewWithTag:666] removeFromSuperview];
        AWEFeedCellViewController* rootVC = self.yy_viewController;
        AWEAwemeModel *model = rootVC.model;
        NSString *countryID = model.region;
        UILabel *uploadLabel = [[UILabel alloc]initWithFrame:CGRectMake(0,2,39.5,20.5)];
        NSString *countryEmoji = [self emojiForCountryCode:countryID];
        if (!countryEmoji) {
            return; // bug fix: no region on this video used to show "(null) •"
        }
        uploadLabel.text = [NSString stringWithFormat:@"%@ •",countryEmoji];
        uploadLabel.tag = 666;
        [uploadLabel setTextColor: [UIColor whiteColor]];
        [uploadLabel sizeToFit];
        [self addSubview:uploadLabel];
    }
}
%end
// 46.5.0: TIKTOKProfileHeaderView was removed by TikTok (profile header is now built by the
// TTKProfileHeaderAdaptor / TTKProfileHeaderViewComponent family). The copy profile
// information feature moved to the TTKProfileRootView hook near the top of this file.

%hook AWELiveFeedEntranceView
- (void)switchStateWithTapped:(BOOL)arg1 {
    BH_HIT();
    // bug fix: the old "== 0" compared the NSNumber pointer (a nil check), and the
    // "Playback Speed" action (2) was never handled
    NSInteger action = [[BHIManager selectedLiveAction] integerValue];
    if (![BHIManager liveActionEnabled] || action == 0) {
        %orig;
    } else if (action == 1) {
        openTweakSettings();
    } else if (action == 2) {
        UINavigationController *speedPicker = [[UINavigationController alloc] initWithRootViewController:[PlaybackSpeed new]];
        [topMostController() presentViewController:speedPicker animated:true completion:nil];
    } else {
        %orig;
    }
}
%end


%hook AWEFeedViewTemplateCell
%property (nonatomic, strong) JGProgressHUD *hud;
%property(nonatomic, assign) BOOL elementsHidden;
%property (nonatomic, retain) NSString *fileextension;
%property (nonatomic, retain) UIProgressView *progressView;
- (void)configWithModel:(id)model {
    BH_HIT();
    %orig;
    self.elementsHidden = false;
    if ([BHIManager downloadButton]){
        [self addDownloadButton];
    }
    if ([BHIManager hideElementButton]) {
        [self addHideElementButton];
    }
}
- (void)configureWithModel:(id)model {
    BH_HIT();
    %orig;
    self.elementsHidden = false;
    if ([BHIManager downloadButton]){
        [self addDownloadButton];
    }
    if ([BHIManager hideElementButton]) {
        [self addHideElementButton];
    }
}
%new - (void)addDownloadButton {
    UIButton *downloadButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [downloadButton setTag:998];
    [downloadButton setTranslatesAutoresizingMaskIntoConstraints:false];
    [downloadButton addTarget:self action:@selector(downloadButtonHandler:) forControlEvents:UIControlEventTouchUpInside];
    [downloadButton setImage:[UIImage systemImageNamed:@"arrow.down"] forState:UIControlStateNormal];
    if (![self viewWithTag:998]) {
        [downloadButton setTintColor:[UIColor whiteColor]];
        [self addSubview:downloadButton];

        [NSLayoutConstraint activateConstraints:@[
            [downloadButton.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:90],
            [downloadButton.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-10],
            [downloadButton.widthAnchor constraintEqualToConstant:30],
            [downloadButton.heightAnchor constraintEqualToConstant:30],
        ]];
    }
}
%new - (void)downloadHDVideo:(AWEAwemeBaseViewController *)rootVC {
    NSString *as = rootVC.model.itemID;
    NSURL *downloadableURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://tikwm.com/video/media/hdplay/%@.mp4", as]];
    if (!downloadableURL) {
        return;
    }
    withHDDownloadConsent(^{
        self.fileextension = @"mp4"; // tikwm's hdplay endpoint always serves mp4
        BHDownload *dwManager = [[BHDownload alloc] init];
        [dwManager downloadFileWithURL:downloadableURL];
        [dwManager setDelegate:self];
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.textLabel.text = @"Downloading";
        [self.hud showInView:topMostController().view];
    });
}
%new - (void)downloadVideo:(AWEAwemeBaseViewController *)rootVC {
    NSString *as = rootVC.model.itemID;
    NSURL *downloadableURL = [rootVC.model.video.playURL bestURLtoDownload];
    self.fileextension = [rootVC.model.video.playURL bestURLtoDownloadFormat];
    if (downloadableURL) {
        BHDownload *dwManager = [[BHDownload alloc] init];
        [dwManager downloadFileWithURL:downloadableURL];
        [dwManager setDelegate:self];
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.textLabel.text = @"Downloading";
        [self.hud showInView:topMostController().view];
    }
}
%new - (void)downloadPhotos:(TTKPhotoAlbumDetailCellController *)rootVC photoIndex:(unsigned long)index {
    AWEPlayPhotoAlbumViewController *photoAlbumController = [rootVC valueForKey:@"_photoAlbumController"];
            NSArray <AWEPhotoAlbumPhoto *> *photos = rootVC.model.photoAlbum.photos;
            AWEPhotoAlbumPhoto *currentPhoto = [photos objectAtIndex:index];

                NSURL *downloadableURL = [currentPhoto.originPhotoURL bestURLtoDownload];
                self.fileextension = [currentPhoto.originPhotoURL bestURLtoDownloadFormat];
                if (downloadableURL) {
                    BHDownload *dwManager = [[BHDownload alloc] init];
                    [dwManager downloadFileWithURL:downloadableURL];
                    [dwManager setDelegate:self];
                    self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
                    self.hud.textLabel.text = @"Downloading";
                     [self.hud showInView:topMostController().view];
                }
            
    }

%new - (void)downloadPhotos:(TTKPhotoAlbumDetailCellController *)rootVC {
    NSString *video_description = rootVC.model.music_songName;
    AWEPlayPhotoAlbumViewController *photoAlbumController = [rootVC valueForKey:@"_photoAlbumController"];

            NSArray <AWEPhotoAlbumPhoto *> *photos = rootVC.model.photoAlbum.photos;
            NSMutableArray<NSURL *> *fileURLs = [NSMutableArray array];

            for (AWEPhotoAlbumPhoto *currentPhoto in photos) {
                NSURL *downloadableURL = [currentPhoto.originPhotoURL bestURLtoDownload];
                self.fileextension = [currentPhoto.originPhotoURL bestURLtoDownloadFormat];
                if (downloadableURL) {
                    [fileURLs addObject:downloadableURL];
                }
            }

            BHMultipleDownload *dwManager = [[BHMultipleDownload alloc] init];
            [dwManager setDelegate:self];
            // show the HUD first: an empty album reports failure synchronously from downloadFiles:
            self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
            self.hud.textLabel.text = @"Downloading";
            [self.hud showInView:topMostController().view];
            [dwManager downloadFiles:fileURLs];

}
%new - (void)downloadMusic:(AWEAwemeBaseViewController *)rootVC {
    // bug fix: download the actual audio stream (was downloading the video stream labeled .mp3)
    NSURL *downloadableURL = [((AWEMusicModel *)rootVC.model.music).playURL bestURLtoDownload];
    self.fileextension = [((AWEMusicModel *)rootVC.model.music).playURL bestURLtoDownloadFormat];
    if (downloadableURL) {
        BHDownload *dwManager = [[BHDownload alloc] init];
        [dwManager downloadFileWithURL:downloadableURL];
        [dwManager setDelegate:self];
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.textLabel.text = @"Downloading";
        [self.hud showInView:topMostController().view];
    }
}
%new - (void)copyMusic:(AWEAwemeBaseViewController *)rootVC {
    NSURL *downloadableURL = [((AWEMusicModel *)rootVC.model.music).playURL bestURLtoDownload];
    if (downloadableURL) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        pasteboard.string = [downloadableURL absoluteString];
    } else {
        [%c(AWEUIAlertView) showAlertWithTitle:@"BHTikTok, Hi" description:@"Could not copy music link." image:nil actionButtonTitle:@"OK" cancelButtonTitle:nil actionBlock:nil cancelBlock:nil];
    }
}
%new - (void)copyVideo:(AWEAwemeBaseViewController *)rootVC {
    NSURL *downloadableURL = [rootVC.model.video.playURL bestURLtoDownload];
    if (downloadableURL) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        pasteboard.string = [downloadableURL absoluteString];
    } else {
        [%c(AWEUIAlertView) showAlertWithTitle:@"BHTikTok, Hi" description:@"Could not copy video link." image:nil actionButtonTitle:@"OK" cancelButtonTitle:nil actionBlock:nil cancelBlock:nil];
    }
}
%new - (void)copyDecription:(AWEAwemeBaseViewController *)rootVC {
    // bug fix: copy the actual video caption (AWEAwemeModel.desc via KVC), fall back to song name
    NSString *video_description = nil;
    @try {
        video_description = [rootVC.model valueForKey:@"desc"];
    } @catch (__unused NSException *exception) {}
    if (video_description.length == 0) {
        video_description = rootVC.model.music_songName;
    }
    if (video_description.length > 0) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        pasteboard.string = video_description;
    } else {
        [%c(AWEUIAlertView) showAlertWithTitle:@"BHTikTok, Hi" description:@"Could not copy description." image:nil actionButtonTitle:@"OK" cancelButtonTitle:nil actionBlock:nil cancelBlock:nil];
    }
}
%new - (void) downloadButtonHandler:(UIButton *)sender {
    AWEAwemeBaseViewController *rootVC = self.viewController;
    if ([rootVC isKindOfClass:%c(AWEFeedCellViewController)]) {

         UIAction *action1 = [UIAction actionWithTitle:@"Download Video"
                                            image:[UIImage systemImageNamed:@"film"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadVideo:rootVC];
    }];
        UIAction *action0 = [UIAction actionWithTitle:@"Download HD Video"
                                            image:[UIImage systemImageNamed:@"film"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadHDVideo:rootVC];
    }];
    UIAction *action2 = [UIAction actionWithTitle:@"Download Music"
                                            image:[UIImage systemImageNamed:@"music.note"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadMusic:rootVC];
    }];
    UIAction *action3 = [UIAction actionWithTitle:@"Copy Music link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyMusic:rootVC];
    }];
    UIAction *action4 = [UIAction actionWithTitle:@"Copy Video link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyVideo:rootVC];
    }];
    UIAction *action5 = [UIAction actionWithTitle:@"Copy Decription"
                                            image:[UIImage systemImageNamed:@"note.text"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyDecription:rootVC];
    }];
    UIMenu *downloadMenu = [UIMenu menuWithTitle:@"Downloads Menu"
                                        children:@[action1, action0,action2]];
    UIMenu *copyMenu = [UIMenu menuWithTitle:@"Copy Menu"
                                        children:@[action3, action4, action5]];
    UIMenu *mainMenu = [UIMenu menuWithTitle:@"" children:@[downloadMenu, copyMenu]];
    [sender setMenu:mainMenu];
    sender.showsMenuAsPrimaryAction = YES;
    } else if ([self.viewController isKindOfClass:%c(TTKPhotoAlbumDetailCellController)]) {
        TTKPhotoAlbumDetailCellController *rootVC = self.viewController;
        AWEPlayPhotoAlbumViewController *photoAlbumController = [rootVC valueForKey:@"_photoAlbumController"];
        NSArray <AWEPhotoAlbumPhoto *> *photos = rootVC.model.photoAlbum.photos;
        unsigned long photosCount = [photos count];
        NSMutableArray <UIAction *> *photosActions = [NSMutableArray array];
            for (int i = 0; i < photosCount; i++) {
        NSString *title = [NSString stringWithFormat:@"Download Photo %d", i+1];
        UIAction *action = [UIAction actionWithTitle:title
                                               image:[UIImage systemImageNamed:@"photo.fill"]
                                          identifier:nil
                                             handler:^(__kindof UIAction * _Nonnull action) {
                                                [self downloadPhotos:rootVC photoIndex:i];
        }];
        [photosActions addObject:action];

    }
    UIAction *allPhotosAction = [UIAction actionWithTitle:@"Download All Photos"
                                            image:[UIImage systemImageNamed:@"photo.fill"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadPhotos:rootVC];
    }];
    [photosActions addObject:allPhotosAction];
    UIAction *action2 = [UIAction actionWithTitle:@"Download Music"
                                            image:[UIImage systemImageNamed:@"music.note"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadMusic:rootVC];
    }];
    UIAction *action3 = [UIAction actionWithTitle:@"Copy Music link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyMusic:rootVC];
    }];
    UIAction *action4 = [UIAction actionWithTitle:@"Copy Video link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyVideo:rootVC];
    }];
    UIAction *action5 = [UIAction actionWithTitle:@"Copy Decription"
                                            image:[UIImage systemImageNamed:@"note.text"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyDecription:rootVC];
    }];
    UIMenu *PhotosMenu = [UIMenu menuWithTitle:@"Download Photos Menu"
                                        children:photosActions];
    UIMenu *downloadMenu = [UIMenu menuWithTitle:@"Downloads Menu"
                                        children:@[action2]];
    UIMenu *copyMenu = [UIMenu menuWithTitle:@"Copy Menu"
                                        children:@[action3, action4, action5]];
    UIMenu *mainMenu = [UIMenu menuWithTitle:@"" children:@[PhotosMenu, downloadMenu, copyMenu]];
    [sender setMenu:mainMenu];
    sender.showsMenuAsPrimaryAction = YES;
    }else if ([self.viewController isKindOfClass:%c(TTKPhotoAlbumFeedCellController)]) {
        TTKPhotoAlbumFeedCellController *rootVC = self.viewController;
        AWEPlayPhotoAlbumViewController *photoAlbumController = [rootVC valueForKey:@"_photoAlbumController"];
        NSArray <AWEPhotoAlbumPhoto *> *photos = rootVC.model.photoAlbum.photos;
        unsigned long photosCount = [photos count];
        NSMutableArray <UIAction *> *photosActions = [NSMutableArray array];
            for (int i = 0; i < photosCount; i++) {
        NSString *title = [NSString stringWithFormat:@"Download Photo %d", i+1];
        UIAction *action = [UIAction actionWithTitle:title
                                               image:[UIImage systemImageNamed:@"photo.fill"]
                                          identifier:nil
                                             handler:^(__kindof UIAction * _Nonnull action) {
                                                [self downloadPhotos:rootVC photoIndex:i];
        }];
        [photosActions addObject:action];

    }
        UIAction *allPhotosAction = [UIAction actionWithTitle:@"Download Photos"
                                            image:[UIImage systemImageNamed:@"photo.fill"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadPhotos:rootVC];
    }];
    [photosActions addObject:allPhotosAction];
    UIAction *action2 = [UIAction actionWithTitle:@"Download Music"
                                            image:[UIImage systemImageNamed:@"music.note"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadMusic:rootVC];
    }];
    UIAction *action3 = [UIAction actionWithTitle:@"Copy Music link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyMusic:rootVC];
    }];
    UIAction *action4 = [UIAction actionWithTitle:@"Copy Video link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyVideo:rootVC];
    }];
    UIAction *action5 = [UIAction actionWithTitle:@"Copy Decription"
                                            image:[UIImage systemImageNamed:@"note.text"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyDecription:rootVC];
    }];
    UIMenu *PhotosMenu = [UIMenu menuWithTitle:@"Download Photos Menu"
                                        children:photosActions];
    UIMenu *downloadMenu = [UIMenu menuWithTitle:@"Downloads Menu"
                                        children:@[action2]];
    UIMenu *copyMenu = [UIMenu menuWithTitle:@"Copy Menu"
                                        children:@[action3, action4, action5]];
    UIMenu *mainMenu = [UIMenu menuWithTitle:@"" children:@[PhotosMenu, downloadMenu, copyMenu]];
    [sender setMenu:mainMenu];
    sender.showsMenuAsPrimaryAction = YES;
    }
}
%new - (void)addHideElementButton {
    UIButton *hideElementButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [hideElementButton setTag:999];
    [hideElementButton setTranslatesAutoresizingMaskIntoConstraints:false];
    [hideElementButton addTarget:self action:@selector(hideElementButtonHandler:) forControlEvents:UIControlEventTouchUpInside];
    if (self.elementsHidden) {
        [hideElementButton setImage:[UIImage systemImageNamed:@"eye"] forState:UIControlStateNormal];
    } else {
        [hideElementButton setImage:[UIImage systemImageNamed:@"eye.slash"] forState:UIControlStateNormal];
    }

    if (![self viewWithTag:999]) {
        [hideElementButton setTintColor:[UIColor whiteColor]];
        [self addSubview:hideElementButton];

        [NSLayoutConstraint activateConstraints:@[
            [hideElementButton.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:50],
            [hideElementButton.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-10],
            [hideElementButton.widthAnchor constraintEqualToConstant:30],
            [hideElementButton.heightAnchor constraintEqualToConstant:30],
        ]];
    }
}
%new - (void)hideElementButtonHandler:(UIButton *)sender {
    AWEAwemeBaseViewController *rootVC = self.viewController;
    if ([rootVC.interactionController isKindOfClass:%c(TTKFeedInteractionLegacyMainContainerElement)]) {
        TTKFeedInteractionLegacyMainContainerElement *interactionController = rootVC.interactionController;
        if (self.elementsHidden) {
            self.elementsHidden = false;
            [interactionController hideAllElements:false exceptArray:nil];
            [sender setImage:[UIImage systemImageNamed:@"eye.slash"] forState:UIControlStateNormal];
        } else {
            self.elementsHidden = true;
            [interactionController hideAllElements:true exceptArray:nil];
            [sender setImage:[UIImage systemImageNamed:@"eye"] forState:UIControlStateNormal];
        }
    }
}

%new - (void)downloaderProgress:(float)progress {
    self.hud.detailTextLabel.text = [BHIManager getDownloadingPersent:progress];
}
%new - (void)downloaderDidFinishDownloadingAllFiles:(NSMutableArray<NSURL *> *)downloadedFilePaths {
    [self.hud dismiss];
    if ([BHIManager shareSheet]) {
        [BHIManager showSaveVC:downloadedFilePaths];
    }
    else {
        for (NSURL *url in downloadedFilePaths) {
            // bug fix: use each file's own extension (self.fileextension is the last photo's)
            NSString *extension = url.pathExtension.lowercaseString;
            [BHIManager saveMedia:url fileExtension:extension.length > 0 ? extension : self.fileextension];
        }
    }
}
%new - (void)downloaderDidFailureWithError:(NSError *)error {
    if (error) {
        [self.hud dismiss];
        showDownloadFailure(error);
    }
}

%new - (void)downloadProgress:(float)progress {
    self.progressView.progress = progress;
    self.hud.detailTextLabel.text = [BHIManager getDownloadingPersent:progress];
    self.hud.tapOutsideBlock = ^(JGProgressHUD * _Nonnull HUD) {
        HUD.textLabel.text = @"Backgrounding ✌️";
        [HUD dismissAfterDelay:0.4];
    };
}
%new - (void)downloadDidFinish:(NSURL *)filePath Filename:(NSString *)fileName {
    NSString *DocPath = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, true).firstObject;
    NSFileManager *manager = [NSFileManager defaultManager];
    NSURL *newFilePath = [[NSURL fileURLWithPath:DocPath] URLByAppendingPathComponent:[NSString stringWithFormat:@"%@.%@", NSUUID.UUID.UUIDString, self.fileextension]];
    [manager moveItemAtURL:filePath toURL:newFilePath error:nil];
    [self.hud dismiss];
    NSArray *audioExtensions = @[@"mp3", @"aac", @"wav", @"m4a", @"ogg", @"flac", @"aiff", @"wma"];
    if ([BHIManager shareSheet] || [audioExtensions containsObject:self.fileextension]) {
        [BHIManager showSaveVC:@[newFilePath]];
    }
    else {
        [BHIManager saveMedia:newFilePath fileExtension:self.fileextension];
    }
}
%new - (void)downloadDidFailureWithError:(NSError *)error {
    if (error) {
        [self.hud dismiss];
        showDownloadFailure(error);
    }
}
%end

%hook AWEAwemeDetailTableViewCell
%property (nonatomic, strong) JGProgressHUD *hud;
%property(nonatomic, assign) BOOL elementsHidden;
%property (nonatomic, retain) UIProgressView *progressView;
%property (nonatomic, retain) NSString *fileextension;
- (void)configWithModel:(id)model {
    BH_HIT();
    %orig;
    self.elementsHidden = false;
    if ([BHIManager downloadButton]){
        [self addDownloadButton];
    }
    if ([BHIManager hideElementButton]) {
        [self addHideElementButton];
    }
}
- (void)configureWithModel:(id)model {
    BH_HIT();
    %orig;
    self.elementsHidden = false;
    if ([BHIManager downloadButton]){
        [self addDownloadButton];
    }
    if ([BHIManager hideElementButton]) {
        [self addHideElementButton];
    }
}
%new - (void)addDownloadButton {
    UIButton *downloadButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [downloadButton setTag:998];
    [downloadButton setTranslatesAutoresizingMaskIntoConstraints:false];
    [downloadButton addTarget:self action:@selector(downloadButtonHandler:) forControlEvents:UIControlEventTouchUpInside];
    [downloadButton setImage:[UIImage systemImageNamed:@"arrow.down"] forState:UIControlStateNormal];
    if (![self viewWithTag:998]) {
        [downloadButton setTintColor:[UIColor whiteColor]];
        [self addSubview:downloadButton];

        [NSLayoutConstraint activateConstraints:@[
            [downloadButton.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:90],
            [downloadButton.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-10],
            [downloadButton.widthAnchor constraintEqualToConstant:30],
            [downloadButton.heightAnchor constraintEqualToConstant:30],
        ]];
    }
}
%new - (void)downloadHDVideo:(AWEAwemeBaseViewController *)rootVC {
    NSString *as = rootVC.model.itemID;
    NSURL *downloadableURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://tikwm.com/video/media/hdplay/%@.mp4", as]];
    if (!downloadableURL) {
        return;
    }
    withHDDownloadConsent(^{
        self.fileextension = @"mp4"; // tikwm's hdplay endpoint always serves mp4
        BHDownload *dwManager = [[BHDownload alloc] init];
        [dwManager downloadFileWithURL:downloadableURL];
        [dwManager setDelegate:self];
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.textLabel.text = @"Downloading";
        [self.hud showInView:topMostController().view];
    });
}
%new - (void)downloadVideo:(AWEAwemeBaseViewController *)rootVC {
    NSString *as = rootVC.model.itemID;
    NSURL *downloadableURL = [rootVC.model.video.playURL bestURLtoDownload];
        self.fileextension = [rootVC.model.video.playURL bestURLtoDownloadFormat];
    if (downloadableURL) {
        BHDownload *dwManager = [[BHDownload alloc] init];
        [dwManager downloadFileWithURL:downloadableURL];
        [dwManager setDelegate:self];
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.textLabel.text = @"Downloading";
        [self.hud showInView:topMostController().view];
    }
}
%new - (void)downloadMusic:(AWEAwemeBaseViewController *)rootVC {
    // bug fix: download the actual audio stream (was downloading the video stream labeled .mp3)
    NSURL *downloadableURL = [((AWEMusicModel *)rootVC.model.music).playURL bestURLtoDownload];
    self.fileextension = [((AWEMusicModel *)rootVC.model.music).playURL bestURLtoDownloadFormat];
    if (downloadableURL) {
        BHDownload *dwManager = [[BHDownload alloc] init];
        [dwManager downloadFileWithURL:downloadableURL];
        [dwManager setDelegate:self];
        self.hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
        self.hud.textLabel.text = @"Downloading";
        [self.hud showInView:topMostController().view];
    }
}
%new - (void)copyMusic:(AWEAwemeBaseViewController *)rootVC {
    NSURL *downloadableURL = [((AWEMusicModel *)rootVC.model.music).playURL bestURLtoDownload];
    if (downloadableURL) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        pasteboard.string = [downloadableURL absoluteString];
    } else {
        [%c(AWEUIAlertView) showAlertWithTitle:@"BHTikTok, Hi" description:@"Could not copy music link." image:nil actionButtonTitle:@"OK" cancelButtonTitle:nil actionBlock:nil cancelBlock:nil];
    }
}
%new - (void)copyVideo:(AWEAwemeBaseViewController *)rootVC {
    NSURL *downloadableURL = [rootVC.model.video.playURL bestURLtoDownload];
    if (downloadableURL) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        pasteboard.string = [downloadableURL absoluteString];
    } else {
        [%c(AWEUIAlertView) showAlertWithTitle:@"BHTikTok, Hi" description:@"Could not copy video link." image:nil actionButtonTitle:@"OK" cancelButtonTitle:nil actionBlock:nil cancelBlock:nil];
    }
}
%new - (void)copyDecription:(AWEAwemeBaseViewController *)rootVC {
    // bug fix: copy the actual video caption (AWEAwemeModel.desc via KVC), fall back to song name
    NSString *video_description = nil;
    @try {
        video_description = [rootVC.model valueForKey:@"desc"];
    } @catch (__unused NSException *exception) {}
    if (video_description.length == 0) {
        video_description = rootVC.model.music_songName;
    }
    if (video_description.length > 0) {
        UIPasteboard *pasteboard = [UIPasteboard generalPasteboard];
        pasteboard.string = video_description;
    } else {
        [%c(AWEUIAlertView) showAlertWithTitle:@"BHTikTok, Hi" description:@"Could not copy description." image:nil actionButtonTitle:@"OK" cancelButtonTitle:nil actionBlock:nil cancelBlock:nil];
    }
}
%new - (void) downloadButtonHandler:(UIButton *)sender {
    AWEAwemeBaseViewController *rootVC = self.viewController;
    if ([rootVC.interactionController isKindOfClass:%c(TTKFeedInteractionLegacyMainContainerElement)]) {

     UIAction *action1 = [UIAction actionWithTitle:@"Download Video"
                                            image:[UIImage systemImageNamed:@"film"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadVideo:rootVC];
    }];
    UIAction *action0 = [UIAction actionWithTitle:@"Download HD Video"
                                            image:[UIImage systemImageNamed:@"film"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadHDVideo:rootVC];
    }];
    UIAction *action2 = [UIAction actionWithTitle:@"Download Music"
                                            image:[UIImage systemImageNamed:@"music.note"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self downloadMusic:rootVC];
    }];
    UIAction *action3 = [UIAction actionWithTitle:@"Copy Music link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyMusic:rootVC];
    }];
    UIAction *action4 = [UIAction actionWithTitle:@"Copy Video link"
                                            image:[UIImage systemImageNamed:@"link"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyVideo:rootVC];
    }];
    UIAction *action5 = [UIAction actionWithTitle:@"Copy Decription"
                                            image:[UIImage systemImageNamed:@"note.text"]
                                       identifier:nil
                                          handler:^(__kindof UIAction * _Nonnull action) {
                                            [self copyDecription:rootVC];
    }];
    UIMenu *downloadMenu = [UIMenu menuWithTitle:@"Downloads Menu"
                                        children:@[action1, action0,action2]];
    UIMenu *copyMenu = [UIMenu menuWithTitle:@"Copy Menu"
                                        children:@[action3, action4, action5]];
    UIMenu *mainMenu = [UIMenu menuWithTitle:@"" children:@[downloadMenu, copyMenu]];
    [sender setMenu:mainMenu];
    sender.showsMenuAsPrimaryAction = YES;
    }
}
%new - (void)addHideElementButton {
    UIButton *hideElementButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [hideElementButton setTag:999];
    [hideElementButton setTranslatesAutoresizingMaskIntoConstraints:false];
    [hideElementButton addTarget:self action:@selector(hideElementButtonHandler:) forControlEvents:UIControlEventTouchUpInside];
    if (self.elementsHidden) {
        [hideElementButton setImage:[UIImage systemImageNamed:@"eye"] forState:UIControlStateNormal];
    } else {
        [hideElementButton setImage:[UIImage systemImageNamed:@"eye.slash"] forState:UIControlStateNormal];
    }

    if (![self viewWithTag:999]) {
        [hideElementButton setTintColor:[UIColor whiteColor]];
        [self addSubview:hideElementButton];

        [NSLayoutConstraint activateConstraints:@[
            [hideElementButton.topAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.topAnchor constant:50],
            [hideElementButton.trailingAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.trailingAnchor constant:-10],
            [hideElementButton.widthAnchor constraintEqualToConstant:30],
            [hideElementButton.heightAnchor constraintEqualToConstant:30],
        ]];
    }
}
%new - (void)hideElementButtonHandler:(UIButton *)sender {
    AWEAwemeBaseViewController *rootVC = self.viewController;
    if ([rootVC.interactionController isKindOfClass:%c(TTKFeedInteractionLegacyMainContainerElement)]) {
        TTKFeedInteractionLegacyMainContainerElement *interactionController = rootVC.interactionController;
        if (self.elementsHidden) {
            self.elementsHidden = false;
            [interactionController hideAllElements:false exceptArray:nil];
            [sender setImage:[UIImage systemImageNamed:@"eye.slash"] forState:UIControlStateNormal];
        } else {
            self.elementsHidden = true;
            [interactionController hideAllElements:true exceptArray:nil];
            [sender setImage:[UIImage systemImageNamed:@"eye"] forState:UIControlStateNormal];
        }
    }
}

%new - (void)downloadProgress:(float)progress {
        self.hud.tapOutsideBlock = ^(JGProgressHUD * _Nonnull HUD) {
        HUD.textLabel.text = @"Backgrounding ✌️";
        [HUD dismissAfterDelay:0.4];
    };
    self.progressView.progress = progress;
    self.hud.detailTextLabel.text = [BHIManager getDownloadingPersent:progress];
}
%new - (void)downloadDidFinish:(NSURL *)filePath Filename:(NSString *)fileName {
    NSString *DocPath = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, true).firstObject;
    NSFileManager *manager = [NSFileManager defaultManager];
    NSURL *newFilePath = [[NSURL fileURLWithPath:DocPath] URLByAppendingPathComponent:[NSString stringWithFormat:@"%@.%@", NSUUID.UUID.UUIDString, self.fileextension]];
    [manager moveItemAtURL:filePath toURL:newFilePath error:nil];
    [self.hud dismiss];
    NSArray *audioExtensions = @[@"mp3", @"aac", @"wav", @"m4a", @"ogg", @"flac", @"aiff", @"wma"];
    if ([BHIManager shareSheet] || [audioExtensions containsObject:self.fileextension]) {
        [BHIManager showSaveVC:@[newFilePath]];
    }
    else {
        [BHIManager saveMedia:newFilePath fileExtension:self.fileextension];
    }
}
%new - (void)downloadDidFailureWithError:(NSError *)error {
    if (error) {
        [self.hud dismiss];
        showDownloadFailure(error);
    }
}
%end

%hook TTKStoryDetailTableViewCell
    // TODO...
%end

%hook AWEURLModel
%new - (NSString *)bestURLtoDownloadFormat {
    NSURL *bestURLFormat;
    for (NSString *url in self.originURLList) {
        if ([url containsString:@"video_mp4"]) {
            bestURLFormat = @"mp4";
        } else if ([url containsString:@".jpeg"]) {
            bestURLFormat = @"jpeg";
        } else if ([url containsString:@".png"]) {
            bestURLFormat = @"png";
        } else if ([url containsString:@".mp3"]) {
            bestURLFormat = @"mp3";
        } else if ([url containsString:@".m4a"]) {
            bestURLFormat = @"m4a";
        }
    }
    if (bestURLFormat == nil) {
        bestURLFormat = @"m4a";
    }

    return bestURLFormat;
}
%new - (NSURL *)bestURLtoDownload {
    NSURL *bestURL;
    for (NSString *url in self.originURLList) {
        if ([url containsString:@"video_mp4"] || [url containsString:@".jpeg"] || [url containsString:@".mp3"]) {
            bestURL = [NSURL URLWithString:url];
        }
    }

    if (bestURL == nil) {
        bestURL = [NSURL URLWithString:[self.originURLList firstObject]];
    }

    return bestURL;
}
%end

%hook NSFileManager
// set lookup: this runs for every file-exists check in the app
-(BOOL)fileExistsAtPath:(id)arg1 {
    BH_HIT();
	if ([arg1 isKindOfClass:[NSString class]] && [jailbreakPaths containsObject:arg1]) {
		return NO;
	}
	return %orig;
}
-(BOOL)fileExistsAtPath:(id)arg1 isDirectory:(BOOL*)arg2 {
    BH_HIT();
	if ([arg1 isKindOfClass:[NSString class]] && [jailbreakPaths containsObject:arg1]) {
		return NO;
	}
	return %orig;
}
%end
%hook BDADeviceHelper
+(bool)isJailBroken {
    BH_HIT();
	return NO;
}
%end

%hook UIDevice
+(bool)btd_isJailBroken {
    BH_HIT();
	return NO;
}
%end

%hook TTInstallUtil
+(bool)isJailBroken {
    BH_HIT();
	return NO;
}
%end

%hook AppsFlyerUtils
+(bool)isJailbrokenWithSkipAdvancedJailbreakValidation:(bool)arg2 {
    BH_HIT();
	return NO;
}
%end

%hook PIPOIAPStoreManager
-(bool)_pipo_isJailBrokenDeviceWithProductID:(id)arg2 orderID:(id)arg3 {
    BH_HIT();
	return NO;
}
%end

%hook IESLiveDeviceInfo
+(bool)isJailBroken {
    BH_HIT();
	return NO;
}
%end

%hook PIPOStoreKitHelper
-(bool)isJailBroken {
    BH_HIT();
	return NO;
}
%end

%hook BDInstallNetworkUtility
+(bool)isJailBroken {
    BH_HIT();
	return NO;
}
%end

%hook TTAdSplashDeviceHelper
+(bool)isJailBroken {
    BH_HIT();
	return NO;
}
%end

%hook GULAppEnvironmentUtil
+(bool)isFromAppStore {
    BH_HIT();
	return YES;
}
+(bool)isAppStoreReceiptSandbox {
    BH_HIT();
	return NO;
}
%end

%hook FBSDKAppEventsUtility
+(bool)isDebugBuild {
    BH_HIT();
	return NO;
}
%end

%hook AWEAPMManager
+(id)signInfo {
    BH_HIT();
	return @"AppStore";
}
%end

%hook NSBundle
-(id)pathForResource:(id)arg1 ofType:(id)arg2 {
    BH_HIT();
	if ([arg2 isEqualToString:@"mobileprovision"]) {
		return nil;
	}
	return %orig;
}
%end
%hook AWESecurity
- (void)resetCollectMode {
    BH_HIT();
	return;
}
%end
%hook MSManagerOV
- (id)setMode {
    BH_HIT();
	return (id (^)(id)) ^{
	};
}
%end
%hook MSConfigOV
- (id)setMode {
    BH_HIT();
	return (id (^)(id)) ^{
	};
}
%end

// Custom offline videos limit (Settings -> Offline Videos -> Videos Limit; key: offline_videos_limit,
// 0/absent = stock behavior). AWEOfflineVideoConfigUtils is the single config authority for the
// offline-videos feature: shouldDownloadCount feeds the download flow, getFinalCountWithCount:
// clamps a requested count to the stock tier cap, isAtMaxDownloadCount stops refills at the cap.
%hook AWEOfflineVideoConfigUtils
+ (NSInteger)shouldDownloadCount {
    BH_HIT();
    NSNumber *custom = [BHIManager offlineVideosLimit];
    if (custom != nil && [custom integerValue] > 0) {
        return [custom integerValue];
    }
    return %orig;
}
+ (NSInteger)defaultShouldDownloadCount {
    BH_HIT();
    NSNumber *custom = [BHIManager offlineVideosLimit];
    if (custom != nil && [custom integerValue] > 0) {
        return [custom integerValue];
    }
    return %orig;
}
+ (int)getFinalCountWithCount:(int)count {
    BH_HIT();
    // only ever raise the stock clamp, never shrink it or alter sentinel values
    int stock = %orig;
    NSNumber *custom = [BHIManager offlineVideosLimit];
    if (custom != nil && [custom integerValue] > 0 && count > stock) {
        return count;
    }
    return stock;
}
+ (BOOL)isAtMaxDownloadCount {
    BH_HIT();
    NSNumber *custom = [BHIManager offlineVideosLimit];
    if (custom != nil && [custom integerValue] > 0) {
        return NO; // don't stop refilling at the stock cap
    }
    return %orig;
}
%end

// Labs: A/B experiment overrides (Settings -> Labs -> A/B Experiment Explorer; key: ab_overrides).
// These are the Libra/ClientAB read accessors verified in MusicallyCore 46.5.0 ObjC metadata.
// The Labs editor preserves original value types, so returning the boxed override is type-safe.
// NOTE: do NOT hook ABTestMonitor*/exposure paths (tracking) — overrides stay local-only.
%hook AWEABTestManager
- (id)getStableValueWithKey:(id)key {
    BH_HIT();
    id override = [BHIManager abOverrides][key];
    if (override) {
        return override;
    }
    return %orig;
}
- (id)getUidABTestValue:(id)key stable:(BOOL)stable defaultValue:(id)defaultValue {
    BH_HIT();
    id override = [BHIManager abOverrides][key];
    if (override) {
        return override;
    }
    return %orig;
}
%end

%hook TTKClientABTestService
- (id)clientABValueFor:(id)key {
    BH_HIT();
    id override = [BHIManager abOverrides][key];
    if (override) {
        return override;
    }
    return %orig;
}
%end


// ---------------------------------------------------------------------------------------------
// 48.1.0 features. Every selector and argument type below was checked against MusicallyCore 48.1.0.
// ---------------------------------------------------------------------------------------------

// Feed filter: Shop, AI-generated and already-seen videos, For You feed only.
%hook AWEFeedPbResponseSerializer
- (id)responseModelFromJson:(id)json originType:(NSUInteger)originType error:(NSError **)error response:(id)response {
    BH_HIT();
    id model = %orig;
    BHFilterFeedResponse(model);
    return model;
}
%end

// Ghost mode: stories. _reportStoryRead: is the only caller of the network report, and it retries,
// so both are stopped. The story can still show as watched on this device.
%hook TTKStoryManager
- (void)_reportStoryRead:(id)storyID authorID:(id)authorID unlocked:(id)unlocked retryCnt:(NSInteger)retryCount {
    BH_HIT();
    if ([BHIManager ghostStoryViews]) {
        BHTestNote(@"ghost.story", @"didn't report a story view");
        return;
    }
    %orig;
}
%end

%hook TTKStoryNetworkService
+ (void)reportStoryViewedWithStoryID:(id)storyID uid:(id)uid completion:(id)completion {
    BH_HIT();
    if ([BHIManager ghostStoryViews]) {
        BHTestNote(@"ghost.story", @"didn't report a story view");
        return;
    }
    %orig;
}
+ (void)reportStoryViewedWithStoryID:(id)storyID uid:(id)uid unlocked:(id)unlocked completion:(id)completion {
    BH_HIT();
    if ([BHIManager ghostStoryViews]) {
        BHTestNote(@"ghost.story", @"didn't report a story view");
        return;
    }
    %orig;
}
%end

// Ghost mode: profile views (the "Profile views" list other people see)
%hook TTKProfileViewsVisitor
- (BOOL)p_shouldReportProfileView {
    BH_HIT();
    if ([BHIManager ghostProfileViews]) return NO;
    return %orig;
}
- (void)reportProfileView {
    BH_HIT();
    if ([BHIManager ghostProfileViews]) {
        BHTestNote(@"ghost.profile", @"didn't report a profile view");
        return;
    }
    %orig;
}
%end

// Exact counts: TikTok formats like, view, comment and follower counts here ("1.2M").
// The accessibility variants stay short for VoiceOver.
%hook AWEInternationalFormatter
+ (id)formatedNumber:(NSInteger)number {
    BH_HIT();
    if ([BHIManager exactCounts]) return BHExactCount(number);
    return %orig;
}
+ (id)formatedNumber:(NSInteger)number policy:(NSUInteger)policy {
    BH_HIT();
    if ([BHIManager exactCounts]) return BHExactCount(number);
    return %orig;
}
+ (id)formatedNumber:(NSInteger)number policy:(NSUInteger)policy shortVersion:(BOOL)shortVersion {
    BH_HIT();
    if ([BHIManager exactCounts]) return BHExactCount(number);
    return %orig;
}
+ (id)formatedLargeNumber:(NSInteger)number {
    BH_HIT();
    if ([BHIManager exactCounts]) return BHExactCount(number);
    return %orig;
}
+ (id)formatedLargeNumber:(NSInteger)number shortVersion:(BOOL)shortVersion {
    BH_HIT();
    if ([BHIManager exactCounts]) return BHExactCount(number);
    return %orig;
}
%end

// Comment keyword filter: every loaded page of comments passes through here
%hook TTKCommentListDataController
- (id)processWithDeduplicatedCommentArray:(id)comments {
    BH_HIT();
    id filtered = BHFilterComments(comments);
    return %orig(filtered);
}
%end

// Skip the splash ad: answer "no" where TikTok asks whether to show one. The display call
// itself is left alone, because the launch flow waits for it to finish.
%hook BDASplashManager
- (BOOL)shouldShowSplashAccordingToUDP {
    BH_HIT();
    if ([BHIManager skipSplashAd]) {
        BHTestNote(@"splash", @"skipped the splash ad");
        return NO;
    }
    return %orig;
}
- (BOOL)shouldShowSplashAccordingToUDPAndPreloadData:(id)data {
    BH_HIT();
    if ([BHIManager skipSplashAd]) {
        BHTestNote(@"splash", @"skipped the splash ad");
        return NO;
    }
    return %orig;
}
%end

%hook AWEAwesomeSplashManager
- (BOOL)shouldShowAwesomeSplash {
    BH_HIT();
    if ([BHIManager skipSplashAd]) return NO;
    return %orig;
}
- (BOOL)canShowSplashWithTabType:(NSInteger)tabType {
    BH_HIT();
    if ([BHIManager skipSplashAd]) return NO;
    return %orig;
}
%end

// Telemetry: drop analytics events in the ObjC tracking SDKs. Reporting done from TikTok's C++
// code is out of reach.
static BOOL BHDropTelemetry(void) {
    if (![BHIManager disableTelemetry]) return NO;
    static _Atomic long long dropped;
    long long count = ++dropped;
    if (BHTestModeActive() && (count == 1 || count % 100 == 0)) {
        BHTestNote(@"telemetry", [NSString stringWithFormat:@"dropped %lld analytics events", count]);
    }
    return YES;
}

%hook BDTrackerProtocol
+ (void)eventV3:(id)event params:(id)params { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventV3:(id)event params:(id)params isDoubleSending:(BOOL)doubleSending { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventV3:(id)event params:(id)params isDoubleSending:(BOOL)doubleSending needAvoid:(BOOL)needAvoid { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventV3:(id)event params:(id)params needAvoid:(BOOL)needAvoid { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
%end

%hook TTTracker
+ (void)event:(id)event { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)event:(id)event label:(id)label { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)event:(id)event label:(id)label json:(id)json { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventData:(id)data { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventData:(id)data isV3Format:(BOOL)v3 { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventData:(id)data policy:(NSInteger)policy { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventData:(id)data policy:(NSInteger)policy isV3Format:(BOOL)v3 { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventV3:(id)event params:(id)params { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)eventV3:(id)event params:(id)params isDoubleSending:(BOOL)doubleSending { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
%end

%hook FIRAnalytics
+ (void)logEventWithName:(id)name parameters:(id)parameters { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)logEventWithOrigin:(id)origin name:(id)name parameters:(id)parameters { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
%end

%hook HMDTTMonitor
+ (void)trackService:(id)service metrics:(id)metrics dimension:(id)dimension extra:(id)extra { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)trackService:(id)service metrics:(id)metrics dimension:(id)dimension extra:(id)extra syncWrite:(BOOL)syncWrite { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
%end

%hook TTMonitor
+ (void)trackData:(id)data logTypeStr:(id)logType { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)trackService:(id)service status:(NSInteger)status extra:(id)extra { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
+ (void)trackService:(id)service value:(float)value extra:(id)extra { BH_HIT(); if (BHDropTelemetry()) return; %orig; }
%end

// Clean share links: TikTok leaves out the install ID and u_code (sharer) parameters, and copied
// tiktok.com links lose their query string.
%hook AWEAdaptShareSettings
+ (BOOL)shouldIncludeIIDInShareURL {
    BH_HIT();
    if ([BHIManager cleanShareLinks]) return NO;
    return %orig;
}
+ (BOOL)shouldIncludeIIDInShareURLWithType:(id)type {
    BH_HIT();
    if ([BHIManager cleanShareLinks]) return NO;
    return %orig;
}
+ (BOOL)shouldIncludeUCodeInShareURL {
    BH_HIT();
    if ([BHIManager cleanShareLinks]) return NO;
    return %orig;
}
%end

%hook UIPasteboard
- (void)setString:(NSString *)string {
    BH_HIT();
    if ([BHIManager cleanShareLinks]) {
        NSString *clean = BHCleanTikTokLink(string);
        if (clean != string) {
            BHTestNote(@"share.clean", [NSString stringWithFormat:@"copied %@", clean]);
            %orig(clean);
            return;
        }
    }
    %orig;
}
%end
// generalPasteboard is usually this private subclass, which may override setString:
%hook _UIConcretePasteboard
- (void)setString:(NSString *)string {
    BH_HIT();
    if ([BHIManager cleanShareLinks]) {
        NSString *clean = BHCleanTikTokLink(string);
        if (clean != string) {
            BHTestNote(@"share.clean", [NSString stringWithFormat:@"copied %@", clean]);
            %orig(clean);
            return;
        }
    }
    %orig;
}
%end

%ctor {
    // only paths that exist on jailbroken devices; real iOS files (dyld, SystemVersion.plist,
    // libz) were removed because hiding them can break the app
    jailbreakPaths = [NSSet setWithArray:@[
        @"/Applications/Cydia.app", @"/Applications/blackra1n.app",
        @"/Applications/FakeCarrier.app", @"/Applications/Icy.app",
        @"/Applications/IntelliScreen.app", @"/Applications/MxTube.app",
        @"/Applications/RockApp.app", @"/Applications/SBSettings.app", @"/Applications/WinterBoard.app",
        @"/.cydia_no_stash", @"/.installed_unc0ver", @"/.bootstrapped_electra",
        @"/usr/libexec/cydia/firmware.sh", @"/usr/libexec/ssh-keysign", @"/usr/libexec/sftp-server",
        @"/usr/bin/ssh", @"/usr/bin/sshd", @"/usr/sbin/sshd",
        @"/var/lib/cydia", @"/var/lib/dpkg/info/mobilesubstrate.md5sums",
        @"/var/log/apt", @"/usr/share/jailbreak/injectme.plist", @"/usr/sbin/frida-server",
        @"/Library/MobileSubstrate/CydiaSubstrate.dylib", @"/Library/TweakInject",
        @"/Library/MobileSubstrate/MobileSubstrate.dylib", @"Library/MobileSubstrate/MobileSubstrate.dylib",
        @"/Library/MobileSubstrate/DynamicLibraries/LiveClock.plist", @"/Library/MobileSubstrate/DynamicLibraries/Veency.plist",
        @"/System/Library/LaunchDaemons/com.ikey.bbot.plist", @"/System/Library/LaunchDaemons/com.saurik.Cydia.Startup.plist",
        @"/private/var/mobile/Library/SBSettings/Themes", @"/private/var/lib/cydia",
        @"/private/var/tmp/cydia.log", @"/private/var/log/syslog",
        @"/private/var/cache/apt/", @"/private/var/lib/apt",
        @"/private/var/Users/", @"/private/var/stash",
        @"/usr/lib/libjailbreak.dylib",
        @"/usr/lib/system/introspectionNSZombieEnabled",
        @"/jb/amfid_payload.dylib", @"/jb/libjailbreak.dylib",
        @"/jb/jailbreakd.plist", @"/jb/offsets.plist",
        @"/jb/lzma",
        @"/hmd_tmp_file",
        @"/etc/ssh/sshd_config", @"/etc/apt/undecimus/undecimus.list",
        @"/etc/apt/sources.list.d/sileo.sources", @"/etc/apt/sources.list.d/electra.list",
        @"/etc/apt", @"/etc/ssl/certs", @"/etc/ssl/cert.pem",
        @"/bin/sh", @"/bin/bash",
    ]];
    BHPrepareTimeZoneLocaleSpoof(); // before %init, so it reads the real values
    %init;
}
