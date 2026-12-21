#import <UIKit/UIKit.h>
#import <notify.h>
#import "Clock.h"
#import "Settings.h"

@interface SBApplication : NSObject
- (NSString *)path;
@end

@interface SBIcon : NSObject
- (NSString *)applicationBundleID;
- (void)reloadIconImage;
@end

@interface SBApplicationIcon : SBIcon
- (SBApplication *)application;
@end

@interface UIImage (Private)
- (UIImage *)_applicationIconImageForFormat:(int)format precomposed:(BOOL)precomposed;
@end

@interface SBIconView : UIView
- (SBIcon *)icon;
- (UIImageView *)iconImageView;
@end

static NSHashTable *clockIcons; // weak
static UIImage *face;           // the icon without hands
static const LCIcon *faceIcon;  // which of Apple's icons it came from. NULL until one is recognized
static int shownMinute = -1;
static BOOL enabled, showsSecondHand, isSmooth;

static void Report(uint64_t status) {
	static int token = -1;
	if (token == -1) notify_register_check(LC_STATUS, &token);
	notify_set_state(token, status);
}

static double TimeOfDay(void) {
	NSTimeZone *zone = [NSTimeZone defaultTimeZone];
	return LCTimeOfDay(CFAbsoluteTimeGetCurrent(), [zone secondsFromGMT]);
}

static BOOL IsClock(SBIcon *icon) {
	return [[icon applicationBundleID] isEqualToString:@"com.apple.mobiletimer"];
}

static const LCIcon *IconForImage(UIImage *image) {
	return image ? LCIconForSize(CGImageGetWidth(image.CGImage), CGImageGetHeight(image.CGImage)) : NULL;
}

static CGContextRef CreateBitmap(UIImage *image, const LCIcon *icon) {
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, icon->width, icon->height, 8, icon->width * 4, space,
	                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	if (context) CGContextDrawImage(context, CGRectMake(0, 0, icon->width, icon->height), image.CGImage);
	return context;
}

static UIImage *CopyWithoutHands(UIImage *image, const LCIcon *icon) {
	CGContextRef context = CreateBitmap(image, icon);
	if (!context) return nil;
	UIImage *result = nil;
	if (LCEraseHands(icon, CGBitmapContextGetData(context), icon->width * 4)) {
		CGImageRef erased = CGBitmapContextCreateImage(context);
		result = [UIImage imageWithCGImage:erased scale:icon->scale orientation:UIImageOrientationUp];
		CGImageRelease(erased);
	}
	CGContextRelease(context);
	return result;
}

static BOOL IsSamePicture(UIImage *a, UIImage *b, const LCIcon *icon) {
	if (IconForImage(a) != icon || IconForImage(b) != icon) return NO;
	CGContextRef first = CreateBitmap(a, icon), second = CreateBitmap(b, icon);
	BOOL same = first && second && LCIsSamePicture(icon, CGBitmapContextGetData(first), CGBitmapContextGetData(second));
	CGContextRelease(first);
	CGContextRelease(second);
	return same;
}

// iOS only shows an icon exactly as drawn if its app is in /Applications. Cydia can move that folder to
// make room, and then the Clock gets the mask and gloss of an App Store icon. If that is what happened,
// use Apple's own file. A theme's icon doesn't match, so it is left alone.
static UIImage *FaceUnderGloss(SBApplicationIcon *clock, UIImage *image, const LCIcon *icon, int format) {
	NSString *path = [[[clock application] path] stringByAppendingPathComponent:@(icon->file)];
	UIImage *file = path ? [UIImage imageWithContentsOfFile:path] : nil;
	if (IconForImage(file) != icon) return nil;
	for (int precomposed = 0; precomposed <= 1; precomposed++) {
		UIImage *finished = [file _applicationIconImageForFormat:format precomposed:precomposed];
		if (IsSamePicture(finished, image, icon)) return CopyWithoutHands(file, icon);
	}
	return nil;
}

// Does nothing until the minute changes. The home screen, the dock, folders and the app switcher all
// follow the icon, as they do when the Calendar icon changes day.
static void UpdateHands(void) {
	if (!enabled || !face) return;
	int minute = LCMinuteOnDial(TimeOfDay());
	if (minute == shownMinute) return;
	shownMinute = minute;
	for (SBIcon *icon in [clockIcons allObjects]) [icon reloadIconImage];
}

// Seconds between moves of the second hand. A good wind-up watch also takes eight steps a second.
static double Step(void) {
	return isSmooth ? 0.125 : 1;
}

