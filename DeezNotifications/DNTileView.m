#import "DNTileView.h"
#import "DNCore.h"
#import "DNGlyphs.h"
#import "DNSystem.h"

static const NSTimeInterval kConfirmSeconds = 3;

@implementation DNTileView {
	UILabel *_label;
	BOOL _on, _armed, _wanted;
	NSDate *_tapped;
}

- (id)initWithTileID:(NSString *)tileID {
	if ((self = [super initWithFrame:CGRectZero])) {
		_tileID = [tileID copy];
		self.backgroundColor = [UIColor clearColor];
		self.contentMode = UIViewContentModeRedraw;

		_label = [[UILabel alloc] init];
		_label.backgroundColor = [UIColor clearColor];
		_label.font = [UIFont boldSystemFontOfSize:10];
		_label.textAlignment = NSTextAlignmentCenter;
		_label.adjustsFontSizeToFitWidth = YES;
		_label.minimumScaleFactor = 0.7;
		_label.shadowColor = [UIColor colorWithWhite:0 alpha:0.8];
		_label.shadowOffset = CGSizeMake(0, -1);
		[self addSubview:_label];

		[self addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
		if (DNSettingsURL(tileID)) {
			[self addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];
		}
		self.isAccessibilityElement = YES;
		self.accessibilityLabel = DNTileTitle(tileID);
		self.accessibilityTraits = UIAccessibilityTraitButton;
		[self refresh];
	}
	return self;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	_label.frame = CGRectMake(3, 37, self.bounds.size.width - 6, 13);
}

- (void)refresh {
	NSTimeInterval sinceTap = _tapped ? -[_tapped timeIntervalSinceNow] : -1;
	if (!DNTileNeedsConfirmation(_tileID)) _on = DNDisplayedState(DNTileIsOn(_tileID), _wanted, sinceTap);
	_label.text = _armed ? @"Tap again" : DNTileTitle(_tileID);
	_label.textColor = [UIColor colorWithWhite:(_on || _armed) ? 1 : 0.7 alpha:1];
	if (!DNTileNeedsConfirmation(_tileID)) self.accessibilityValue = _on ? @"On" : @"Off";
	[self setNeedsDisplay];
}

- (void)tapped {
	if (!DNTileNeedsConfirmation(_tileID)) {
		_wanted = !_on;
		_tapped = [NSDate date];
		DNTileSetOn(_tileID, _wanted);
	} else if (_armed) {
		[self disarm];
		DNTilePerformAction(_tileID);
	} else {
		_armed = YES;
		[self performSelector:@selector(disarm) withObject:nil afterDelay:kConfirmSeconds];
		UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, @"Tap again to confirm");
	}
	[self refresh];
}

- (void)disarm {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(disarm) object:nil];
	_armed = NO;
	[self refresh];
}

- (void)held:(UILongPressGestureRecognizer *)press {
	if (press.state == UIGestureRecognizerStateBegan && self.onLongPress) self.onLongPress();
}

- (void)setHighlighted:(BOOL)highlighted {
	[super setHighlighted:highlighted];
	[self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
	CGSize size = self.bounds.size;
	if (_on || _armed || self.highlighted) { // the pale box behind a tab bar's selected item
		[[UIColor colorWithWhite:1 alpha:self.highlighted ? 0.22 : 0.10] setFill];
		[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(3, 3, size.width - 6, size.height - 6) cornerRadius:4] fill];
	}
	if (self.showsDivider) { // a groove: dark, then light
		CGFloat pixel = 1 / [UIScreen mainScreen].scale;
		[[UIColor colorWithWhite:0 alpha:0.55] setFill];
		UIRectFillUsingBlendMode(CGRectMake(size.width - 2 * pixel, 5, pixel, size.height - 10), kCGBlendModeNormal);
		[[UIColor colorWithWhite:1 alpha:0.16] setFill];
		UIRectFillUsingBlendMode(CGRectMake(size.width - pixel, 5, pixel, size.height - 10), kCGBlendModeNormal);
	}
	UIImage *glyph = DNTileGlyph(_tileID, _armed ? DNGlyphWarning : _on ? DNGlyphOn : DNGlyphOff);
	[glyph drawAtPoint:CGPointMake(roundf((size.width - glyph.size.width) / 2), roundf(22 - glyph.size.height / 2))];
}

@end
