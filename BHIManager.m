#import "BHIManager.h"
#import "Settings/BHTestMode.h"
#import "TikTokHeaders.h"

@implementation BHIManager
+ (BOOL)hideAds {
    return BHTestModeFlag(@"hide_ads");
}
+ (BOOL)downloadButton {
    return BHTestModeFlag(@"download_button");
}
+ (BOOL)shareSheet {
    return BHTestModeFlag(@"share_sheet");
}
+ (BOOL)removeWatermark {
    return BHTestModeFlag(@"remove_watermark");
}
+ (BOOL)hideElementButton {
    return BHTestModeFlag(@"remove_elements_button");
}
+ (BOOL)uploadRegion {
    return BHTestModeFlag(@"upload_region");
}
+ (BOOL)autoPlay {
    return BHTestModeFlag(@"auto_play");
}
+ (BOOL)stopPlay {
    return BHTestModeFlag(@"stop_play");
}
+ (BOOL)progressBar {
    return BHTestModeFlag(@"show_porgress_bar");
}
+ (BOOL)transparentCommnet {
    return BHTestModeFlag(@"transparent_commnet");
}
+ (BOOL)showUsername {
    return BHTestModeFlag(@"show_username");
}
+ (BOOL)disablePullToRefresh {
    return BHTestModeFlag(@"pull_to_refresh");
}
+ (BOOL)disableUnsensitive {
    return BHTestModeFlag(@"disable_unsensitive");
}
+ (BOOL)disableWarnings {
    return BHTestModeFlag(@"disable_warnings");
}
+ (BOOL)disableLive {
    return BHTestModeFlag(@"disable_live");
}
+ (BOOL)skipRecommendations {
    return BHTestModeFlag(@"skip_recommnedations");
}
+ (BOOL)likeConfirmation {
    return BHTestModeFlag(@"like_confirm");
}
+ (BOOL)likeCommentConfirmation {
    return BHTestModeFlag(@"like_comment_confirm");
}
+ (BOOL)dislikeCommentConfirmation {
    return BHTestModeFlag(@"dislike_comment_confirm");
}
+ (BOOL)followConfirmation {
    return BHTestModeFlag(@"follow_confirm");
}
+ (BOOL)feedHideShop {
    return BHTestModeFlag(@"feed_hide_shop");
}
+ (BOOL)feedHideAI {
    return BHTestModeFlag(@"feed_hide_ai");
}
+ (BOOL)feedHideSeen {
    return BHTestModeFlag(@"feed_hide_seen");
}
+ (BOOL)creatorCountry {
    return BHTestModeFlag(@"creator_country");
}
+ (BOOL)exactCounts {
    return BHTestModeFlag(@"exact_counts");
}
+ (BOOL)resumePlayback {
    return BHTestModeFlag(@"resume_playback");
}
+ (BOOL)commentFilter {
    return BHTestModeFlag(@"comment_filter");
}
+ (BOOL)ghostStoryViews {
    return BHTestModeFlag(@"ghost_story_views");
}
+ (BOOL)ghostProfileViews {
    return BHTestModeFlag(@"ghost_profile_views");
}
+ (BOOL)skipSplashAd {
    return BHTestModeFlag(@"skip_splash_ad");
}
+ (BOOL)disableTelemetry {
    return BHTestModeFlag(@"disable_telemetry");
}
+ (BOOL)cleanShareLinks {
    return BHTestModeFlag(@"clean_share_links");
}
+ (NSArray<NSString *> *)commentFilterWords {
    // comma or new line separated, matched case-insensitively against the comment text
    NSString *raw = [[NSUserDefaults standardUserDefaults] stringForKey:@"comment_filter_words"];
    NSMutableArray<NSString *> *words = [NSMutableArray array];
    for (NSString *part in [raw ?: @"" componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@",\n"]]) {
        NSString *word = [[part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
        if (word.length > 0) [words addObject:word];
    }
    return words;
}
+ (BOOL)profileSave {
    return BHTestModeFlag(@"save_profile");
}
+ (BOOL)profileCopy {
    return BHTestModeFlag(@"copy_profile_information");
}
+ (BOOL)profileVideoCount {
    return BHTestModeFlag(@"uploaded_videos");
}
+ (BOOL)alwaysOpenSafari {
    return BHTestModeFlag(@"openInBrowser");
}
+ (BOOL)regionChangingEnabled {
    return BHTestModeFlag(@"en_region");
}
+ (BOOL)speedEnabled {
    return BHTestModeFlag(@"playback_en");
}
+ (BOOL)liveActionEnabled {
    return BHTestModeFlag(@"en_livefunc");
}
+ (NSNumber *)selectedLiveAction {
    return [[NSUserDefaults standardUserDefaults] objectForKey:@"live_action"];
}
+ (NSNumber *)selectedSpeed {
    return [[NSUserDefaults standardUserDefaults] objectForKey:@"playback_speed"];
}
+ (BOOL)videoLikeCount {
    return BHTestModeFlag(@"video_like_count");
}
+ (BOOL)videoUploadDate {
    return BHTestModeFlag(@"video_upload_date");
}
+ (NSDictionary *)selectedRegion {
    return [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"region"];
}
+ (BOOL)fakeChangesEnabled {
    return BHTestModeFlag(@"en_fake");
}
+ (BOOL)fakeVerified {
    return BHTestModeFlag(@"fake_verify");
}
+ (BOOL)extendedBio {
    return BHTestModeFlag(@"extended_bio");
}
+ (BOOL)extendedComment {
    return BHTestModeFlag(@"extendedComment");
}
+ (BOOL)uploadHD {
    return BHTestModeFlag(@"upload_hd");
}
+ (BOOL)appLock {
    return BHTestModeFlag(@"padlock");
}
+ (BOOL)disableScreenshotDetection {
    return BHTestModeFlag(@"disable_screenshot_detection");
}
+ (BOOL)ghostReadReceipts {
    return BHTestModeFlag(@"ghost_read_receipts");
}
+ (BOOL)ghostTyping {
    return BHTestModeFlag(@"ghost_typing");
}
+ (BOOL)showRegionChangeOption {
    return BHTestModeFlag(@"show_region_change_option");
}
+ (BOOL)spoofTimeZoneLocale {
    return BHTestModeFlag(@"spoof_tz_locale");
}
// one representative IANA time zone per country offered in Settings -> Region
+ (NSString *)timeZoneNameForRegionCode:(NSString *)code {
    static NSDictionary<NSString *, NSString *> *zones;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        zones = @{
            @"SA": @"Asia/Riyadh", @"TW": @"Asia/Taipei", @"HK": @"Asia/Hong_Kong", @"MO": @"Asia/Macau",
            @"JP": @"Asia/Tokyo", @"KR": @"Asia/Seoul", @"GB": @"Europe/London", @"US": @"America/New_York",
            @"AU": @"Australia/Sydney", @"CA": @"America/Toronto", @"AR": @"America/Argentina/Buenos_Aires",
            @"PH": @"Asia/Manila", @"LA": @"Asia/Vientiane", @"MY": @"Asia/Kuala_Lumpur", @"TH": @"Asia/Bangkok",
            @"SG": @"Asia/Singapore", @"ID": @"Asia/Jakarta", @"VN": @"Asia/Ho_Chi_Minh", @"AI": @"America/Anguilla",
            @"PA": @"America/Panama", @"DE": @"Europe/Berlin", @"RU": @"Europe/Moscow", @"FR": @"Europe/Paris",
            @"FI": @"Europe/Helsinki", @"IT": @"Europe/Rome", @"PK": @"Asia/Karachi", @"DK": @"Europe/Copenhagen",
            @"NO": @"Europe/Oslo", @"SD": @"Africa/Khartoum", @"RO": @"Europe/Bucharest", @"AE": @"Asia/Dubai",
            @"EG": @"Africa/Cairo", @"LB": @"Asia/Beirut", @"MX": @"America/Mexico_City", @"BR": @"America/Sao_Paulo",
            @"TR": @"Europe/Istanbul", @"KW": @"Asia/Kuwait", @"DZ": @"Africa/Algiers",
        };
    });
    return zones[code.uppercaseString];
}
+ (BOOL)replaceShopWithFriends {
    return BHTestModeFlag(@"replace_shop_with_friends");
}
+ (void)cleanCache {
    NSArray <NSURL *> *DocumentFiles = [[NSFileManager defaultManager] contentsOfDirectoryAtURL:[NSURL fileURLWithPath:NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, true).firstObject] includingPropertiesForKeys:@[] options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    
    for (NSURL *file in DocumentFiles) {
        if ([file.pathExtension.lowercaseString isEqualToString:@"mp4"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"png"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"jpeg"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"mp3"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"m4a"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
    }
    
    NSArray <NSURL *> *TempFiles = [[NSFileManager defaultManager] contentsOfDirectoryAtURL:[NSURL fileURLWithPath:NSTemporaryDirectory()] includingPropertiesForKeys:@[] options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    
    for (NSURL *file in TempFiles) {
        if ([file.pathExtension.lowercaseString isEqualToString:@"mp4"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"mov"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"tmp"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"png"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"jpeg"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"mp3"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file.pathExtension.lowercaseString isEqualToString:@"m4a"]) {
            [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
        }
        if ([file hasDirectoryPath]) {
            if ([BHIManager isEmpty:file]) {
                [[NSFileManager defaultManager] removeItemAtURL:file error:nil];
            }
        }
    }
}
+ (BOOL)isEmpty:(NSURL *)url {
    NSArray *FolderFiles = [[NSFileManager defaultManager] contentsOfDirectoryAtURL:url includingPropertiesForKeys:@[] options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    if (FolderFiles.count == 0) {
        return true;
    } else {
        return false;
    }
}
+ (void)showSaveVC:(id)item {
    UIActivityViewController *acVC = [[UIActivityViewController alloc] initWithActivityItems:item applicationActivities:nil];
    if (is_iPad()) {
        acVC.popoverPresentationController.sourceView = topMostController().view;
        acVC.popoverPresentationController.sourceRect = CGRectMake(topMostController().view.bounds.size.width / 2.0, topMostController().view.bounds.size.height / 2.0, 1.0, 1.0);
    }
    [topMostController() presentViewController:acVC animated:true completion:nil];
}
+ (void)saveMedia:(id)newFilePath fileExtension:(id)fileextension {
    NSArray *imageExtensions = @[@"png", @"jpg", @"jpeg", @"gif", @"tiff", @"bmp", @"heif", @"heic", @"webp", @"svg"];
    NSArray *videoExtensions = @[@"mp4", @"mov", @"avi", @"mkv", @"wmv", @"flv", @"webm"];
    [[PHPhotoLibrary sharedPhotoLibrary] performChanges:^{
        PHAssetResourceCreationOptions *options = [[PHAssetResourceCreationOptions alloc] init];
        if ([videoExtensions containsObject:fileextension]) {
            [[PHAssetCreationRequest creationRequestForAsset] addResourceWithType:PHAssetResourceTypeVideo fileURL:newFilePath options:options];
        } else if ([imageExtensions containsObject:fileextension]) {
            [[PHAssetCreationRequest creationRequestForAsset] addResourceWithType:PHAssetResourceTypePhoto fileURL:newFilePath options:options];
        } else {
            NSLog(@"Unsupported file type: %@", fileextension);
        }
    } completionHandler:^(BOOL success, NSError * _Nullable error) {
        if (success) {
            NSLog(@"Media saved to Camera Roll successfully.");
        } else {
            NSLog(@"Error saving media to Camera Roll: %@", error);
        }
    }];
}

+ (NSString *)getDownloadingPersent:(float)per {
    NSNumberFormatter *numberFormatter = [[NSNumberFormatter alloc] init];
    [numberFormatter setNumberStyle:NSNumberFormatterPercentStyle];
    NSNumber *number = [NSNumber numberWithFloat:per];
    return [numberFormatter stringFromNumber:number];
}
+ (NSNumber *)offlineVideosLimit {
    return [[NSUserDefaults standardUserDefaults] objectForKey:@"offline_videos_limit"];
}
+ (NSDictionary *)abOverrides {
    return [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"ab_overrides"];
}
@end