//
//  BHSettingsItem.h
//  StaticTableView
//
//  Declarative model for the settings screens: a page is a list of sections,
//  a section is a list of items. Rendered by BHSettingsListViewController.
//

#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, BHSettingsItemType) {
    BHSettingsItemTypeSwitch,     // UISwitch bound to an NSUserDefaults bool
    BHSettingsItemTypeTextField,  // UITextField bound to an NSUserDefaults string
    BHSettingsItemTypeNavigation, // disclosure row with an optional value on the right
    BHSettingsItemTypeLink,       // opens something outside the settings (URL, TikTok page)
};

typedef NSString *(^BHSettingsValueProvider)(void);
typedef void (^BHSettingsAction)(UIViewController *controller);

@interface BHSettingsItem : NSObject
@property (nonatomic, assign) BHSettingsItemType type;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *icon;          // SF Symbol name
@property (nonatomic, strong) UIColor *iconColor;    // tile color, falls back to the page color
@property (nonatomic, copy) NSString *placeholder;
@property (nonatomic, copy) NSString *dependsOnKey;  // row is disabled while this bool key is off
@property (nonatomic, copy) BHSettingsValueProvider valueProvider;
@property (nonatomic, copy) BHSettingsAction action;

+ (instancetype)switchWithTitle:(NSString *)title detail:(NSString *)detail key:(NSString *)key icon:(NSString *)icon;
+ (instancetype)textFieldWithTitle:(NSString *)title placeholder:(NSString *)placeholder key:(NSString *)key icon:(NSString *)icon;
+ (instancetype)navigationWithTitle:(NSString *)title icon:(NSString *)icon value:(BHSettingsValueProvider)value action:(BHSettingsAction)action;
+ (instancetype)linkWithTitle:(NSString *)title detail:(NSString *)detail icon:(NSString *)icon action:(BHSettingsAction)action;
- (instancetype)dependsOn:(NSString *)key;
- (instancetype)withIconColor:(UIColor *)color;
@end

@interface BHSettingsSection : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *footer;
@property (nonatomic, copy) NSArray<BHSettingsItem *> *items;

+ (instancetype)sectionWithTitle:(NSString *)title footer:(NSString *)footer items:(NSArray<BHSettingsItem *> *)items;
@end
