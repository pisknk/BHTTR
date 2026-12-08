//
//  ViewController.m
//  StaticTableView
//
//  Created by raul on 08/10/2024.
//

#import "ViewController.h"
#import "CountryTable.h"
#import "LiveActions.h"
#import "PlaybackSpeed.h"
#import "OfflineVideosLimit.h"
#import "LabsViewController.h"
#import "BHDebugReport.h"
#import "BHTestMode.h"
#import "../JGProgressHUD/JGProgressHUD.h"

static void BHPush(UIViewController *from, UIViewController *to) {
    to.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [from.navigationController pushViewController:to animated:YES];
}

static void BHOpenURL(NSString *string) {
    NSURL *url = [NSURL URLWithString:string];
    if (url) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    }
}

static void BHShareFile(UIViewController *controller, NSURL *fileURL) {
    if (!fileURL) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Report failed" message:@"The report file couldn't be written." preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [controller presentViewController:alert animated:YES completion:nil];
        return;
    }
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL] applicationActivities:nil];
    share.popoverPresentationController.sourceView = controller.view;
    share.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(controller.view.bounds), CGRectGetMidY(controller.view.bounds), 1, 1);
    [controller presentViewController:share animated:YES completion:nil];
}

static void BHRunDiagnostic(UIViewController *controller, NSString *fileName, NSString *(^mainThreadPart)(void), NSString *(^backgroundPart)(void)) {
    JGProgressHUD *hud = [JGProgressHUD progressHUDWithStyle:JGProgressHUDStyleDark];
    hud.textLabel.text = @"Collecting…";
    [hud showInView:controller.navigationController.view ?: controller.view];
    [BHDebugReport writeReportNamed:fileName mainThreadPart:mainThreadPart backgroundPart:backgroundPart completion:^(NSURL *fileURL) {
        [hud dismiss];
        BHShareFile(controller, fileURL);
    }];
}

static void BHPromptThenRun(UIViewController *controller, NSString *title, NSString *placeholder, void (^run)(NSString *query)) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = placeholder;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Search" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *query = [alert.textFields.firstObject.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (query.length > 0) {
            run(query);
        }
    }]];
    [controller presentViewController:alert animated:YES completion:nil];
}

// closes the settings, waits for the user to open the screen of interest, then captures it
static void BHSnapshotScreen(UIViewController *controller) {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Snapshot a Screen" message:@"Settings will close. Open the screen you want captured within 5 seconds; the share sheet appears when it's done." preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Start" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIViewController *presenter = controller.navigationController.presentingViewController;
        [presenter dismissViewControllerAnimated:YES completion:^{
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [BHDebugReport writeReportNamed:@"BHTTR-screen" mainThreadPart:^NSString *{ return [BHDebugReport screenReport]; } backgroundPart:nil completion:^(NSURL *fileURL) {
                    BHShareFile([BHDebugReport topViewController], fileURL);
                }];
            });
        }];
    }]];
    [controller presentViewController:alert animated:YES completion:nil];
}

@implementation ViewController

- (instancetype)init {
    self = [super initWithTitle:@"BHTikTok++" iconColor:nil sections:@[]];
    if (self) {
        self.sections = [self rootSections];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationController.navigationBar.prefersLargeTitles = YES;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    if (self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(doneTapped)];
    }
}

