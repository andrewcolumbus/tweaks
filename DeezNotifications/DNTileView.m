#import "DNTileView.h"
#import "DNCore.h"
#import "DNIcons.h"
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
	_label.frame = CGRectMake(2, 48, self.bounds.size.width - 4, 13);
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
	CGRect button = CGRectMake(floorf((self.bounds.size.width - 46) / 2), 6, 46, 38);
	UIColor *fill = [UIColor colorWithWhite:1 alpha:0.1];
	if (_armed) fill = [UIColor colorWithRed:0.80 green:0.18 blue:0.14 alpha:1];
	else if (_on) fill = [UIColor colorWithRed:0.93 green:0.56 blue:0.10 alpha:1];
	[fill setFill];
	[[UIBezierPath bezierPathWithRoundedRect:button cornerRadius:9] fill];
	if (self.highlighted) {
		[[UIColor colorWithWhite:0 alpha:0.35] setFill];
		[[UIBezierPath bezierPathWithRoundedRect:button cornerRadius:9] fill];
	}
	[[UIColor colorWithWhite:(_on || _armed) ? 1 : 0.75 alpha:1] set];
	DNDrawIcon(_tileID, UIGraphicsGetCurrentContext(), CGRectInset(button, 11, 7));
}

@end
