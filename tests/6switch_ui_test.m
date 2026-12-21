// Runs 6Switch's real tray on this Mac, with SpringBoard replaced by a fake one.
// Built and run by test_6switch_ui.py. Give it a folder to save pictures of the tray there.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "SXCard.h"
#import "SXSystem.h"
#import "SXTray.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

static NSMutableArray *opened, *quit;
static BOOL toggles[SXToggleCount] = {YES, NO, NO, YES};
static BOOL playing = YES;

static UIImage *Fill(CGSize size, CGFloat hue, CGFloat radius) {
	UIGraphicsBeginImageContextWithOptions(size, NO, 2);
	[[UIColor colorWithHue:hue saturation:0.55 brightness:0.75 alpha:1] setFill];
	[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, size.width, size.height) cornerRadius:radius] fill];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}
static CGFloat Hue(NSString *identifier) { return (identifier.hash % 97) / 97.0; }

NSString *SXAppName(NSString *identifier) {
	return @{@"mail": @"Mail", @"notes": @"Notes", @"music": @"Music", @"maps": @"Maps"}[identifier];
}
UIImage *SXAppIcon(NSString *identifier) { return Fill(CGSizeMake(59, 59), Hue(identifier), 11); }
UIImage *SXAppPreview(NSString *identifier, CGSize size) {
	return [identifier isEqual:@"maps"] ? nil : Fill(size, Hue(identifier) + 0.05, 0);
}
void SXOpenApp(NSString *identifier) { [opened addObject:identifier]; }
void SXQuitApp(NSString *identifier) { [quit addObject:identifier]; }
NSString *SXNowPlayingApp(void) { return @"music"; }
NSString *SXNowPlayingTitle(void) { return @"Track title"; }
NSString *SXNowPlayingArtist(void) { return @"Artist name"; }
BOOL SXIsPlaying(void) { return playing; }
void SXPlayPause(void) { playing = !playing; }
void SXChangeTrack(int direction) {}
float SXVolume(void) { return 0.4; }
void SXSetVolume(float volume) {}
float SXBrightness(void) { return 0.7; }
void SXSetBrightness(float brightness) {}
NSString *SXToggleName(SXToggle toggle) { return @[@"Wi-Fi", @"Bluetooth", @"Airplane", @"Rotation Lock"][toggle]; }
BOOL SXToggleIsOn(SXToggle toggle) { return toggles[toggle]; }
void SXSetToggle(SXToggle toggle, BOOL on) { toggles[toggle] = on; }

static void Collect(UIView *view, Class class, NSMutableArray *found) {
	if ([view isKindOfClass:class]) [found addObject:view];
	for (UIView *child in view.subviews) Collect(child, class, found);
}
static NSArray *All(UIView *view, Class class) {
	NSMutableArray *found = [NSMutableArray array];
	Collect(view, class, found);
	return found;
}
static UIButton *Button(UIView *view, NSString *name) {
	for (UIButton *button in All(view, [UIButton class])) {
		if ([button.currentTitle isEqual:name] || [button.accessibilityLabel isEqual:name]) return button;
	}
	return nil;
}
static void Press(UIButton *button) {
	id target = button.allTargets.anyObject;
	SEL action = NSSelectorFromString([button actionsForTarget:target forControlEvent:UIControlEventTouchUpInside][0]);
	((void (*)(id, SEL, id))[target methodForSelector:action])(target, action, button);
}
static void Wait(NSTimeInterval seconds) {
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}
static void Save(UIView *view, const char *folder, NSString *name) {
	if (!folder) return;
	UIGraphicsBeginImageContextWithOptions(view.bounds.size, YES, 2);
	[view.layer renderInContext:UIGraphicsGetCurrentContext()];
	NSData *png = UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext());
	UIGraphicsEndImageContext();
	[png writeToFile:[@(folder) stringByAppendingPathComponent:name] atomically:YES];
}