- (void)doneTapped {
    [self.navigationController dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - categories

- (BHSettingsItem *)categoryWithTitle:(NSString *)title icon:(NSString *)icon color:(UIColor *)color sections:(NSArray<BHSettingsSection *> *)sections {
    return [[BHSettingsItem navigationWithTitle:title icon:icon value:nil action:^(UIViewController *controller) {
        BHPush(controller, [[BHSettingsListViewController alloc] initWithTitle:title iconColor:color sections:sections]);
    }] withIconColor:color];
}

- (NSArray<BHSettingsSection *> *)rootSections {
    return @[
        [BHSettingsSection sectionWithTitle:nil footer:nil items:@[
            [self categoryWithTitle:@"Feed" icon:@"play.rectangle.fill" color:[UIColor systemPinkColor] sections:[self feedSections]],
            [self categoryWithTitle:@"Playback" icon:@"play.circle.fill" color:[UIColor systemOrangeColor] sections:[self playbackSections]],
            [self categoryWithTitle:@"Downloads" icon:@"arrow.down.circle.fill" color:[UIColor systemBlueColor] sections:[self downloadSections]],
            [self categoryWithTitle:@"Profile" icon:@"person.crop.circle.fill" color:[UIColor systemIndigoColor] sections:[self profileSections]],
            [self categoryWithTitle:@"Interactions" icon:@"hand.tap.fill" color:[UIColor systemRedColor] sections:[self interactionSections]],
            [self categoryWithTitle:@"Privacy & Security" icon:@"lock.shield.fill" color:[UIColor systemGreenColor] sections:[self privacySections]],
            [self categoryWithTitle:@"Region" icon:@"globe" color:[UIColor systemTealColor] sections:[self regionSections]],
        ]],
        [BHSettingsSection sectionWithTitle:@"Advanced" footer:nil items:@[
            [[BHSettingsItem navigationWithTitle:@"Labs" icon:@"flask.fill" value:nil action:^(UIViewController *controller) {
                BHPush(controller, [LabsViewController new]);
            }] withIconColor:[UIColor systemPurpleColor]],
            [self categoryWithTitle:@"Developer" icon:@"hammer.fill" color:[UIColor systemGrayColor] sections:[self developerSections]],
        ]],
        [BHSettingsSection sectionWithTitle:@"About" footer:@"BHTTR is free and open source." items:@[
            [[BHSettingsItem linkWithTitle:@"Neil Bayron (pisknk)" detail:@"GitHub Page" icon:@"person.fill" action:^(UIViewController *controller) {
                BHOpenURL(@"https://github.com/pisknk");
            }] withIconColor:[UIColor systemGrayColor]],
            [[BHSettingsItem linkWithTitle:@"BHTTR" detail:@"Source Code & Updates" icon:@"chevron.left.forwardslash.chevron.right" action:^(UIViewController *controller) {
                BHOpenURL(@"https://github.com/pisknk/BHTTR");
            }] withIconColor:[UIColor systemGrayColor]],
        ]],
    ];
}

#pragma mark - pages

- (NSArray<BHSettingsSection *> *)feedSections {
    return @[
        [BHSettingsSection sectionWithTitle:@"Content" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Hide Ads" detail:@"Remove ads from the feed" key:@"hide_ads" icon:@"nosign"],
            [BHSettingsItem switchWithTitle:@"Disable Sensitive Content Filter" detail:@"Don't cover videos marked as sensitive" key:@"disable_unsensitive" icon:@"eye.trianglebadge.exclamationmark"],
            [BHSettingsItem switchWithTitle:@"Disable Warnings" detail:@"Hide warning labels on videos" key:@"disable_warnings" icon:@"exclamationmark.triangle"],
            [BHSettingsItem switchWithTitle:@"Disable Live Streams" detail:@"Remove live streams from the feed" key:@"disable_live" icon:@"video.slash"],
            [BHSettingsItem switchWithTitle:@"Skip Recommendations" detail:@"Skip recommended account cards" key:@"skip_recommnedations" icon:@"forward.end"],
            [BHSettingsItem switchWithTitle:@"Skip Splash Ad" detail:@"Don't show the full-screen ad when TikTok opens" key:@"skip_splash_ad" icon:@"rectangle.slash"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Feed Filter" footer:@"Only filters the For You feed: profiles, links, search and DMs still show everything. Seen videos are remembered on this device only (up to 5,000)." items:@[
            [BHSettingsItem switchWithTitle:@"Hide Shop Videos" detail:@"Remove videos that sell products" key:@"feed_hide_shop" icon:@"bag"],
            [BHSettingsItem switchWithTitle:@"Hide AI-Generated Videos" detail:@"Remove videos TikTok labels as AI-generated" key:@"feed_hide_ai" icon:@"sparkles"],
            [BHSettingsItem switchWithTitle:@"Hide Videos You've Seen" detail:@"Remove videos you've already watched for 2 seconds or more" key:@"feed_hide_seen" icon:@"eye.slash.circle"],
            [[BHSettingsItem linkWithTitle:@"Clear Seen Videos" detail:@"Forget every video marked as seen" icon:@"trash" action:^(UIViewController *controller) {
                [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"bh_seen_item_ids"];
                [[NSNotificationCenter defaultCenter] postNotificationName:@"com.bhttr.clear-seen-videos" object:nil];
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Seen videos cleared" message:nil preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [controller presentViewController:alert animated:YES completion:nil];
            }] dependsOn:@"feed_hide_seen"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Interface" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Show/Hide UI Button" detail:@"Add a button that hides the video overlay" key:@"remove_elements_button" icon:@"eye.slash"],
            [BHSettingsItem switchWithTitle:@"Show Progress Bar" detail:@"Always show a draggable progress bar" key:@"show_porgress_bar" icon:@"slider.horizontal.3"],
            [BHSettingsItem switchWithTitle:@"Transparent Comments" detail:@"Make the comment panel slightly see-through" key:@"transparent_commnet" icon:@"bubble.left.and.bubble.right"],
            [BHSettingsItem switchWithTitle:@"Show Usernames" detail:@"Show @username instead of the display name" key:@"show_username" icon:@"at"],
            [BHSettingsItem switchWithTitle:@"Upload Region" detail:@"Show the upload region flag next to the author" key:@"upload_region" icon:@"flag"],
            [BHSettingsItem switchWithTitle:@"Creator Country" detail:@"Show the creator's account country after their name, when TikTok sends it" key:@"creator_country" icon:@"globe"],
            [BHSettingsItem switchWithTitle:@"Exact Counts" detail:@"Show 1,234,567 instead of 1.2M" key:@"exact_counts" icon:@"number.circle"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Tab Bar" footer:@"Restart TikTok after changing." items:@[
            [BHSettingsItem switchWithTitle:@"Replace Shop with Friends" detail:@"Show the Friends tab instead of Shop" key:@"replace_shop_with_friends" icon:@"person.2.fill"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Live Button" footer:@"Choose what the LIVE button at the top of the feed does." items:@[
            [BHSettingsItem switchWithTitle:@"Custom Live Button Action" detail:nil key:@"en_livefunc" icon:@"antenna.radiowaves.left.and.right"],
            [[BHSettingsItem navigationWithTitle:@"Action" icon:@"list.bullet" value:^NSString *{
                NSArray *titles = @[@"Default", @"BHTikTok++ Settings", @"Playback Speed"];
                NSInteger index = [[[NSUserDefaults standardUserDefaults] objectForKey:@"live_action"] integerValue];
                return (index >= 0 && index < (NSInteger)titles.count) ? titles[index] : titles[0];
            } action:^(UIViewController *controller) {
                BHPush(controller, [LiveActions new]);
            }] dependsOn:@"en_livefunc"],
        ]],
    ];
}

- (NSArray<BHSettingsSection *> *)playbackSections {
    return @[
        [BHSettingsSection sectionWithTitle:@"Playback" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Auto Play Next Video" detail:@"Scroll to the next video when one finishes" key:@"auto_play" icon:@"play.circle"],
            [BHSettingsItem switchWithTitle:@"Stop Looping" detail:@"Don't replay videos when they finish" key:@"stop_play" icon:@"stop.circle"],
            [BHSettingsItem switchWithTitle:@"Resume Where You Left Off" detail:@"Continue videos of a minute or longer from where you stopped" key:@"resume_playback" icon:@"play.square.stack"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Speed" footer:@"Keep the chosen speed for every video." items:@[
            [BHSettingsItem switchWithTitle:@"Persistent Playback Speed" detail:nil key:@"playback_en" icon:@"gauge"],
            [[BHSettingsItem navigationWithTitle:@"Speed" icon:@"speedometer" value:^NSString *{
                NSNumber *speed = [[NSUserDefaults standardUserDefaults] objectForKey:@"playback_speed"];
                return speed ? [NSString stringWithFormat:@"%@x", speed] : @"Not set";
            } action:^(UIViewController *controller) {
                BHPush(controller, [PlaybackSpeed new]);
            }] dependsOn:@"playback_en"],
        ]],
    ];
}

- (NSArray<BHSettingsSection *> *)downloadSections {
    return @[
        [BHSettingsSection sectionWithTitle:@"Downloads" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Download Button" detail:@"Add a download & copy menu button to videos" key:@"download_button" icon:@"arrow.down.circle"],
            [BHSettingsItem switchWithTitle:@"Use Share Sheet" detail:@"Share downloads instead of saving them straight to Photos" key:@"share_sheet" icon:@"square.and.arrow.up"],
            [BHSettingsItem switchWithTitle:@"Remove Watermark" detail:@"Remove TikTok's default watermark" key:@"remove_watermark" icon:@"wand.and.stars"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Offline Videos" footer:@"How many videos TikTok keeps for offline viewing. Default keeps TikTok's own limit." items:@[
            [BHSettingsItem navigationWithTitle:@"Videos Limit" icon:@"tray.and.arrow.down" value:^NSString *{
                NSNumber *limit = [[NSUserDefaults standardUserDefaults] objectForKey:@"offline_videos_limit"];
                return (limit != nil && [limit integerValue] > 0) ? [NSString stringWithFormat:@"%@ videos", limit] : @"Default";
            } action:^(UIViewController *controller) {
                BHPush(controller, [OfflineVideosLimit new]);
            }],
        ]],
    ];
}

- (NSArray<BHSettingsSection *> *)profileSections {
    return @[
        [BHSettingsSection sectionWithTitle:@"Profile" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Save Profile Pictures" detail:@"Long-press a profile picture to save it to Photos" key:@"save_profile" icon:@"photo.on.rectangle"],
            [BHSettingsItem switchWithTitle:@"Copy Profile Info" detail:@"Long-press a profile or bio to copy its details" key:@"copy_profile_information" icon:@"doc.on.doc"],
            [BHSettingsItem switchWithTitle:@"Video Like Count" detail:@"Show like counts on profile video grids" key:@"video_like_count" icon:@"heart"],
            [BHSettingsItem switchWithTitle:@"Video Upload Date" detail:@"Show upload dates on profile video grids" key:@"video_upload_date" icon:@"calendar"],
            [BHSettingsItem switchWithTitle:@"Profile Video Count" detail:@"Show how many videos a profile has posted" key:@"uploaded_videos" icon:@"number"],
            [BHSettingsItem switchWithTitle:@"Extended Bio" detail:@"Raise the bio limit to 222 characters" key:@"extended_bio" icon:@"text.alignleft"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Fake Profile" footer:@"Only changes what you see on this device." items:@[
            [BHSettingsItem switchWithTitle:@"Fake Follow Counts" detail:@"Show custom follower and following counts" key:@"en_fake" icon:@"wand.and.rays"],
            [[BHSettingsItem textFieldWithTitle:@"Followers" placeholder:@"0" key:@"follower_count" icon:@"person.2"] dependsOn:@"en_fake"],
            [[BHSettingsItem textFieldWithTitle:@"Following" placeholder:@"0" key:@"following_count" icon:@"person.badge.plus"] dependsOn:@"en_fake"],
            [BHSettingsItem switchWithTitle:@"Fake Verified Badge" detail:@"Show a verified badge on your profile" key:@"fake_verify" icon:@"checkmark.seal.fill"],
        ]],
    ];
}

- (NSArray<BHSettingsSection *> *)interactionSections {
    return @[
        [BHSettingsSection sectionWithTitle:@"Confirmations" footer:@"Ask before the action goes through." items:@[
            [BHSettingsItem switchWithTitle:@"Confirm Likes" detail:nil key:@"like_confirm" icon:@"heart.circle"],
            [BHSettingsItem switchWithTitle:@"Confirm Comment Likes" detail:nil key:@"like_comment_confirm" icon:@"hand.thumbsup"],
            [BHSettingsItem switchWithTitle:@"Confirm Comment Dislikes" detail:nil key:@"dislike_comment_confirm" icon:@"hand.thumbsdown"],
            [BHSettingsItem switchWithTitle:@"Confirm Follows" detail:nil key:@"follow_confirm" icon:@"person.crop.circle.badge.plus"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Comments & Uploads" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Extended Comments" detail:@"Raise the comment limit to 500 characters" key:@"extendedComment" icon:@"text.bubble"],
            [BHSettingsItem switchWithTitle:@"Always Upload in HD" detail:@"Force HD quality when posting videos" key:@"upload_hd" icon:@"arrow.up.circle"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Comment Filter" footer:@"Hides comments that contain any of these words. Separate words with commas. Not case-sensitive." items:@[
            [BHSettingsItem switchWithTitle:@"Filter Comments" detail:nil key:@"comment_filter" icon:@"line.3.horizontal.decrease.circle"],
            [[BHSettingsItem textFieldWithTitle:@"Words" placeholder:@"spoiler, giveaway" key:@"comment_filter_words" icon:@"textformat"] dependsOn:@"comment_filter"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Links" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Open Links in Safari" detail:@"Use Safari instead of TikTok's in-app browser" key:@"openInBrowser" icon:@"safari"],
        ]],
    ];
}

- (NSArray<BHSettingsSection *> *)privacySections {
    return @[
        [BHSettingsSection sectionWithTitle:@"Ghost Mode" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"Hide Read Receipts" detail:@"Read DMs without sending seen receipts" key:@"ghost_read_receipts" icon:@"envelope.open"],
            [BHSettingsItem switchWithTitle:@"Hide Typing Indicator" detail:@"Type without showing that you're typing" key:@"ghost_typing" icon:@"ellipsis.bubble"],
            [BHSettingsItem switchWithTitle:@"Hide Story Views" detail:@"Watch stories without appearing in the viewer list" key:@"ghost_story_views" icon:@"circle.dashed"],
            [BHSettingsItem switchWithTitle:@"Hide Profile Views" detail:@"Visit profiles without appearing in their profile views" key:@"ghost_profile_views" icon:@"person.crop.circle.badge.questionmark"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Tracking" footer:@"Telemetry blocking covers TikTok's analytics SDKs. Some reporting comes from TikTok's C++ code and can't be blocked. To stop watch history, use TikTok's own switch: Settings and privacy > Activity center > Watch history." items:@[
            [BHSettingsItem switchWithTitle:@"Turn Off Telemetry" detail:@"Drop analytics events before TikTok sends them" key:@"disable_telemetry" icon:@"antenna.radiowaves.left.and.right.slash"],
            [BHSettingsItem switchWithTitle:@"Clean Share Links" detail:@"Leave out your sharer ID and strip tracking from copied tiktok.com links" key:@"clean_share_links" icon:@"link"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Security" footer:nil items:@[
            [BHSettingsItem switchWithTitle:@"App Lock" detail:@"Require Face ID, Touch ID or your passcode to open TikTok. Needs a device passcode." key:@"padlock" icon:@"faceid"],
            [BHSettingsItem switchWithTitle:@"Bypass Screenshot Detection" detail:@"Take screenshots without notifications or the share popup" key:@"disable_screenshot_detection" icon:@"camera.viewfinder"],
        ]],
    ];
}

- (NSArray<BHSettingsSection *> *)regionSections {
    return @[
        [BHSettingsSection sectionWithTitle:@"Region Spoofing" footer:@"Makes TikTok think you're in the selected country." items:@[
            [BHSettingsItem switchWithTitle:@"Enable Region Changing" detail:nil key:@"en_region" icon:@"globe"],
            [[BHSettingsItem navigationWithTitle:@"Region" icon:@"map" value:^NSString *{
                NSDictionary *region = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"region"];
                return region[@"area"] ?: @"None";
            } action:^(UIViewController *controller) {
                BHPush(controller, [CountryTable new]);
            }] dependsOn:@"en_region"],
            [[BHSettingsItem switchWithTitle:@"Spoof Time Zone & Locale" detail:@"Also report the country's time zone and region from iOS. Times in TikTok show in that time zone. Restart TikTok after changing." key:@"spoof_tz_locale" icon:@"clock"] dependsOn:@"en_region"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Official Region Change" footer:@"Uses TikTok's own region change flow. TikTok's servers still decide whether your account is eligible." items:@[
            [BHSettingsItem switchWithTitle:@"Show Region Change Option" detail:@"Show TikTok's official region change entry in its settings" key:@"show_region_change_option" icon:@"arrow.triangle.2.circlepath"],
            [BHSettingsItem linkWithTitle:@"Change Region (Official)" detail:@"Open TikTok's region change page directly" icon:@"arrow.up.right.square" action:^(UIViewController *controller) {
                // Open TikTok's official change-region page (found in MusicallyCore 46.5.0:
                // https://www.tiktok.com/tpp/inapp/pns_product_poseidon/change-region-selector.html)
                // inside TikTok's own webview via the aweme://webview route, so the page keeps its
                // com.pns.changeregion JS bridge. Bypasses the server-driven entrance gating entirely.
                NSString *target = @"https://www.tiktok.com/tpp/inapp/pns_product_poseidon/change-region-selector.html";
                NSMutableCharacterSet *allowed = [[NSCharacterSet alphanumericCharacterSet] mutableCopy];
                [allowed addCharactersInString:@"-._~"];
                NSString *encoded = [target stringByAddingPercentEncodingWithAllowedCharacters:allowed];
                BHOpenURL([NSString stringWithFormat:@"aweme://webview/?hide_nav_bar=1&use_spark=1&show_loading=1&url=%@", encoded]);
            }],
        ]],
    ];
}

- (NSArray<BHSettingsSection *> *)developerSections {
    return @[
        [BHSettingsSection sectionWithTitle:@"FLEX" footer:@"Developers only. Needs FLEX injected separately and takes effect on the next launch. Don't touch it if you don't know what you are doing." items:@[
            [BHSettingsItem switchWithTitle:@"Enable FLEX" detail:nil key:@"flex_enebaled" icon:@"ladybug"],
        ]],
        [BHSettingsSection sectionWithTitle:@"Health" footer:nil items:@[
            [BHSettingsItem linkWithTitle:@"Hook Health Check" detail:@"Which tweak hooks attach in this TikTok version" icon:@"stethoscope" action:^(UIViewController *controller) {
                BHRunDiagnostic(controller, @"BHTTR-hook-health", ^NSString *{ return [BHDebugReport hookHealthReport]; }, nil);
            }],
            [BHSettingsItem linkWithTitle:@"Region Report" detail:@"What system and TikTok region APIs return right now" icon:@"mappin.and.ellipse" action:^(UIViewController *controller) {
                BHRunDiagnostic(controller, @"BHTTR-region", ^NSString *{ return [BHDebugReport regionReport]; }, nil);
            }],
        ]],
        [BHSettingsSection sectionWithTitle:@"Test Mode" footer:@"Runs for the next launch only. Every setting reads as on (except App Lock, region spoof and time zone spoof, which keep your saved values) and every hook counts its calls. Your saved settings don't change. Turn it on, fully close TikTok, open it again, use the feed, profiles, comments and LIVE for a minute, then export the report." items:@[
            [BHSettingsItem switchWithTitle:@"Test Mode on Next Launch" detail:@"Turns itself off once TikTok restarts" key:@"bh_test_mode_armed" icon:@"testtube.2"],
            [BHSettingsItem linkWithTitle:@"Test Mode Report" detail:@"Which hooks fired, which never did, and what features changed" icon:@"checklist" action:^(UIViewController *controller) {
                BHRunDiagnostic(controller, @"BHTTR-test-mode", ^NSString *{ return BHTestModeReport(); }, nil);
            }],
        ]],
        [BHSettingsSection sectionWithTitle:@"Screens" footer:nil items:@[
            [BHSettingsItem linkWithTitle:@"Snapshot a Screen" detail:@"Closes settings, captures the screen you open within 5 seconds" icon:@"viewfinder" action:^(UIViewController *controller) {
                BHSnapshotScreen(controller);
            }],
            [BHSettingsItem linkWithTitle:@"Export Tab Bar Report" detail:@"Tab bar views plus tab bar, shop and friends classes" icon:@"dock.rectangle" action:^(UIViewController *controller) {
                BHRunDiagnostic(controller, @"BHTTR-tabbar", ^NSString *{ return [BHDebugReport tabBarViewsReport]; }, ^NSString *{
                    // list everything related, but dump only the tab bar machinery (an alphabetical
                    // 300-class cap otherwise spends the dumps on unrelated A-G classes)
                    return [BHDebugReport classSearchReport:@"tab.?bar|shop|mall|friend|commerce" dumpPattern:@"^(TTK|AWE)Tab(B|b)ar|TabSelector$|^TTKFriendsContainer|^TikTokTabBar(Impl)?\\."];
                });
            }],
        ]],
        [BHSettingsSection sectionWithTitle:@"Runtime" footer:@"Reads class names, methods, properties and ivars from TikTok's own binaries inside the running app, so hooks can be written without a decrypted IPA. Reports contain no personal data. Large searches can take a few seconds." items:@[
            [BHSettingsItem linkWithTitle:@"Search Classes…" detail:@"Regex on class names, with full class dumps" icon:@"magnifyingglass" action:^(UIViewController *controller) {
                BHPromptThenRun(controller, @"Search Classes", @"Regular expression, case-insensitive (e.g. TabBar|Friend)", ^(NSString *query) {
                    BHRunDiagnostic(controller, @"BHTTR-classes", ^NSString *{ return [BHDebugReport reportHeader:@"class search"]; }, ^NSString *{
                        return [BHDebugReport classSearchReport:query];
                    });
                });
            }],
            [BHSettingsItem linkWithTitle:@"Search Methods…" detail:@"Find which classes implement a selector" icon:@"function" action:^(UIViewController *controller) {
                BHPromptThenRun(controller, @"Search Methods", @"Part of a method name (e.g. storeRegion)", ^(NSString *query) {
                    BHRunDiagnostic(controller, @"BHTTR-methods", ^NSString *{ return [BHDebugReport reportHeader:@"method search"]; }, ^NSString *{
                        return [BHDebugReport methodSearchReport:query];
                    });
                });
            }],
            [BHSettingsItem linkWithTitle:@"Export All Class Names" detail:@"Every class in TikTok's binaries" icon:@"list.bullet.rectangle" action:^(UIViewController *controller) {
                BHRunDiagnostic(controller, @"BHTTR-all-classes", ^NSString *{ return [BHDebugReport reportHeader:@"all classes"]; }, ^NSString *{
                    return [BHDebugReport allClassNamesReport];
                });
            }],
        ]],
    ];
}

@end
