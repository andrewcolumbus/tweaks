// The page in Settings: drag tiles to reorder or hide them, and turn the slider on or off.
#import <Preferences/PSViewController.h>
#import <UIKit/UIKit.h>
#import "DNCore.h"

enum { kShown, kHidden, kSlider, kSectionCount };

@interface DeezNotificationsPrefsController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@end

@implementation DeezNotificationsPrefsController {
	NSMutableArray *_shown, *_hidden;
	BOOL _slider;
}

- (void)loadView {
	NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:DN_PREFERENCES_PATH];
	NSSet *every = [NSSet setWithArray:DNAllTileIDs()];
	_shown = [DNVisibleTileIDs(saved[@"order"], saved[@"hidden"], every) mutableCopy];
	_hidden = [DNVisibleTileIDs(saved[@"order"], nil, every) mutableCopy];
	[_hidden removeObjectsInArray:_shown];
	id slider = saved[@"brightness"];
	_slider = ![slider isKindOfClass:[NSNumber class]] || [slider boolValue];

	UITableView *table = [[UITableView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame
	                                                  style:UITableViewStyleGrouped];
	table.dataSource = self;
	table.delegate = self;
	table.editing = YES; // always shows the drag handles
	self.view = table;
	self.title = @"DeezNotifications";
}

- (void)save {
	// Keep keys that this page doesn't show.
	NSMutableDictionary *preferences = [NSMutableDictionary dictionaryWithContentsOfFile:DN_PREFERENCES_PATH];
	if (!preferences) preferences = [NSMutableDictionary dictionary];
	preferences[@"order"] = [_shown arrayByAddingObjectsFromArray:_hidden];
	preferences[@"hidden"] = _hidden;
	preferences[@"brightness"] = @(_slider);
	if (![preferences writeToFile:DN_PREFERENCES_PATH atomically:YES]) {
		NSLog(@"[DeezNotifications] could not save %@", DN_PREFERENCES_PATH);
	}
}

- (void)sliderChanged:(UISwitch *)control {
	_slider = control.on;
	[self save];
}

- (NSMutableArray *)tilesInSection:(NSInteger)section {
	return section == kShown ? _shown : section == kHidden ? _hidden : nil;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)table { return kSectionCount; }

- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
	return section == kSlider ? 1 : [self tilesInSection:section].count;
}

- (NSString *)tableView:(UITableView *)table titleForHeaderInSection:(NSInteger)section {
	return section == kShown ? @"Shown" : section == kHidden ? @"Hidden" : nil;
}

- (NSString *)tableView:(UITableView *)table titleForFooterInSection:(NSInteger)section {
	if (section == kHidden) return @"Drag tiles to reorder or hide them. Tiles this device can't use never appear.";
	if (section == kSlider) return @"Changes show the next time you open Notification Center.";
	return nil;
}

- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)path {
	NSString *reuse = path.section == kSlider ? @"slider" : @"tile";
	UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:reuse];
	if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuse];
	cell.selectionStyle = UITableViewCellSelectionStyleNone;
	if (path.section == kSlider) {
		UISwitch *control = [[UISwitch alloc] init];
		control.on = _slider;
		[control addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
		cell.textLabel.text = @"Brightness Slider";
		cell.accessoryView = cell.editingAccessoryView = control;
	} else {
		cell.textLabel.text = DNTileTitle([self tilesInSection:path.section][path.row]);
	}
	return cell;
}

- (BOOL)tableView:(UITableView *)table canMoveRowAtIndexPath:(NSIndexPath *)path { return path.section != kSlider; }

- (UITableViewCellEditingStyle)tableView:(UITableView *)table editingStyleForRowAtIndexPath:(NSIndexPath *)path {
	return UITableViewCellEditingStyleNone;
}

- (BOOL)tableView:(UITableView *)table shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)path { return NO; }

- (NSIndexPath *)tableView:(UITableView *)table
    targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from
                         toProposedIndexPath:(NSIndexPath *)to {
	if (to.section != kSlider) return to;
	// Past the last tile section, so drop it at the end of Hidden.
	return [NSIndexPath indexPathForRow:_hidden.count - (from.section == kHidden ? 1 : 0) inSection:kHidden];
}

- (void)tableView:(UITableView *)table moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
	NSString *tileID = [self tilesInSection:from.section][from.row];
	[[self tilesInSection:from.section] removeObjectAtIndex:from.row];
	[[self tilesInSection:to.section] insertObject:tileID atIndex:to.row];
	[self save];
}

@end
