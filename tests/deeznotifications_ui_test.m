// Runs the real widget and settings page on this Mac, with the system calls replaced by a fake device.
// Built and run by test_deeznotifications_ui.py.
#import <Preferences/PSViewController.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "DNCore.h"
#import "DNSystem.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

static NSMutableSet *on, *supported;
static NSMutableArray *actions;
NSSet *DNSupportedTileIDs(void) { return supported; }
BOOL DNTileIsOn(NSString *tileID) { return [on containsObject:tileID]; }
void DNTileSetOn(NSString *tileID, BOOL value) { value ? [on addObject:tileID] : [on removeObject:tileID]; }
void DNTilePerformAction(NSString *tileID) { [actions addObject:tileID]; }
float DNBrightness(void) { return 0.6; }
void DNSetBrightness(float level) {}
void DNOpenSettings(NSString *url) {}

@implementation PSViewController
@end

@protocol Widget
- (UIView *)view;
- (float)viewHeight;
- (void)viewWillAppear;
- (void)viewDidAppear;
- (void)viewDidDisappear;
- (void)unloadView;
@end

static UIView *Find(UIView *view, NSString *label) {
	if ([view isKindOfClass:[UIControl class]] && [view.accessibilityLabel isEqual:label]) return view;
	for (UIView *child in view.subviews) {
		UIView *found = Find(child, label);
		if (found) return found;
	}
	return nil;
}
static void Tap(UIView *tile) { ((void (*)(id, SEL))objc_msgSend)(tile, NSSelectorFromString(@"tapped")); }

int main(void) {
	@autoreleasepool {
		on = [NSMutableSet setWithObject:@"wifi"];
		supported = [NSMutableSet setWithArray:DNAllTileIDs()];
		[supported removeObject:@"data"];
		actions = [NSMutableArray array];

		id<Widget> widget = [NSClassFromString(@"DeezNotificationsController") new];
		UIView *view = [widget view];
		CHECK([Find(view, @"Wi-Fi").accessibilityValue isEqual:@"On"]);
		CHECK([Find(view, @"Bluetooth").accessibilityValue isEqual:@"Off"]);
		CHECK(Find(view, @"Data") == nil); // this device has no cellular data
		CHECK(Find(view, @"Brightness") != nil);

		Tap(Find(view, @"Bluetooth"));
		CHECK([on containsObject:@"bluetooth"]);
		Tap(Find(view, @"Bluetooth"));
		CHECK(![on containsObject:@"bluetooth"]);

		// Reboot needs two taps.
		Tap(Find(view, @"Reboot"));
		CHECK(actions.count == 0);
		Tap(Find(view, @"Reboot"));
		CHECK([actions isEqual:@[ @"reboot" ]]);

		[@{ @"turnedOn" : @YES } writeToFile:DN_PREFERENCES_PATH atomically:YES];
		// Hide Wi-Fi by dragging it, and turn the slider off, on the settings page.
		id settings = [NSClassFromString(@"DeezNotificationsPrefsController") new];
		UITableView *table = (UITableView *)[settings view];
		NSUInteger all = DNAllTileIDs().count;
		CHECK([settings tableView:table numberOfRowsInSection:0] == (NSInteger)all);
		CHECK([settings tableView:table numberOfRowsInSection:1] == 0);
		NSIndexPath *first = [NSIndexPath indexPathForRow:0 inSection:0];
		NSIndexPath *target = [settings tableView:table
		    targetIndexPathForMoveFromRowAtIndexPath:first
		                         toProposedIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]];
		CHECK(target.section == 1 && target.row == 0);
		[settings tableView:table moveRowAtIndexPath:first toIndexPath:target];
		CHECK([settings tableView:table numberOfRowsInSection:0] == (NSInteger)all - 1);
		UISwitch *slider = (UISwitch *)[settings tableView:table
		                              cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:2]].accessoryView;
		slider.on = NO;
		((void (*)(id, SEL, id))objc_msgSend)(settings, NSSelectorFromString(@"sliderChanged:"), slider);

		// The widget picks both changes up the next time it opens, and gets shorter.
		float before = [widget viewHeight];
		[widget viewWillAppear];
		CHECK(Find(view, @"Wi-Fi") == nil && Find(view, @"Bluetooth") != nil);
		CHECK(Find(view, @"Brightness") == nil);
		CHECK([widget viewHeight] < before);

		// Saving the page must not forget that the widget was switched on.
		CHECK([NSDictionary dictionaryWithContentsOfFile:DN_PREFERENCES_PATH][@"turnedOn"] != nil);

		// A page reopened later shows what was saved.
		id again = [NSClassFromString(@"DeezNotificationsPrefsController") new];
		CHECK([again tableView:(UITableView *)[again view] numberOfRowsInSection:1] == 1);

		[widget viewDidAppear];
		[widget viewDidDisappear];
		[widget unloadView];
		CHECK([widget view] != nil && [widget view] != view);
	}
	return failures ? 1 : 0;
}
