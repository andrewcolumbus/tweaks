#import "SXCard.h"
#import <QuartzCore/QuartzCore.h>
#import "SXLayout.h"
#import "SXStyle.h"
#import "SXSystem.h"

@implementation SXCard {
	UIView *_body; // moves with the finger, so the card's own frame stays put
	UIImageView *_preview;
	UIImageView *_icon;
	UILabel *_title;
}

- (id)initWithIdentifier:(NSString *)identifier {
	if ((self = [super initWithFrame:CGRectZero])) {
		_identifier = [identifier copy];

		_body = [[UIView alloc] init];
		[self addSubview:_body];

		_preview = [[UIImageView alloc] init];
		_preview.backgroundColor = SXPanelColor;
		_preview.layer.cornerRadius = 7;
		_preview.layer.masksToBounds = YES;
		[_body addSubview:_preview];

		_icon = [[UIImageView alloc] initWithImage:SXAppIcon(identifier)];
		_icon.contentMode = UIViewContentModeScaleAspectFit;
		[_body addSubview:_icon];

		_title = SXLabel([UIFont boldSystemFontOfSize:11], SXTextColor);
		_title.textAlignment = NSTextAlignmentCenter;
		_title.text = SXAppName(identifier);
		[_body addSubview:_title];

		_pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(panned:)];
		[self addGestureRecognizer:_pan];
		[self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)]];
		[self addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(held:)]];

		self.isAccessibilityElement = YES;
		self.accessibilityLabel = _title.text;
		self.accessibilityTraits = UIAccessibilityTraitButton;
	}
	return self;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, height = self.bounds.size.height - SX_TITLE_HEIGHT;
	_body.bounds = self.bounds;
	_body.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
	_preview.frame = CGRectMake(0, 0, width, height);
	// A large icon stands in for the preview until it loads, then moves into the corner.
	_icon.frame = self.previewLoaded ? CGRectMake(5, height - 31, 26, 26) : CGRectMake((width - 48) / 2, (height - 48) / 2, 48, 48);
	_title.frame = CGRectMake(-4, height + 2, width + 8, SX_TITLE_HEIGHT - 2);
}

- (void)loadPreview {
	if (self.previewLoaded) return;
	UIImage *image = SXAppPreview(self.identifier, _preview.bounds.size);
	self.previewLoaded = image != nil;
	if (!image) return;
	_preview.image = image;
	[self setNeedsLayout];
}

// Only vertical drags belong to the card. Sideways ones scroll the row.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
	if (gesture != _pan) return YES;
	CGPoint velocity = [_pan velocityInView:self];
	return fabs(velocity.y) > fabs(velocity.x);
}

- (void)panned:(UIPanGestureRecognizer *)pan {
	float dy = [pan translationInView:self].y, height = _preview.bounds.size.height;

	if (pan.state == UIGestureRecognizerStateChanged) {
		_body.transform = CGAffineTransformMakeTranslation(0, SXDragOffset(dy));
		_body.alpha = SXDragAlpha(dy, height);
	} else if (pan.state == UIGestureRecognizerStateEnded && SXShouldClose(dy, [pan velocityInView:self].y, height)) {
		self.userInteractionEnabled = NO;
		[UIView animateWithDuration:0.18 animations:^{
			_body.transform = CGAffineTransformMakeTranslation(0, -height * 1.2f);
			_body.alpha = 0;
		} completion:^(BOOL finished) {
			[self.delegate cardSwipedAway:self];
		}];
	} else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
		[UIView animateWithDuration:0.2 animations:^{
			_body.transform = CGAffineTransformIdentity;
			_body.alpha = 1;
		}];
	}
}

- (void)tapped {
	[self.delegate cardTapped:self];
}

- (void)held:(UILongPressGestureRecognizer *)press {
	if (press.state == UIGestureRecognizerStateBegan) [self.delegate cardHeld:self];
}

@end
