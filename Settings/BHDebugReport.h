//
//  BHDebugReport.h
//  StaticTableView
//
//  Developer diagnostics: text reports built from the running TikTok, so hooks can be written and
//  checked against the installed version without a decrypted IPA (class names, methods,
//  properties and ivars come from the ObjC runtime of TikTok's own binaries).
//

#import <UIKit/UIKit.h>

@interface BHDebugReport : NSObject

// Runs mainThreadPart on the main thread (UIKit / TikTok singletons), then backgroundPart off the
// main thread (runtime scans), writes "<fileName>.txt" and calls completion on the main thread
// with the file, or nil if writing failed. Either part may be nil.
+ (void)writeReportNamed:(NSString *)fileName
          mainThreadPart:(NSString *(^)(void))mainThreadPart
          backgroundPart:(NSString *(^)(void))backgroundPart
              completion:(void (^)(NSURL *fileURL))completion;

// main thread
+ (NSString *)hookHealthReport;       // every hook in Tweak.x: does its class/method still exist?
+ (NSString *)regionReport;           // what system + TikTok region APIs return right now
+ (NSString *)screenReport;           // view controller tree + full view hierarchy of the key window
+ (NSString *)tabBarViewsReport;      // view controller tree + tab-bar-like views only

// any thread (runtime scans of TikTok's own binaries)
+ (NSString *)classSearchReport:(NSString *)pattern;   // regex, case-insensitive; full dumps of matches
// lists classes matching pattern, but only dumps those also matching dumpPattern (nil = all)
+ (NSString *)classSearchReport:(NSString *)pattern dumpPattern:(NSString *)dumpPattern;
+ (NSString *)methodSearchReport:(NSString *)query;    // selector substring, case-insensitive
+ (NSString *)allClassNamesReport;                     // every class, grouped by binary

+ (UIViewController *)topViewController;
+ (NSString *)reportHeader:(NSString *)title; // title + TikTok/iOS versions
@end
