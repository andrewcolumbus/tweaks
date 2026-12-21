// Runs the real widget and settings page on this Mac, with the system calls replaced by a fake device.
// Built and run by test_deeznotifications_ui.py.
#import <Preferences/PSViewController.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "DNCore.h"
#import "DNFolders.h"
#import "DNGlyphs.h"
#import "DNIcons.h"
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

// Writes a 40 by 40 pixel test image: a square of one color on a clear background.
static void WriteSquare(NSString *folder, NSString *file, CGRect square, UIColor *color) {
	folder = [DN_SYSTEM_ROOT stringByAppendingString:folder];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(40, 40), NO, 1);
	[color setFill];
	UIRectFill(square);
	[UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext())
	    writeToFile:[folder stringByAppendingPathComponent:file] atomically:YES];
	UIGraphicsEndImageContext();
}

// Whether an icon has ink at a point on its 24 by 24 grid.
static BOOL Inked(NSString *tileID, CGFloat x, CGFloat y) {
	unsigned char pixel[4] = { 0 };
	CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, rgb, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(rgb);
	CGContextTranslateCTM(context, 0, 1); // iOS counts down from the top
	CGContextScaleCTM(context, 1, -1);
	CGContextSetRGBStrokeColor(context, 1, 1, 1, 1);
	DNDrawIcon(tileID, context, CGRectMake(0.5 - x, 0.5 - y, 24, 24));
	CGContextRelease(context);
	return pixel[3] > 127;
}

// The usual power symbol: a ring that is open at the top, with a line through the opening.
static void TestPowerSymbol(void) {
	CHECK(Inked(@"poweroff", 12, 4) && Inked(@"poweroff", 12, 10)); // the line
	CHECK(Inked(@"poweroff", 3.5, 13) && Inked(@"poweroff", 20.5, 13) && Inked(@"poweroff", 12, 21.5)); // the ring
	CHECK(!Inked(@"poweroff", 9, 5) && !Inked(@"poweroff", 15, 5)); // the opening
	CHECK(!Inked(@"poweroff", 12, 16)); // empty below the line
}

static void TestGlyphs(void) {
	// With no system files at all, every tile still gets a drawn glyph in every state.
	for (NSString *tileID in DNAllTileIDs()) {
		for (int state = DNGlyphOff; state <= DNGlyphWarning; state++) {
			UIImage *glyph = DNTileGlyph(tileID, state);
			CHECK(glyph.size.width > 8 && glyph.size.height > 8);
		}
	}
	CHECK(DNSystemImage(DN_SETTINGS, @"MoreBright") == nil);
	CHECK(DNSystemTemplate(DN_SETTINGS, @"MoreBright", [UIColor redColor]) == nil);

	// A system glyph is used at its real size, without the empty space around it.
	WriteSquare(DN_SETTINGS, @"MoreBright@2x.png", CGRectMake(10, 6, 20, 30), [UIColor colorWithWhite:0.5 alpha:1]);
	UIImage *glyph = DNSystemTemplate(DN_SETTINGS, @"MoreBright", [UIColor redColor]);
	CHECK(DNSystemImage(DN_SETTINGS, @"MoreBright").scale == 2);
	CHECK(CGSizeEqualToSize(glyph.size, CGSizeMake(10, 15)));
}

int main(void) {
	@autoreleasepool {
		on = [NSMutableSet setWithObject:@"wifi"];
		supported = [NSMutableSet setWithArray:DNAllTileIDs()];
		[supported removeObject:@"data"];
		actions = [NSMutableArray array];

		TestPowerSymbol();
		TestGlyphs();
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
