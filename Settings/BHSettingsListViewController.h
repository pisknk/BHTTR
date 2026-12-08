//
//  BHSettingsListViewController.h
//  StaticTableView
//
//  Generic inset-grouped settings page that renders BHSettingsSection/BHSettingsItem models.
//

#import <UIKit/UIKit.h>
#import "BHSettingsItem.h"

@interface BHSettingsListViewController : UIViewController <UITableViewDelegate, UITableViewDataSource, UITextFieldDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSArray<BHSettingsSection *> *sections;
@property (nonatomic, strong) UIColor *iconColor; // tile color for items without their own

- (instancetype)initWithTitle:(NSString *)title iconColor:(UIColor *)iconColor sections:(NSArray<BHSettingsSection *> *)sections;
@end
