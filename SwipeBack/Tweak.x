#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Gesture.h"

@interface UINavigationController (Private)
- (BOOL)_isTransitioning;
@end

// Beats the scroll views and table cells underneath, but only once shouldBegin says yes.
@interface ACSwipeBackRecognizer : UIPanGestureRecognizer
@end

@implementation ACSwipeBackRecognizer
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other {
	return YES;
}
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other {
	return NO;
}
@end

// Draws a view that isn't on screen. A scroll view's visible part starts at its bounds origin.
static UIImage *Snapshot(UIView *view) {
	CGRect bounds = view.bounds;
	if (CGRectIsEmpty(bounds)) return nil;
	UIGraphicsBeginImageContextWithOptions(bounds.size, NO, 0);
	CGContextRef context = UIGraphicsGetCurrentContext();
	CGContextTranslateCTM(context, -bounds.origin.x, -bounds.origin.y);
	[view.layer renderInContext:context];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

// One per navigation controller. The app's own screens aren't told anything until a swipe
// finishes, and then it is an ordinary pop. A cancelled swipe leaves no trace.
@interface ACSwipeBack : NSObject <UIGestureRecognizerDelegate>
- (id)initWithNavigationController:(UINavigationController *)nav;
@end

@implementation ACSwipeBack {
	__weak UINavigationController *_nav;
	UIPanGestureRecognizer *_pan;
	UIViewController *_top; // the screen being dragged. nil when idle
	UIView *_topView;
	CGAffineTransform _transform;
	BOOL _topWasEnabled, _barWasEnabled, _topFilledParent;
	UIView *_backdrop, *_dim, *_shadow;
	UIImageView *_previous;
}

- (id)initWithNavigationController:(UINavigationController *)nav {
	if ((self = [super init])) {
		_nav = nav;
		_pan = [[ACSwipeBackRecognizer alloc] initWithTarget:self action:@selector(pan:)];
		_pan.maximumNumberOfTouches = 1;
		_pan.delegate = self;
		[nav.view addGestureRecognizer:_pan];
	}
	return self;
}

// The view can outlive its navigation controller, and recognizers don't retain their targets.
- (void)dealloc {
	if (_top) [self cleanUp];
	_pan.delegate = nil;
	[_pan removeTarget:self action:NULL];
	[_pan.view removeGestureRecognizer:_pan];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)pan shouldReceiveTouch:(UITouch *)touch {
	UINavigationController *nav = _nav;
	return nav && SwipeStartsAtEdge([touch locationInView:nav.view].x) &&
	       ![touch.view isKindOfClass:[UISlider class]] &&
	       ![touch.view isDescendantOfView:nav.navigationBar];
}

- (BOOL)gestureRecognizerShouldBegin:(UIPanGestureRecognizer *)pan {
	UINavigationController *nav = _nav;
	if (!nav || _top || nav.viewControllers.count < 2 || nav.navigationBarHidden) return NO;
	if (nav.presentedViewController || !nav.topViewController.view.superview) return NO;
	if ([nav respondsToSelector:@selector(_isTransitioning)] && [nav _isTransitioning]) return NO;

	// No back button, or something like Cancel in its place, means the app wants a say. iOS 7 agrees.
	UINavigationItem *item = nav.topViewController.navigationItem;
	if (item.hidesBackButton || (item.leftBarButtonItems.count && !item.leftItemsSupplementBackButton)) return NO;

	return SwipeIsBackwards([pan translationInView:nav.view]);
}

- (void)pan:(UIPanGestureRecognizer *)pan {
	UINavigationController *nav = _nav;
	CGFloat moved = [pan translationInView:nav.view].x;

	if (pan.state == UIGestureRecognizerStateBegan) {
		[self beginAt:[pan locationInView:nav.view]];
	}
	if (!_top) return;

	// The app moved to another screen by itself, so there is nothing left to drag.
	if (nav.topViewController != _top) {
		[self cleanUp];
		return;
	}

	CGFloat width = _topView.bounds.size.width;
	CGFloat progress = SwipeProgress(moved, width);
	switch (pan.state) {
		case UIGestureRecognizerStateBegan:
		case UIGestureRecognizerStateChanged:
			[self showProgress:progress];
			break;
		case UIGestureRecognizerStateEnded:
		case UIGestureRecognizerStateCancelled:
		case UIGestureRecognizerStateFailed: {
			CGFloat speed = [pan velocityInView:nav.view].x;
			BOOL finish = pan.state == UIGestureRecognizerStateEnded && SwipeShouldFinish(progress, speed);
			[self settle:finish time:SwipeSettleTime((finish ? 1 - progress : progress) * width, speed)];
			break;
		}
		default:
			break;
	}
}

- (void)beginAt:(CGPoint)point {
	UINavigationController *nav = _nav;
	NSArray *stack = nav.viewControllers;
	UIViewController *previous = stack[stack.count - 2];
	_top = nav.topViewController;
	_topView = _top.view;
	_transform = _topView.transform;

	// Stop any scrolling that started with the same touch.
	for (UIView *view = [nav.view hitTest:point withEvent:nil]; view && view != nav.view; view = view.superview) {
		if (![view isKindOfClass:[UIScrollView class]]) continue;
		UIGestureRecognizer *scroll = ((UIScrollView *)view).panGestureRecognizer;
		if (!scroll.enabled) continue;
		scroll.enabled = NO;
		scroll.enabled = YES;
	}
	_topWasEnabled = _topView.userInteractionEnabled;
	_barWasEnabled = nav.navigationBar.userInteractionEnabled;
	_topView.userInteractionEnabled = NO;
	nav.navigationBar.userInteractionEnabled = NO;

	CGRect frame = _topView.frame;
	_topFilledParent = CGRectEqualToRect(frame, _topView.superview.bounds);
	_backdrop = [[UIView alloc] initWithFrame:frame];
	_backdrop.clipsToBounds = YES;
	_backdrop.backgroundColor = [UIColor whiteColor];
	if ([previous isViewLoaded]) {
		if (previous.view.backgroundColor) _backdrop.backgroundColor = previous.view.backgroundColor;
		_previous = [[UIImageView alloc] initWithImage:Snapshot(previous.view)];
		[_backdrop addSubview:_previous];
	}
	_dim = [[UIView alloc] initWithFrame:_backdrop.bounds];
	_dim.backgroundColor = [UIColor blackColor];
	[_backdrop addSubview:_dim];

	_shadow = [[UIView alloc] initWithFrame:CGRectMake(frame.origin.x - 8, frame.origin.y, 8, frame.size.height)];
	CAGradientLayer *gradient = [CAGradientLayer layer];
	gradient.frame = _shadow.bounds;
	gradient.startPoint = CGPointMake(0, 0.5);
	gradient.endPoint = CGPointMake(1, 0.5);
	gradient.colors = @[ (id)[UIColor clearColor].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.35].CGColor ];
	[_shadow.layer addSublayer:gradient];

	[_topView.superview insertSubview:_backdrop belowSubview:_topView];
	[_topView.superview insertSubview:_shadow belowSubview:_topView];
}

