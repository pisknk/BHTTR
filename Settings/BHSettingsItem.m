//
//  BHSettingsItem.m
//  StaticTableView
//

#import "BHSettingsItem.h"

@implementation BHSettingsItem

+ (instancetype)itemWithType:(BHSettingsItemType)type title:(NSString *)title icon:(NSString *)icon {
    BHSettingsItem *item = [self new];
    item.type = type;
    item.title = title;
    item.icon = icon;
    return item;
}

+ (instancetype)switchWithTitle:(NSString *)title detail:(NSString *)detail key:(NSString *)key icon:(NSString *)icon {
    BHSettingsItem *item = [self itemWithType:BHSettingsItemTypeSwitch title:title icon:icon];
    item.detail = detail;
    item.key = key;
    return item;
}

+ (instancetype)textFieldWithTitle:(NSString *)title placeholder:(NSString *)placeholder key:(NSString *)key icon:(NSString *)icon {
    BHSettingsItem *item = [self itemWithType:BHSettingsItemTypeTextField title:title icon:icon];
    item.placeholder = placeholder;
    item.key = key;
    return item;
}

+ (instancetype)navigationWithTitle:(NSString *)title icon:(NSString *)icon value:(BHSettingsValueProvider)value action:(BHSettingsAction)action {
    BHSettingsItem *item = [self itemWithType:BHSettingsItemTypeNavigation title:title icon:icon];
    item.valueProvider = value;
    item.action = action;
    return item;
}

+ (instancetype)linkWithTitle:(NSString *)title detail:(NSString *)detail icon:(NSString *)icon action:(BHSettingsAction)action {
    BHSettingsItem *item = [self itemWithType:BHSettingsItemTypeLink title:title icon:icon];
    item.detail = detail;
    item.action = action;
    return item;
}

- (instancetype)dependsOn:(NSString *)key {
    self.dependsOnKey = key;
    return self;
}

- (instancetype)withIconColor:(UIColor *)color {
    self.iconColor = color;
    return self;
}

@end

@implementation BHSettingsSection

+ (instancetype)sectionWithTitle:(NSString *)title footer:(NSString *)footer items:(NSArray<BHSettingsItem *> *)items {
    BHSettingsSection *section = [self new];
    section.title = title;
    section.footer = footer;
    section.items = items;
    return section;
}

@end