// The second hand moves too often to redraw the whole icon, so it sits on top. SpringBoard takes the
// home screen out of its window while an app is open, and that stops the timer.
@interface LCSecondHandView : UIView
@end

@implementation LCSecondHandView {
	NSTimer *_timer;
}

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.opaque = NO;
		self.backgroundColor = [UIColor clearColor];
		self.userInteractionEnabled = NO;
	}
	return self;
}

- (void)didMoveToWindow {
	[super didMoveToWindow];
	[self restart];
}

// Aims for the next step each time, so it can't drift or stay behind after a sleep.
- (void)restart {
	[_timer invalidate];
	_timer = nil;
	if (!self.window) return;
	[self setNeedsDisplay];
	double now = CFAbsoluteTimeGetCurrent(), step = Step();
	_timer = [NSTimer timerWithTimeInterval:(floor(now / step) + 1) * step + 0.01 - now
	                                 target:self
	                               selector:@selector(tick)
	                               userInfo:nil
	                                repeats:NO];
	[[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)tick {
	[self restart];
	UpdateHands();
}

- (void)drawRect:(CGRect)rect {
	if (faceIcon) LCDrawSecondHand(faceIcon, UIGraphicsGetCurrentContext(), floor(TimeOfDay() / Step()) * Step());
}

@end

%hook SBApplicationIcon

- (UIImage *)generateIconImage:(int)format {
	// Only the home screen size is drawn live. SpringBoard also asks for small ones, for Spotlight.
	UIImage *image = %orig;
	const LCIcon *icon = IsClock((SBIcon *)self) ? IconForImage(image) : NULL;
	if (!icon) return image;
	if (!clockIcons) clockIcons = [NSHashTable weakObjectsHashTable];
	[clockIcons addObject:self];
	if (!enabled) return image;

	if (icon != faceIcon) {
		face = CopyWithoutHands(image, icon) ?: FaceUnderGloss(self, image, icon, format);
		faceIcon = face ? icon : NULL;
		if (!face) NSLog(@"[LiveClock] this isn't Apple's Clock icon, so it stays as it is");
		Report(face ? LCStatusWorking : LCStatusUnknownIcon);
	}
	if (!face) return image;

	UIGraphicsBeginImageContextWithOptions(face.size, NO, face.scale);
	[face drawAtPoint:CGPointZero];
	LCDrawHands(icon, UIGraphicsGetCurrentContext(), TimeOfDay());
	UIImage *live = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return live ?: image;
}

// In the background, SpringBoard loads the picture from disk and skips the method above.
// Apple's own Calendar icon says no here too.
- (BOOL)canGenerateImageInBackgroundForFormat:(int)format {
	return IsClock((SBIcon *)self) ? NO : %orig;
}

%end

%hook SBIconView

// Icon views are reused for other apps, so this also takes the second hand off again.
- (void)setDisplayedIconImage:(UIImage *)image {
	%orig;

	UIImageView *imageView = [self iconImageView];
	LCSecondHandView *hand = nil;
	for (UIView *view in imageView.subviews) {
		if ([view isKindOfClass:[LCSecondHandView class]]) hand = (LCSecondHandView *)view;
	}
	if (enabled && showsSecondHand && faceIcon && IsClock([self icon]) && IconForImage(image) == faceIcon) {
		if (hand) return;
		CGRect frame = CGRectMake(0, 0, faceIcon->width / faceIcon->scale, faceIcon->height / faceIcon->scale);
		[imageView addSubview:[[LCSecondHandView alloc] initWithFrame:frame]];
	} else {
		[hand removeFromSuperview];
	}
}

%end

%hook SBStatusBarDataManager

// Runs every minute, after sleep, and when the time or time zone changes.
- (void)_restartTimeItemTimer {
	%orig;
	UpdateHands();
}

%end

static void LoadSettings(void) {
	NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:LC_SETTINGS_PATH];
	enabled = [settings[@"enabled"] ?: @YES boolValue];
	showsSecondHand = [settings[@"secondHand"] ?: @YES boolValue];
	isSmooth = [settings[@"smooth"] ?: @NO boolValue];
}

static void SettingsChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object,
                            CFDictionaryRef info) {
	LoadSettings();
	for (SBIcon *icon in [clockIcons allObjects]) [icon reloadIconImage];
}

%ctor {
	@autoreleasepool {
		LoadSettings();
		%init;
		Report(LCStatusWaiting);
		CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, SettingsChanged,
		                                CFSTR(LC_SETTINGS_CHANGED), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
	}
}
