// Runs 6Switch's real tray on this Mac, with SpringBoard replaced by a fake one.
// Built and run by test_6switch_ui.py. Give it a folder to save pictures of the tray there.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "SXCard.h"
#import "SXGlyphs.h"
#import "SXMaterials.h"
#import "SXPages.h"
#import "SXShots.h"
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
static BOOL hasArtwork = NO;
UIImage *SXNowPlayingArtwork(void) { return hasArtwork ? Fill(CGSizeMake(120, 120), 0.6, 0) : nil; }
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
	view = view.superview; // with the background behind it
	UIGraphicsBeginImageContextWithOptions(view.bounds.size, YES, 2);
	[view.layer renderInContext:UIGraphicsGetCurrentContext()];
	NSData *png = UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext());
	UIGraphicsEndImageContext();
	[png writeToFile:[@(folder) stringByAppendingPathComponent:name] atomically:YES];
}

// A phone screen that is red at the edge which is the app's top, and blue everywhere else.
static UIImage *Screen(CGRect top) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(320, 568), YES, 1);
	[[UIColor blueColor] setFill];
	UIRectFill(CGRectMake(0, 0, 320, 568));
	[[UIColor redColor] setFill];
	UIRectFill(top);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}
static BOOL IsRed(UIImage *image, CGFloat x, CGFloat y) {
	unsigned char pixel[4] = {0};
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast);
	UIGraphicsPushContext(context);
	CGContextTranslateCTM(context, 0, 1);
	CGContextScaleCTM(context, 1, -1);
	[image drawAtPoint:CGPointMake(-x, -y)];
	UIGraphicsPopContext();
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	return pixel[0] > 200 && pixel[2] < 60;
}
// How many pixels are clearly blue.
static int Blue(UIImage *image) {
	int width = CGImageGetWidth(image.CGImage), height = CGImageGetHeight(image.CGImage), count = 0;
	NSMutableData *data = [NSMutableData dataWithLength:width * height * 4];
	unsigned char *p = data.mutableBytes;
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(p, width, height, 8, width * 4, space, kCGImageAlphaPremultipliedLast);
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), image.CGImage);
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	for (int i = 0; i < width * height; i++, p += 4) count += p[2] > 150 && p[2] > p[0] + 60;
	return count;
}
static void CheckGlyphs(void) {
	NSFileManager *files = [NSFileManager defaultManager];
	if (![files fileExistsAtPath:SX_SYSTEM_ROOT]) {
		CHECK(SXToggleGlyph(SXToggleWiFi).size.width > 0); // still something without the files
		// A made-up symbol: a white bar on the right, a dark shadow round it, and a white block on the left.
		UIGraphicsBeginImageContextWithOptions(CGSizeMake(60, 40), NO, 1);
		[[UIColor whiteColor] setFill];
		UIRectFill(CGRectMake(0, 0, 20, 40));
		[[UIColor colorWithWhite:0 alpha:0.6] setFill];
		UIRectFill(CGRectMake(38, 8, 14, 28));
		[[UIColor whiteColor] setFill];
		UIRectFill(CGRectMake(40, 10, 10, 24));
		NSData *png = UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext());
		UIGraphicsEndImageContext();
		for (NSString *path in @[@"/System/Library/PreferenceBundles/AirPortSettings.bundle/Wi-Fi White 3@2x.png",
		                         @"/System/Library/PrivateFrameworks/Conference.framework/barBluetooth@2x.png"]) {
			NSString *file = [SX_SYSTEM_ROOT stringByAppendingString:path];
			[files createDirectoryAtPath:file.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
			[png writeToFile:file atomically:YES];
		}
		UIImage *wifi = SXToggleGlyph(SXToggleWiFi), *bluetooth = SXToggleGlyph(SXToggleBluetooth);
		CHECK(CGImageGetWidth(wifi.CGImage) == 50 && CGImageGetHeight(wifi.CGImage) == 40);
		CHECK(CGImageGetWidth(bluetooth.CGImage) == 10 && CGImageGetHeight(bluetooth.CGImage) == 24); // no speaker, no shadow
	}
	for (int i = 0; i < SXToggleCount; i++) {
		CHECK(Blue(SXGlassSwitch(SXToggleGlyph(i), YES)) > 100);
		CHECK(Blue(SXGlassSwitch(SXToggleGlyph(i), NO)) == 0);
	}
}

