//
//  BHSettingsListViewController.m
//  StaticTableView
//

#import "BHSettingsListViewController.h"

@interface BHKeyedSwitch : UISwitch
@property (nonatomic, copy) NSString *key;
@end
@implementation BHKeyedSwitch
@end

@interface BHKeyedTextField : UITextField
@property (nonatomic, copy) NSString *key;
@end
@implementation BHKeyedTextField
@end

// iOS Settings style icon: white SF Symbol on a colored rounded square
static UIImage *BHIconTile(NSString *symbol, UIColor *color) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
    UIImage *glyph = [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithTintColor:[UIColor whiteColor] renderingMode:UIImageRenderingModeAlwaysOriginal];
    CGFloat side = 29.0;
    CGFloat maxGlyph = 19.0;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [color setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, side, side) cornerRadius:6.5] fill];
        if (glyph) {
            CGSize size = glyph.size;
            CGFloat scale = MIN(1.0, MIN(maxGlyph / size.width, maxGlyph / size.height));
            CGSize drawn = CGSizeMake(size.width * scale, size.height * scale);
            [glyph drawInRect:CGRectMake((side - drawn.width) / 2.0, (side - drawn.height) / 2.0, drawn.width, drawn.height)];
        }
    }];
}

@implementation BHSettingsListViewController

- (instancetype)initWithTitle:(NSString *)title iconColor:(UIColor *)iconColor sections:(NSArray<BHSettingsSection *> *)sections {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        self.title = title;
        _iconColor = iconColor;
        _sections = [sections copy];
    }
    return self;
}

- (void)loadView {
    // table as the root view so large titles collapse while scrolling
    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.view = self.tableView;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // values may have changed in a pushed picker
    [self.tableView reloadData];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.view endEditing:YES];
}

#pragma mark - helpers

- (BHSettingsItem *)itemAtIndexPath:(NSIndexPath *)indexPath {
    return self.sections[indexPath.section].items[indexPath.row];
}

- (BOOL)isItemEnabled:(BHSettingsItem *)item {
    return item.dependsOnKey.length == 0 || [[NSUserDefaults standardUserDefaults] boolForKey:item.dependsOnKey];
}

- (UIToolbar *)keyboardToolbar {
    UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    UIBarButtonItem *space = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *done = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(dismissKeyboard)];
    toolbar.items = @[space, done];
    [toolbar sizeToFit];
    return toolbar;
}

- (void)dismissKeyboard {
    [self.view endEditing:YES];
}

- (void)reloadItemsDependingOnKey:(NSString *)key {
    NSMutableArray<NSIndexPath *> *indexPaths = [NSMutableArray array];
    [self.sections enumerateObjectsUsingBlock:^(BHSettingsSection *section, NSUInteger sectionIndex, BOOL *stop) {
        [section.items enumerateObjectsUsingBlock:^(BHSettingsItem *item, NSUInteger row, BOOL *innerStop) {
            if ([item.dependsOnKey isEqualToString:key]) {
                [indexPaths addObject:[NSIndexPath indexPathForRow:row inSection:sectionIndex]];
            }
        }];
    }];
    if (indexPaths.count > 0) {
        [self.tableView reloadRowsAtIndexPaths:indexPaths withRowAnimation:UITableViewRowAnimationNone];
    }
}

#pragma mark - UITableView DataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].items.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.sections[section].title;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return self.sections[section].footer;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    BHSettingsItem *item = [self itemAtIndexPath:indexPath];
    BOOL enabled = [self isItemEnabled:item];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

    UITableViewCellStyle style = item.type == BHSettingsItemTypeNavigation ? UITableViewCellStyleValue1 : UITableViewCellStyleSubtitle;
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:nil];
    cell.textLabel.text = item.title;
    cell.textLabel.numberOfLines = 0;
    if (item.icon) {
        cell.imageView.image = BHIconTile(item.icon, item.iconColor ?: self.iconColor ?: [UIColor systemBlueColor]);
    }
    if (item.type != BHSettingsItemTypeNavigation) {
        cell.detailTextLabel.text = item.detail;
        cell.detailTextLabel.numberOfLines = 0;
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    }

    switch (item.type) {
        case BHSettingsItemTypeSwitch: {
            BHKeyedSwitch *switchView = [BHKeyedSwitch new];
            switchView.key = item.key;
            switchView.on = [defaults boolForKey:item.key];
            switchView.enabled = enabled;
            [switchView addTarget:self action:@selector(switchToggled:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = switchView;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            break;
        }
        case BHSettingsItemTypeTextField: {
            BHKeyedTextField *textField = [[BHKeyedTextField alloc] initWithFrame:CGRectMake(0, 0, 120, 30)];
            textField.key = item.key;
            textField.text = [defaults stringForKey:item.key];
            textField.placeholder = item.placeholder;
            textField.textAlignment = NSTextAlignmentRight;
            textField.keyboardType = UIKeyboardTypeNumberPad;
            textField.inputAccessoryView = [self keyboardToolbar];
            textField.delegate = self;
            textField.enabled = enabled;
            [textField addTarget:self action:@selector(textFieldChanged:) forControlEvents:UIControlEventEditingChanged];
            cell.accessoryView = textField;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            break;
        }
        case BHSettingsItemTypeNavigation: {
            cell.detailTextLabel.text = item.valueProvider ? item.valueProvider() : nil;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            break;
        }
        case BHSettingsItemTypeLink: {
            UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.right"]];
            arrow.tintColor = [UIColor tertiaryLabelColor];
            cell.accessoryView = arrow;
            break;
        }
    }

    cell.textLabel.enabled = enabled;
    cell.detailTextLabel.enabled = enabled;
    cell.imageView.alpha = enabled ? 1.0 : 0.4;
    if (!enabled) {
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

#pragma mark - UITableView Delegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    BHSettingsItem *item = [self itemAtIndexPath:indexPath];
    if (![self isItemEnabled:item]) {
        return;
    }
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    switch (item.type) {
        case BHSettingsItemTypeSwitch: {
            // tapping anywhere on the row flips the switch
            BHKeyedSwitch *switchView = (BHKeyedSwitch *)cell.accessoryView;
            [switchView setOn:!switchView.isOn animated:YES];
            [self switchToggled:switchView];
            break;
        }
        case BHSettingsItemTypeTextField:
            [cell.accessoryView becomeFirstResponder];
            break;
        case BHSettingsItemTypeNavigation:
        case BHSettingsItemTypeLink:
            if (item.action) {
                item.action(self);
            }
            break;
    }
}

#pragma mark - Controls

- (void)switchToggled:(BHKeyedSwitch *)sender {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:sender.isOn forKey:sender.key];
    // flush right away like the old settings screen did: settings such as region spoofing are
    // read at launch, and TikTok is often killed/restarted right after changing them
    [defaults synchronize];
    [self reloadItemsDependingOnKey:sender.key];
}

- (void)textFieldChanged:(BHKeyedTextField *)sender {
    [[NSUserDefaults standardUserDefaults] setObject:sender.text forKey:sender.key];
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
    if ([textField isKindOfClass:[BHKeyedTextField class]]) {
        [self textFieldChanged:(BHKeyedTextField *)textField];
        [[NSUserDefaults standardUserDefaults] synchronize];
    }
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

@end
