#import "SXTray.h"
#import "SXCard.h"
#import "SXLayout.h"
#import "SXStrip.h"
#import "SXStyle.h"
#import "SXSystem.h"

@interface SXTray () <SXCardDelegate, UIAlertViewDelegate>
@end

@implementation SXTray {
	UIView *_edge;
	UIScrollView *_row;
	UILabel *_empty;
	SXStrip *_strip;
	NSMutableArray *_cards;
	NSArray *_appsToQuit; // what "Quit All" covers, even if the switcher closes behind the alert
}

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.backgroundColor = SXTrayColor;
		_cards = [NSMutableArray array];

		_edge = [[UIView alloc] init];
		_edge.backgroundColor = SXAccentColor;
		[self addSubview:_edge];

		_empty = SXLabel([UIFont boldSystemFontOfSize:14], SXDimTextColor);
		_empty.text = @"No recent apps";
		_empty.textAlignment = NSTextAlignmentCenter;
		[self addSubview:_empty];

		_row = [[UIScrollView alloc] init];
		_row.showsHorizontalScrollIndicator = NO;
		_row.alwaysBounceHorizontal = YES;
		_row.scrollsToTop = NO;
		[self addSubview:_row];

		_strip = [[SXStrip alloc] init];
		[self addSubview:_strip];
	}
	return self;
}

- (SXMetrics)metrics {
	CGSize screen = [UIScreen mainScreen].bounds.size;
	BOOL landscape = self.bounds.size.width > MIN(screen.width, screen.height) + 1;
	return SXMetricsForScreen(screen.width, screen.height, landscape);
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
	_edge.frame = CGRectMake(0, 0, width, 1);
	_row.frame = CGRectMake(0, 0, width, height - SX_STRIP_HEIGHT);
	_empty.frame = _row.frame;
	_strip.frame = CGRectMake(0, height - SX_STRIP_HEIGHT, width, SX_STRIP_HEIGHT);
	[self layoutCards];
}

- (void)layoutCards {
	SXMetrics metrics = [self metrics];
	[_cards enumerateObjectsUsingBlock:^(SXCard *card, NSUInteger index, BOOL *stop) {
		card.frame = CGRectMake(SXCardX((int)index, metrics), SX_PADDING, metrics.cardWidth, metrics.cardHeight + SX_TITLE_HEIGHT);
	}];
	_row.contentSize = CGSizeMake(SXContentWidth((int)_cards.count, metrics), _row.bounds.size.height);
	_empty.hidden = _cards.count > 0;
}

- (void)showApps:(NSArray *)identifiers {
	[self unload];
	for (NSString *identifier in identifiers) {
		if (!SXAppName(identifier)) continue; // a download or something else that isn't an app
		SXCard *card = [[SXCard alloc] initWithIdentifier:identifier];
		card.delegate = self;
		[_row.panGestureRecognizer requireGestureRecognizerToFail:card.pan];
		[_row addSubview:card];
		[_cards addObject:card];
	}
	_row.contentOffset = CGPointZero;
	[self setNeedsLayout];
	[self layoutIfNeeded];
	[_strip refresh];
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
	if (self.window) [_strip refresh];
}

- (void)unload {
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[_cards makeObjectsPerformSelector:@selector(removeFromSuperview)];
	[_cards removeAllObjects];
}

- (void)cardTapped:(SXCard *)card {
	SXOpenApp(card.identifier);
}

- (void)cardSwipedAway:(SXCard *)card {
	[card removeFromSuperview];
	if (![_cards containsObject:card]) return; // the switcher closed during the animation
	[_cards removeObject:card];
	SXQuitApp(card.identifier);
	[UIView animateWithDuration:0.2 animations:^{ [self layoutCards]; }];
}

- (void)cardHeld:(SXCard *)card {
	_appsToQuit = [_cards valueForKey:@"identifier"];
	[[[UIAlertView alloc] initWithTitle:@"Quit all apps?"
	                            message:@"An app that is playing audio stays open."
	                           delegate:self
	                  cancelButtonTitle:@"Cancel"
	                  otherButtonTitles:@"Quit All", nil] show];
}

- (void)alertView:(UIAlertView *)alert clickedButtonAtIndex:(NSInteger)button {
	if (button == alert.cancelButtonIndex) return;
	NSString *playing = SXIsPlaying() ? SXNowPlayingApp() : nil;
	for (NSString *identifier in _appsToQuit) {
		if (![identifier isEqualToString:playing]) SXQuitApp(identifier);
	}
	for (SXCard *card in [_cards copy]) {
		if ([card.identifier isEqualToString:playing]) continue;
		[card removeFromSuperview];
		[_cards removeObject:card];
	}
	[UIView animateWithDuration:0.2 animations:^{ [self layoutCards]; }];
}

@end