static void CheckShots(void) {
	CGSize size = CGSizeMake(100, 177);
	CGRect tops[] = {{{0, 0}, {320, 60}}, {{0, 508}, {320, 60}}, {{260, 0}, {60, 568}}, {{0, 0}, {60, 568}}};
	int orientations[] = {UIInterfaceOrientationPortrait, UIInterfaceOrientationPortraitUpsideDown, UIInterfaceOrientationLandscapeRight, UIInterfaceOrientationLandscapeLeft};
	for (int i = 0; i < 4; i++) {
		UIImage *shot = SXShotPrepare(Screen(tops[i]), orientations[i], size, 2);
		CHECK(CGSizeEqualToSize(shot.size, size));
		CHECK(IsRed(shot, 50, 5) && !IsRed(shot, 50, 170)); // the app's top is at the top
	}
	CHECK(SXShotPrepare(nil, 1, size, 2) == nil);
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(320, 568), YES, 1);
	UIImage *black = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	CHECK(SXShotPrepare(black, 1, size, 2) == nil); // the capture failed

	NSString *path = [SX_SHOTS_FOLDER stringByAppendingPathComponent:@"com.example_app.jpg"];
	CHECK(SXShotLoad(@"com.example/app") == nil);
	SXShotSave(@"com.example/app", Screen(tops[0]), 1, size);
	Wait(0.5);
	CHECK(IsRed(SXShotLoad(@"com.example/app"), 50, 5));
	CHECK([[NSFileManager defaultManager] fileExistsAtPath:path]);
	SXShotSave(@"com.example/app", Screen(tops[0]), 1, size);
	SXShotDelete(@"com.example/app"); // even while a save is under way
	Wait(0.5);
	CHECK(SXShotLoad(@"com.example/app") == nil);
	CHECK(![[NSFileManager defaultManager] fileExistsAtPath:path]);
}

@interface Finger : UIPanGestureRecognizer
@property (nonatomic) CGPoint moved, speed;
@property (nonatomic) UIGestureRecognizerState phase;
@end
@implementation Finger
- (CGPoint)translationInView:(UIView *)view { return self.moved; }
- (CGPoint)velocityInView:(UIView *)view { return self.speed; }
- (UIGestureRecognizerState)state { return self.phase; }
@end

// Drags a card, lets go, and returns how far its picture ended up from where it began.
static CGFloat Swipe(SXCard *card, CGFloat dy, CGFloat speed) {
	Finger *finger = [[Finger alloc] init];
	finger.moved = CGPointMake(0, dy);
	finger.speed = CGPointMake(0, speed);
	SEL panned = NSSelectorFromString(@"panned:");
	void (*send)(id, SEL, id) = (void (*)(id, SEL, id))[card methodForSelector:panned];
	finger.phase = UIGestureRecognizerStateChanged;
	send(card, panned, finger);
	CHECK([card.subviews[0] transform].ty == dy); // it follows the finger both ways
	finger.phase = UIGestureRecognizerStateEnded;
	send(card, panned, finger);
	return [card.subviews[0] transform].ty;
}

