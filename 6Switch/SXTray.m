#import "SXTray.h"
#import <QuartzCore/QuartzCore.h>
#import "SXCard.h"
#import "SXLayout.h"
#import "SXMaterials.h"
#import "SXPages.h"
#import "SXSystem.h"

enum { AlertQuitAll = 1, AlertQuitPlaying };

// Lets a swipe that starts on a switch change page, but never one that starts on a slider.
@interface SXScroller : UIScrollView
@end

@implementation SXScroller
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
	return ![view isKindOfClass:[UISlider class]];
}
@end

@interface SXTray () <SXCardDelegate, UIAlertViewDelegate, UIScrollViewDelegate>
@end

@implementation SXTray {
	SXScroller *_scroller; // toggles, then music, then the cards
	NSArray *_pages;
	UILabel *_empty;
	CAGradientLayer *_shade;
	CAShapeLayer *_threadShadow;
	CAShapeLayer *_thread;
	NSMutableArray *_cards;
	NSArray *_appsToQuit; // what "Quit All" covers, even if the switcher closes behind the alert
	SXCard *_cardToQuit;
	CGFloat _dragStart;
}

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.backgroundColor = SXLeather();
		_cards = [NSMutableArray array];

		// The tray sits below the app, so its top edge is in shadow and its middle is lit.
		_shade = [CAGradientLayer layer];
		_shade.colors = @[(id)[UIColor colorWithWhite:0 alpha:0.75].CGColor, (id)[UIColor colorWithWhite:1 alpha:0.07].CGColor,
		                  (id)[UIColor colorWithWhite:0 alpha:0].CGColor, (id)[UIColor colorWithWhite:0 alpha:0.5].CGColor];
		_shade.locations = @[@0, @0.07, @0.55, @1];
		[self.layer addSublayer:_shade];
		_threadShadow = [self addStitches:[UIColor colorWithWhite:0 alpha:0.6]];
		_thread = [self addStitches:[UIColor colorWithRed:0.85 green:0.68 blue:0.42 alpha:0.9]];

		_scroller = [[SXScroller alloc] init];
		_scroller.showsHorizontalScrollIndicator = NO;
		_scroller.delaysContentTouches = NO;
		_scroller.scrollsToTop = NO;
		_scroller.decelerationRate = UIScrollViewDecelerationRateFast;
		_scroller.delegate = self;
		[self addSubview:_scroller];

		_pages = @[[[SXTogglesPage alloc] init], [[SXMusicPage alloc] init]];
		for (SXPage *page in _pages) [_scroller addSubview:page];

		_empty = SXEngravedLabel(15, NO);
		_empty.text = @"No recent apps";
		_empty.textAlignment = NSTextAlignmentCenter;
		[_scroller addSubview:_empty];
	}
	return self;
}

- (CAShapeLayer *)addStitches:(UIColor *)color {
	CAShapeLayer *stitches = [CAShapeLayer layer];
	stitches.strokeColor = color.CGColor;
	stitches.fillColor = nil;
	stitches.lineWidth = 1.5;
	stitches.lineCap = kCALineCapRound;
	stitches.lineDashPattern = @[@5, @4.5];
	[self.layer addSublayer:stitches];
	return stitches;
}

- (SXMetrics)metrics {
	CGSize screen = [UIScreen mainScreen].bounds.size;
	BOOL landscape = self.bounds.size.width > MIN(screen.width, screen.height) + 1;
	return SXMetricsForScreen(screen.width, screen.height, landscape);
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, height = self.bounds.size.height;

	[CATransaction begin];
	[CATransaction setDisableActions:YES];
	_shade.frame = self.bounds;
	UIBezierPath *seam = [UIBezierPath bezierPath];
	for (int i = 0; i < 2; i++) {
		CGFloat y = i ? height - 5 : 6;
		[seam moveToPoint:CGPointMake(3, y)];
		[seam addLineToPoint:CGPointMake(width, y)];
	}
	_thread.path = seam.CGPath;
	[seam applyTransform:CGAffineTransformMakeTranslation(0, 1)];
	_threadShadow.path = seam.CGPath;
	[CATransaction commit];

	if (_scroller.bounds.size.width != width) { // it turned, so stay on the same page
		CGFloat old = _scroller.bounds.size.width;
		CGFloat page = old > 0 ? MIN(roundf(_scroller.contentOffset.x / old), SX_APPS_PAGE) : SX_APPS_PAGE;
		_scroller.frame = self.bounds;
		_scroller.contentSize = CGSizeMake(width * (SX_APPS_PAGE + 1), height);
		_scroller.contentOffset = CGPointMake(page * width, 0);
	}
	_scroller.frame = self.bounds;
	[_pages enumerateObjectsUsingBlock:^(SXPage *page, NSUInteger index, BOOL *stop) {
		page.frame = CGRectMake(index * width, 4, width, height - 8);
	}];
	_empty.frame = CGRectMake(SX_APPS_PAGE * width, 0, width, height);
	[self layoutCards];
}

