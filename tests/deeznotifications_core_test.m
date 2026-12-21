// Built and run by test_deeznotifications_core.py.
#import "DNCore.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

// Stands in for BBSectionInfo, which iOS creates switched off for a new widget.
@interface FakeSection : NSObject
@property (nonatomic) BOOL enabled;
@end
@implementation FakeSection
@end

int main(int argc, char **argv) {
	@autoreleasepool {
		NSArray *all = DNAllTileIDs();
		NSSet *every = [NSSet setWithArray:all];

		// No preferences yet, or a damaged file: show everything in the default order.
		CHECK([DNVisibleTileIDs(nil, nil, every) isEqual:all]);
		CHECK([DNVisibleTileIDs(@"junk", @42, every) isEqual:all]);
		CHECK([DNVisibleTileIDs(@[ @7, @"gone" ], nil, every) isEqual:all]);

		// A saved order comes first, without duplicates, and the rest follow.
		NSArray *mixed = DNVisibleTileIDs(@[ @"mute", @"wifi", @"mute" ], nil, every);
		CHECK([mixed[0] isEqual:@"mute"] && [mixed[1] isEqual:@"wifi"] && [mixed[2] isEqual:@"bluetooth"]);
		CHECK(mixed.count == all.count);

		// Hidden tiles and tiles the device can't support are left out.
		NSSet *few = [NSSet setWithObjects:@"wifi", @"mute", @"reboot", nil];
		CHECK(([DNVisibleTileIDs(nil, @[ @"mute" ], few) isEqual:@[ @"wifi", @"reboot" ]]));
		CHECK(DNVisibleTileIDs(nil, all, every).count == 0);

		// iPhone portrait: five fit, but 11 tiles share out as 4, 4 and 3 rather than 5, 5 and 1.
		DNLayout phone = DNLayoutMake(11, 320);
		CHECK(phone.columns == 4 && phone.pages == 3 && phone.tileWidth == 80);
		CHECK(CGRectEqualToRect(DNTileFrame(phone, 4, 320, 60), CGRectMake(320, 0, 80, 60)));
		// A single page fills the width, and odd sizes never divide by zero.
		DNLayout wide = DNLayoutMake(4, 480);
		CHECK(wide.pages == 1 && wide.columns == 4 && wide.tileWidth == 120);
		for (NSUInteger count = 1; count <= all.count; count++) {
			DNLayout layout = DNLayoutMake(count, 320);
			CHECK(layout.columns * layout.pages >= count && layout.tileWidth >= 62);
		}
		CHECK(DNLayoutMake(0, 320).pages == 1);
		CHECK(DNLayoutMake(3, 0).columns == 1);

		for (NSString *tileID in all) CHECK([DNTileTitle(tileID) length] > 0);

		// Just after a tap, show the request. Later, show the truth, even if the change failed.
		CHECK(DNDisplayedState(NO, YES, 0.5) == YES);
		CHECK(DNDisplayedState(NO, YES, 2) == NO);
		CHECK(DNDisplayedState(YES, NO, 60) == YES);
		CHECK(DNDisplayedState(YES, NO, -5) == YES); // the clock was set back

		// Bug in 1.0: iOS left the widget off, so Notification Center stayed empty.
		NSString *path = [@(argv[1]) stringByAppendingPathComponent:@"preferences.plist"];
		[@{ @"hidden" : @[ @"wifi" ] } writeToFile:path atomically:YES];
		FakeSection *section = [FakeSection new];
		CHECK(!DNTurnOnOnce(nil, path));
		CHECK(DNTurnOnOnce(section, path) && section.enabled);
		CHECK([[NSDictionary dictionaryWithContentsOfFile:path][@"hidden"] isEqual:@[ @"wifi" ]]);
		section.enabled = NO; // the user turns it off, and SpringBoard restarts
		CHECK(!DNTurnOnOnce(section, path) && !section.enabled);
		CHECK(!DNTurnOnOnce(section, @"/nowhere/preferences.plist") && !section.enabled);

		for (NSString *tileID in @[ @"respring", @"reboot", @"poweroff" ]) CHECK(DNTileNeedsConfirmation(tileID));
		CHECK(!DNTileNeedsConfirmation(@"wifi"));
		CHECK(DNSettingsURL(@"wifi") != nil && DNSettingsURL(@"reboot") == nil);
	}
	return failures ? 1 : 0; // argv[1] is a temporary folder
}