- (void)showProgress:(CGFloat)progress {
	CGFloat width = _topView.bounds.size.width;
	CGAffineTransform slide = CGAffineTransformMakeTranslation(progress * width, 0);
	_topView.transform = CGAffineTransformConcat(_transform, slide);
	_shadow.transform = slide;
	_previous.transform = CGAffineTransformMakeTranslation(-0.3 * width * (1 - progress), 0);
	_dim.alpha = 0.25 * (1 - progress);
}

- (void)settle:(BOOL)finish time:(NSTimeInterval)time {
	UIViewController *top = _top;
	[UIView animateWithDuration:time
		delay:0
		options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
		animations:^{
			[self showProgress:finish ? 1 : 0];
		}
		completion:^(BOOL done) {
			if (_top != top) return; // already cleaned up
			UINavigationController *nav = _nav;
			// Put everything back first, so UIKit pops an ordinary screen. None of this is drawn
			// until the end, so it doesn't flicker.
			[self cleanUp];
			if (finish && nav.topViewController == top) {
				CATransition *fade = [CATransition animation];
				fade.duration = 0.2;
				[nav.navigationBar.layer addAnimation:fade forKey:@"ACSwipeBack"];
				[nav popViewControllerAnimated:NO];
				[nav.view layoutIfNeeded]; // UIKit swaps the screens during layout
			}
		}];
}

- (void)cleanUp {
	_topView.transform = _transform;
	// If UIKit resized the screen mid-swipe (a call starting, say), it did so with the slide applied.
	if (_topFilledParent && _topView.superview) _topView.frame = _topView.superview.bounds;
	_topView.userInteractionEnabled = _topWasEnabled;
	_nav.navigationBar.userInteractionEnabled = _barWasEnabled;
	[_backdrop removeFromSuperview];
	[_shadow removeFromSuperview];
	_backdrop = _dim = _shadow = nil;
	_previous = nil;
	_topView = nil;
	_top = nil;
}

@end

%hook UINavigationController

- (void)loadView {
	%orig;
	static char key;
	if (![self isViewLoaded] || objc_getAssociatedObject(self, &key)) return;
	ACSwipeBack *swipe = [[ACSwipeBack alloc] initWithNavigationController:self];
	objc_setAssociatedObject(self, &key, swipe, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

%end

%ctor {
	@autoreleasepool {
		NSBundle *app = [NSBundle mainBundle];
		BOOL isApp = [[app bundlePath] hasSuffix:@".app"];
		BOOL isSpringBoard = [[app bundleIdentifier] isEqualToString:@"com.apple.springboard"];
		// iOS 7 and later have this gesture already.
		BOOL builtIn = [UINavigationController instancesRespondToSelector:NSSelectorFromString(@"interactivePopGestureRecognizer")];
		if (isApp && !isSpringBoard && !builtIn) {
			%init;
		}
	}
}
