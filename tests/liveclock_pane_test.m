// Runs LiveClock's page in Settings on this Mac, with a stand-in for the Preferences framework.
// Built and run by test_liveclock.py. The first argument is the folder that holds Root.plist.
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <notify.h>
#import "Settings.h"

static int failures = 0, reloads = 0;
static NSString *resources;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

@implementation PSSpecifier {
	NSMutableDictionary *_all;
}
- (id)propertyForKey:(NSString *)key { return _all[key]; }
- (void)setProperty:(id)value forKey:(NSString *)key {
	if (!_all) _all = [NSMutableDictionary dictionary];
	_all[key] = value;
}
@end
@implementation PSViewController
@end
@implementation PSListController
- (NSArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target {
	NSString *path = [resources stringByAppendingFormat:@"/%@.plist", name];
	NSMutableArray *specifiers = [NSMutableArray array];
	for (NSDictionary *item in [NSDictionary dictionaryWithContentsOfFile:path][@"items"]) {
		PSSpecifier *specifier = [PSSpecifier new];
		for (NSString *key in item) [specifier setProperty:item[key] forKey:key];
		[specifiers addObject:specifier];
	}
	return specifiers;
}
- (void)reloadSpecifiers {
	reloads++;
	_specifiers = nil;
}
@end

@interface LCSettingsPane : PSListController
- (id)readPreferenceValue:(PSSpecifier *)specifier;
- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier;
@end

static PSSpecifier *Row(LCSettingsPane *pane, NSString *property, NSString *value) {
	for (PSSpecifier *specifier in [pane specifiers]) {
		if ([[specifier propertyForKey:property] isEqual:value]) return specifier;
	}
	return nil;
}

int main(int argc, char **argv) {
	@autoreleasepool {
		resources = @(argv[1]);
		LCSettingsPane *pane = [LCSettingsPane new];
		PSSpecifier *enabled = Row(pane, @"key", @"enabled"), *status = Row(pane, @"key", @"status");
		CHECK([[pane readPreferenceValue:enabled] isEqual:@YES]);
		CHECK([[pane readPreferenceValue:Row(pane, @"key", @"secondHand")] isEqual:@YES]);
		CHECK([[pane readPreferenceValue:Row(pane, @"key", @"smooth")] isEqual:@NO]);
		CHECK([pane respondsToSelector:NSSelectorFromString([Row(pane, @"label", @"Respring") propertyForKey:@"action"])]);

		// Nobody has reported a state, as when the tweak isn't loaded.
		CHECK([[pane readPreferenceValue:status] isEqual:@"Not Running"]);
		CHECK([[Row(pane, @"id", @"statusGroup") propertyForKey:@"footerText"] rangeOfString:@"Respring"].length);

		int token;
		notify_register_check(LC_STATUS, &token);
		NSArray *words = @[ @"Not Running", @"Waiting", @"Working", @"Unknown Icon" ];
		for (int state = LCStatusNotRunning; state <= LCStatusUnknownIcon; state++) {
			notify_set_state(token, state);
			CHECK([[pane readPreferenceValue:status] isEqual:words[state]]);
		}

		// A switch saves its value, tells the tweak, and refreshes the page.
		int changed, happened = 0;
		notify_register_check(LC_SETTINGS_CHANGED, &changed);
		notify_check(changed, &happened); // the first check always says yes
		[pane setPreferenceValue:@NO specifier:enabled];
		notify_check(changed, &happened);
		CHECK(happened);
		CHECK([[NSDictionary dictionaryWithContentsOfFile:LC_SETTINGS_PATH] isEqual:@{@"enabled": @NO}]);
		CHECK([[pane readPreferenceValue:enabled] isEqual:@NO]);
		CHECK([[pane readPreferenceValue:status] isEqual:@"Off"]);
		[[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.8]];
		CHECK(reloads == 1);
	}
	return failures != 0;
}
