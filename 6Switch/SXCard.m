#import "SXCard.h"
#import <QuartzCore/QuartzCore.h>
#import "SXLayout.h"
#import "SXMaterials.h"
#import "SXSystem.h"

@implementation SXCard {
	UIView *_body; // moves with the finger, so the card's own frame stays put
	UIView *_frame;
	UIImageView *_preview;
	UIImageView *_gloss;
	UIImageView *_icon;
	UILabel *_title;
}

- (id)initWithIdentifier:(NSString *)identifier {
	if ((self = [super initWithFrame:CGRectZero])) {
		_identifier = [identifier copy];

		_body = [[UIView alloc] init];
		[self addSubview:_body];

		_frame = [[UIView alloc] init];
		SXFrame(_frame.layer, 5);
		[_body addSubview:_frame];

		_preview = [[UIImageView alloc] init];
		_preview.backgroundColor = [UIColor colorWithRed:0.29 green:0.22 blue:0.17 alpha:1];
		_preview.contentMode = UIViewContentModeScaleAspectFill;
		_preview.clipsToBounds = YES;
		[_frame addSubview:_preview];

		_icon = [[UIImageView alloc] initWithImage:SXAppIcon(identifier)];
		_icon.contentMode = UIViewContentModeScaleAspectFit;
		_icon.layer.shadowOpacity = 0.7;
		_icon.layer.shadowRadius = 2;
		_icon.layer.shadowOffset = CGSizeMake(0, 1);
		[_body addSubview:_icon];

		_gloss = [[UIImageView alloc] init];
		[_frame addSubview:_gloss];

		_title = SXEngravedLabel(12, YES);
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
	_frame.frame = CGRectMake(0, 0, width, height);
	SXSetFrameShadow(_frame.layer, 5);
	_preview.frame = CGRectInset(_frame.bounds, 4, 4);
	_gloss.frame = _preview.frame;
	_gloss.image = SXGloss(_preview.frame.size);
	// A large icon stands in for the preview until it loads, then moves into the corner.
	_icon.frame = self.previewLoaded ? CGRectMake(-5, height - 27, 32, 32) : CGRectMake((width - 48) / 2, (height - 48) / 2, 48, 48);
	_title.frame = CGRectMake(-6, height + 5, width + 12, SX_TITLE_HEIGHT - 4);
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
			_body.transform = CGAffineTransformMakeTranslation(0, height * 1.2f);
			_body.alpha = 0;
		} completion:^(BOOL finished) {
			[self.delegate cardSwipedAway:self];
		}];
	} else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
		[self putBack];
	}
}

- (void)putBack {
	self.userInteractionEnabled = YES;
	[UIView animateWithDuration:0.2 animations:^{
		_body.transform = CGAffineTransformIdentity;
		_body.alpha = 1;
	}];
}

- (void)tapped {
	[self.delegate cardTapped:self];
}

- (void)held:(UILongPressGestureRecognizer *)press {
	if (press.state == UIGestureRecognizerStateBegan) [self.delegate cardHeld:self];
}

@end