// Every control is inside its page, and none covers another.
static void CheckPagesFit(UIView *tray) {
	for (UIView *page in All(tray, [SXPage class])) {
		NSMutableArray *controls = [All(page, [UIControl class]) mutableCopy];
		for (UIControl *a in controls) {
			CHECK(CGRectContainsRect(page.bounds, a.frame));
			for (UIControl *b in controls) CHECK(a == b || !CGRectIntersectsRect(CGRectInset(a.frame, 1, 1), CGRectInset(b.frame, 1, 1)));
		}
	}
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

		CheckShots();
		CheckGlyphs();

		// A stock bar whose background is too short and shares a view with the icons.
		UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 238)];
		UIView *content = [[UIView alloc] initWithFrame:bar.bounds], *extra = [[UIView alloc] init];
		UIView *background = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 95)], *icons = [[UIView alloc] init];
		background.backgroundColor = [UIColor colorWithWhite:0.24 alpha:1];
		[content addSubview:background];
		[content addSubview:icons];
		[bar addSubview:content];
		SXTray *tray = [[SXTray alloc] initWithFrame:CGRectZero];
		[tray coverBar:bar background:background];
		[bar addSubview:extra]; // SpringBoard adds one later
		[tray coverBar:bar background:background];
		CHECK(icons.hidden && extra.hidden);
		CHECK(!content.hidden && !background.hidden && !tray.hidden);
		CHECK(CGRectEqualToRect(background.frame, bar.bounds) && CGRectEqualToRect(tray.frame, bar.bounds));
		CHECK(bar.subviews.lastObject == tray);
		CHECK(CGColorGetAlpha(tray.backgroundColor.CGColor) == 0); // the stock background shows through
		[tray showApps:@[@"mail", @"a.download", @"notes", @"music", @"maps"]];
		NSArray *cards = All(tray, [SXCard class]);
		CHECK([[cards valueForKey:@"identifier"] isEqual:(@[@"mail", @"notes", @"music", @"maps"])]);

		Wait(0.5);
		CHECK([cards[0] previewLoaded] && [cards[2] previewLoaded]);
		CHECK(![cards[3] previewLoaded]); // no preview, so it keeps its large icon
		[tray layoutIfNeeded];
		Save(tray, folder, @"apps.png");

		UIScrollView *scroller = All(tray, [UIScrollView class])[0];
		CHECK(scroller.contentOffset.x == 640); // it opens on the apps
		CHECK([cards[0] frame].origin.x >= 640);
		scroller.contentOffset = CGPointMake(320, 0);
		Save(tray, folder, @"music.png");
		scroller.contentOffset = CGPointMake(0, 0);
		Save(tray, folder, @"toggles.png");
		CheckPagesFit(tray);

		// A swipe across a slider reaches the page. Only the knob takes it.
		for (UISlider *slider in All(tray, [UISlider class])) {
			slider.value = 0;
			CHECK([slider pointInside:CGPointMake(8, 17) withEvent:nil]);
			CHECK(![slider pointInside:CGPointMake(slider.bounds.size.width - 8, 17) withEvent:nil]);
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

		// Swiping up or down quits the app, and the card leaves the way it was thrown.
		[quit removeAllObjects];
		[tray showApps:@[@"mail", @"notes", @"music"]];
		cards = All(tray, [SXCard class]);
		CHECK(Swipe(cards[0], -20, 0) == 0); // too short, so it goes back
		CHECK(Swipe(cards[0], -90, -300) < -90);
		CHECK(Swipe(cards[1], 90, 300) > 90);
		Wait(0.5);
		CHECK([[NSSet setWithArray:quit] isEqual:([NSSet setWithObjects:@"mail", @"notes", nil])]);
		[tray showApps:@[@"notes", @"music"]];

		// Quitting the app that plays audio asks first.
		UIAlertView *alert = [[UIAlertView alloc] init];
		alert.tag = 2;
		[quit removeAllObjects];
		cards = All(tray, [SXCard class]);
		[delegate cardSwipedAway:cards[1]];
		CHECK(quit.count == 0);
		[delegate alertView:alert clickedButtonAtIndex:alert.cancelButtonIndex];
		CHECK(quit.count == 0 && All(tray, [SXCard class]).count == 2);
		[delegate cardSwipedAway:cards[1]];
		[delegate alertView:alert clickedButtonAtIndex:1];
		CHECK([quit isEqual:@[@"music"]]);
		[tray showApps:@[@"notes", @"music"]];
		cards = All(tray, [SXCard class]);

		// Quit All still works if the switcher closes behind the alert, and spares the music.
		[quit removeAllObjects];
		[delegate cardHeld:cards[1]];
		[tray unload];
		CHECK(All(tray, [SXCard class]).count == 0);
		[delegate alertView:nil clickedButtonAtIndex:1];
		CHECK([quit isEqual:@[@"notes"]]);

		bar.frame = CGRectMake(0, 0, 568, 176);
		[tray coverBar:bar background:background];
		[tray showApps:@[@"mail", @"notes", @"music", @"maps"]];
		Wait(0.5);
		[tray layoutIfNeeded];
		Save(tray, folder, @"landscape.png");
		for (SXCard *card in All(tray, [SXCard class])) CHECK(CGRectGetMaxY(card.frame) <= 176);
		CheckPagesFit(tray);
		hasArtwork = YES;
		[tray showApps:@[@"mail"]];
		[(UIScrollView *)All(tray, [UIScrollView class])[0] setContentOffset:CGPointMake(568, 0)];
		Save(tray, folder, @"landscape-music.png");
		[(UIScrollView *)All(tray, [UIScrollView class])[0] setContentOffset:CGPointZero];
		Save(tray, folder, @"landscape-toggles.png");
	}
	return failures ? 1 : 0;
}