int main(int argc, char **argv) {
	@autoreleasepool {
		const char *folder = argc > 1 ? argv[1] : NULL;
		opened = [NSMutableArray array];
		quit = [NSMutableArray array];
		// An iPhone 5 screen, and alerts that stay off this Mac's screen.
		method_setImplementation(class_getInstanceMethod([UIScreen class], @selector(bounds)),
		                         imp_implementationWithBlock(^(id screen) { return CGRectMake(0, 0, 320, 568); }));
		method_setImplementation(class_getInstanceMethod([UIAlertView class], @selector(show)),
		                         imp_implementationWithBlock(^(id alert) {}));

		SXTray *tray = [[SXTray alloc] initWithFrame:CGRectMake(0, 0, 320, 272)];
		[tray showApps:@[@"mail", @"a.download", @"notes", @"music", @"maps"]];
		NSArray *cards = All(tray, [SXCard class]);
		CHECK([[cards valueForKey:@"identifier"] isEqual:(@[@"mail", @"notes", @"music", @"maps"])]);

		Wait(0.5);
		CHECK([cards[0] previewLoaded] && [cards[2] previewLoaded]);
		CHECK(![cards[3] previewLoaded]); // no preview, so it keeps its large icon
		[tray layoutIfNeeded];
		Save(tray, folder, @"toggles.png");

		UIScrollView *pager = (UIScrollView *)Button(tray, @"Wi-Fi").superview;
		CHECK(pager.contentSize.width == 960);
		pager.contentOffset = CGPointMake(320, 0);
		Save(tray, folder, @"media.png");
		pager.contentOffset = CGPointMake(640, 0);
		Save(tray, folder, @"sliders.png");

		// Every control stays on its own page.
		for (UIView *view in pager.subviews) {
			if (![view isKindOfClass:[UIControl class]] && ![view isKindOfClass:[UILabel class]]) continue;
			CHECK(view.frame.size.width > 0 && CGRectGetMinY(view.frame) >= 0);
			CHECK((int)(CGRectGetMinX(view.frame) / 320) == (int)((CGRectGetMaxX(view.frame) - 1) / 320));
		}

		CHECK([Button(tray, @"Wi-Fi").accessibilityValue isEqual:@"On"]);
		CHECK([Button(tray, @"Bluetooth").accessibilityValue isEqual:@"Off"]);
		Press(Button(tray, @"Bluetooth"));
		CHECK(toggles[SXToggleBluetooth]);
		CHECK([Button(tray, @"Bluetooth").accessibilityValue isEqual:@"On"]);

		CHECK(Button(tray, @"Pause") != nil);
		Press(Button(tray, @"Pause"));
		[tray showApps:@[@"mail", @"notes", @"music"]];
		CHECK(Button(tray, @"Play") != nil);
		playing = YES;

		id<SXCardDelegate, UIAlertViewDelegate> delegate = (id)tray;
		cards = All(tray, [SXCard class]);
		[delegate cardTapped:cards[1]];
		CHECK([opened isEqual:@[@"notes"]]);
		[delegate cardSwipedAway:cards[0]];
		CHECK([quit isEqual:@[@"mail"]]);
		CHECK(All(tray, [SXCard class]).count == 2);

		// Quit All still works if the switcher closes behind the alert, and spares the music.
		[quit removeAllObjects];
		[delegate cardHeld:cards[1]];
		[tray unload];
		CHECK(All(tray, [SXCard class]).count == 0);
		[delegate alertView:nil clickedButtonAtIndex:1];
		CHECK([quit isEqual:@[@"notes"]]);

		tray.frame = CGRectMake(0, 0, 568, 176);
		[tray showApps:@[@"mail", @"notes", @"music", @"maps"]];
		Wait(0.5);
		[tray layoutIfNeeded];
		Save(tray, folder, @"landscape.png");
		for (SXCard *card in All(tray, [SXCard class])) CHECK(CGRectGetMaxY(card.frame) <= 176 - 52);
	}
	return failures ? 1 : 0;
}
