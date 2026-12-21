#import <UIKit/UIKit.h>
#import "Clock.h"

@interface SBIcon : NSObject
- (NSString *)applicationBundleID;
- (void)reloadIconImage;
@end

@interface SBIconView : UIView
- (SBIcon *)icon;
- (UIImageView *)iconImageView;
@end

static NSHashTable *clockIcons; // weak
static UIImage *face;           // the icon without hands
static const LCIcon *faceIcon;  // which of Apple's icons it came from. NULL until one is recognized
static int shownMinute = -1;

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

static UIImage *CopyWithoutHands(UIImage *image, const LCIcon *icon) {
	size_t bytesPerRow = icon->width * 4;
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, icon->width, icon->height, 8, bytesPerRow, space,
	                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	if (!context) return nil;

	UIImage *result = nil;
	CGContextDrawImage(context, CGRectMake(0, 0, icon->width, icon->height), image.CGImage);
	if (LCEraseHands(icon, CGBitmapContextGetData(context), bytesPerRow)) {
		CGImageRef erased = CGBitmapContextCreateImage(context);
		result = [UIImage imageWithCGImage:erased scale:icon->scale orientation:UIImageOrientationUp];
		CGImageRelease(erased);
	}
	CGContextRelease(context);
	return result;
}

// Does nothing until the minute changes. The home screen, the dock, folders and the app switcher all
// follow the icon, as they do when the Calendar icon changes day.
static void UpdateHands(void) {
	int minute = LCMinuteOnDial(TimeOfDay());
	if (minute == shownMinute) return;
	shownMinute = minute;
	for (SBIcon *icon in [clockIcons allObjects]) [icon reloadIconImage];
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

// Aims for the next whole second each time, so it can't drift or stay behind after a sleep.
- (void)restart {
	[_timer invalidate];
	_timer = nil;
	if (!self.window) return;
	[self setNeedsDisplay];
	double now = CFAbsoluteTimeGetCurrent();
	_timer = [NSTimer timerWithTimeInterval:floor(now) + 1.01 - now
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
	if (faceIcon) LCDrawSecondHand(faceIcon, UIGraphicsGetCurrentContext(), TimeOfDay());
}

@end

%hook SBApplicationIcon

- (UIImage *)generateIconImage:(int)format {
	if (!IsClock((SBIcon *)self)) return %orig;

	// Only the home screen size is drawn live. SpringBoard also asks for small ones, for Spotlight.
	UIImage *image = %orig;
	const LCIcon *icon = IconForImage(image);
	if (!icon) return image;
	if (icon != faceIcon) {
		face = CopyWithoutHands(image, icon);
		faceIcon = face ? icon : NULL;
		if (!face) NSLog(@"[LiveClock] this isn't Apple's Clock icon, so it stays as it is");
	}
	if (!face) return image;
	if (!clockIcons) clockIcons = [NSHashTable weakObjectsHashTable];
	[clockIcons addObject:self];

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
	if (faceIcon && IsClock([self icon]) && IconForImage(image) == faceIcon) {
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