- (void)layoutCards {
	SXMetrics metrics = [self metrics];
	CGFloat width = self.bounds.size.width, start = SX_APPS_PAGE * width;
	[_cards enumerateObjectsUsingBlock:^(SXCard *card, NSUInteger index, BOOL *stop) {
		card.frame = CGRectMake(start + SXCardX((int)index, metrics), SX_PADDING, metrics.cardWidth, metrics.cardHeight + SX_TITLE_HEIGHT);
	}];
	_scroller.contentSize = CGSizeMake(start + MAX(width, SXContentWidth((int)_cards.count, metrics)), self.bounds.size.height);
	_empty.hidden = _cards.count > 0;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scroller {
	_dragStart = scroller.contentOffset.x;
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scroller withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)target {
	CGFloat width = scroller.bounds.size.width;
	target->x = SXSnapOffset(_dragStart, target->x, velocity.x, width, [self metrics].cardWidth + SX_CARD_GAP, scroller.contentSize.width - width);
}

- (void)showApps:(NSArray *)identifiers {
	[self unload];
	for (NSString *identifier in identifiers) {
		if (!SXAppName(identifier)) continue; // a download or something else that isn't an app
		SXCard *card = [[SXCard alloc] initWithIdentifier:identifier];
		card.delegate = self;
		[_scroller.panGestureRecognizer requireGestureRecognizerToFail:card.pan];
		[_scroller addSubview:card];
		[_cards addObject:card];
	}
	[self setNeedsLayout];
	[self layoutIfNeeded];
	_scroller.contentOffset = CGPointMake(SX_APPS_PAGE * self.bounds.size.width, 0);
	[_pages makeObjectsPerformSelector:@selector(refresh)];
	[self performSelector:@selector(loadNextPreview:) withObject:@0 afterDelay:0];
}

// Loads one preview per pass, so opening the switcher stays smooth. Scrolling pauses it.
- (void)loadNextPreview:(NSNumber *)index {
	NSUInteger i = index.unsignedIntegerValue;
	if (i >= _cards.count) return;
	[_cards[i] loadPreview];
	[self performSelector:_cmd withObject:@(i + 1) afterDelay:0.02];
}

- (void)refreshControls {
	if (self.window) [_pages makeObjectsPerformSelector:@selector(refresh)];
}

- (void)unload {
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[_cards makeObjectsPerformSelector:@selector(removeFromSuperview)];
	[_cards removeAllObjects];
}

- (void)remove:(SXCard *)card {
	[card removeFromSuperview];
	[_cards removeObject:card];
	[UIView animateWithDuration:0.2 animations:^{ [self layoutCards]; }];
}

- (void)cardTapped:(SXCard *)card {
	SXOpenApp(card.identifier);
}

- (void)cardSwipedAway:(SXCard *)card {
	if (![_cards containsObject:card]) return; // the switcher closed during the animation
	if (SXIsPlaying() && [card.identifier isEqualToString:SXNowPlayingApp()]) {
		_cardToQuit = card;
		[self ask:[NSString stringWithFormat:@"Quit %@?", SXAppName(card.identifier)]
		   detail:@"It is playing audio, which will stop."
		   button:@"Quit"
		      tag:AlertQuitPlaying];
		return;
	}
	[self remove:card];
	SXQuitApp(card.identifier);
}

- (void)cardHeld:(SXCard *)card {
	_appsToQuit = [_cards valueForKey:@"identifier"];
	[self ask:@"Quit all apps?" detail:@"An app that is playing audio stays open." button:@"Quit All" tag:AlertQuitAll];
}

- (void)ask:(NSString *)title detail:(NSString *)detail button:(NSString *)button tag:(NSInteger)tag {
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:title message:detail delegate:self cancelButtonTitle:@"Cancel" otherButtonTitles:button, nil];
	alert.tag = tag;
	[alert show];
}

- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)button {
	BOOL cancelled = button == alert.cancelButtonIndex;
	if (alert.tag == AlertQuitPlaying) {
		SXCard *card = _cardToQuit;
		_cardToQuit = nil;
		if (cancelled) {
			[card putBack];
		} else if (card) {
			[self remove:card];
			SXQuitApp(card.identifier);
		}
		return;
	}
	if (cancelled) return;
	NSString *playing = SXIsPlaying() ? SXNowPlayingApp() : nil;
	for (NSString *identifier in _appsToQuit) {
		if (![identifier isEqualToString:playing]) SXQuitApp(identifier);
	}
	for (SXCard *card in [_cards copy]) {
		if (![card.identifier isEqualToString:playing]) [self remove:card];
	}
}

@end
