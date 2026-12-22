#import "SXMaterials.h"
#import <QuartzCore/QuartzCore.h>

#define RGB(rgb) [UIColor colorWithRed:((rgb) >> 16 & 255) / 255.0f green:((rgb) >> 8 & 255) / 255.0f blue:((rgb) & 255) / 255.0f alpha:1]
#define BLACK(a) [UIColor colorWithWhite:0 alpha:(a)]
#define WHITE(a) [UIColor colorWithWhite:1 alpha:(a)]

static UIImage *draw(CGSize size, void (^block)(CGContextRef context)) {
	UIGraphicsBeginImageContextWithOptions(size, NO, 0);
	block(UIGraphicsGetCurrentContext());
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

static CGGradientRef newGradient(UIColor *from, UIColor *to) {
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)@[(id)from.CGColor, (id)to.CGColor], NULL);
	CGColorSpaceRelease(space);
	return gradient;
}

static void shade(CGContextRef context, UIBezierPath *path, UIColor *top, UIColor *bottom) {
	CGRect box = path.bounds;
	CGGradientRef gradient = newGradient(top, bottom);
	CGContextSaveGState(context);
	[path addClip];
	CGContextDrawLinearGradient(context, gradient, CGPointMake(0, CGRectGetMinY(box)), CGPointMake(0, CGRectGetMaxY(box)), 0);
	CGContextRestoreGState(context);
	CGGradientRelease(gradient);
}

static void glow(CGContextRef context, CGPoint center, CGFloat radius, UIColor *from, UIColor *to) {
	CGGradientRef gradient = newGradient(from, to);
	CGContextDrawRadialGradient(context, gradient, center, 0, center, radius, 0);
	CGGradientRelease(gradient);
}

static UIBezierPath *oval(CGRect box) { return [UIBezierPath bezierPathWithOvalInRect:box]; }
static UIBezierPath *rounded(CGRect box, CGFloat radius) { return [UIBezierPath bezierPathWithRoundedRect:box cornerRadius:radius]; }

// The same grain every time.
static float grain(unsigned *seed) {
	*seed = *seed * 1103515245u + 12345u;
	return (*seed >> 16 & 0x7fff) / 32767.0f;
}

// Turned steel: light catches it in a cross, as on a real lathe-cut face.
static void steelDisc(CGContextRef context, CGRect box) {
	CGContextSaveGState(context);
	CGContextSetShadowWithColor(context, CGSizeMake(0, 2), 3, BLACK(0.75).CGColor);
	[RGB(0x4a4d51) setFill];
	[oval(box) fill];
	CGContextRestoreGState(context);
	shade(context, oval(box), RGB(0xffffff), RGB(0x55585c));

	CGRect face = CGRectInset(box, 1.5, 1.5);
	CGPoint center = CGPointMake(CGRectGetMidX(face), CGRectGetMidY(face));
	CGContextSaveGState(context);
	[oval(face) addClip];
	unsigned seed = 9;
	const int wedges = 120;
	for (int i = 0; i < wedges; i++) {
		float angle = i * 2 * M_PI / wedges;
		float light = 0.70f + 0.20f * cosf(2 * (angle - 2.2f)) + 0.05f * grain(&seed);
		[[UIColor colorWithRed:light * 0.97f green:light * 0.985f blue:light alpha:1] setFill];
		UIBezierPath *wedge = [UIBezierPath bezierPath];
		[wedge moveToPoint:center];
		[wedge addArcWithCenter:center radius:face.size.width startAngle:angle - 0.01 endAngle:angle + 2 * M_PI / wedges + 0.02 clockwise:YES];
		[wedge closePath];
		[wedge fill];
	}
	CGContextRestoreGState(context);
}

UIImage *SXSteelKnob(void) {
	return draw(CGSizeMake(32, 34), ^(CGContextRef context) {
		CGRect box = CGRectMake(3, 2, 26, 26);
		steelDisc(context, box);
		// A shallow dish for the fingertip, lit from below.
		shade(context, oval(CGRectInset(box, 7, 7)), BLACK(0.35), WHITE(0.35));
	});
}

static void addTriangle(UIBezierPath *path, CGFloat fromX, CGFloat toX) {
	[path moveToPoint:CGPointMake(fromX, 0)];
	[path addLineToPoint:CGPointMake(toX, 7)];
	[path addLineToPoint:CGPointMake(fromX, 14)];
	[path closePath];
}

UIImage *SXSteelButton(SXGlyph glyph, BOOL pressed) {
	static UIImage *drawn[4][2]; // music updates ask for these often
	if (drawn[glyph][pressed]) return drawn[glyph][pressed];
	UIBezierPath *path = [UIBezierPath bezierPath];
	switch (glyph) {
		case SXGlyphPrevious: addTriangle(path, 8, 0); addTriangle(path, 16, 8); break;
		case SXGlyphNext: addTriangle(path, 0, 8); addTriangle(path, 8, 16); break;
		case SXGlyphPlay: addTriangle(path, 3, 15); break;
		case SXGlyphPause:
			[path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(2, 0, 4, 14)]];
			[path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(10, 0, 4, 14)]];
			break;
	}
	drawn[glyph][pressed] = draw(CGSizeMake(46, 48), ^(CGContextRef context) {
		// The dark ring is the hole that the button sits in.
		shade(context, oval(CGRectMake(1, 1, 44, 44)), BLACK(0.75), WHITE(0.16));
		CGRect box = CGRectMake(4, 4, 38, 38);
		steelDisc(context, box);
		if (pressed) {
			[BLACK(0.3) setFill];
			[oval(box) fill];
		}
		CGContextTranslateCTM(context, 15, 17);
		[WHITE(0.55) setFill];
		[path fill]; // the lit lower lip of the engraving
		CGContextTranslateCTM(context, 0, -1);
		[RGB(0x25282c) setFill];
		[path fill];
	});
	return drawn[glyph][pressed];
}

// Draws glyph as large as fits in box, colored from top to bottom.
static UIImage *tinted(UIImage *glyph, CGSize size, CGRect box, UIColor *top, UIColor *bottom) {
	CGFloat scale = MIN(box.size.width / glyph.size.width, box.size.height / glyph.size.height);
	CGSize fit = CGSizeMake(glyph.size.width * scale, glyph.size.height * scale);
	return draw(size, ^(CGContextRef context) {
		CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
		[glyph drawInRect:CGRectMake(CGRectGetMidX(box) - fit.width / 2, CGRectGetMidY(box) - fit.height / 2, fit.width, fit.height)];
		CGContextSetBlendMode(context, kCGBlendModeSourceIn);
		CGGradientRef gradient = newGradient(top, bottom);
		CGContextDrawLinearGradient(context, gradient, CGPointMake(0, CGRectGetMinY(box)), CGPointMake(0, CGRectGetMaxY(box)),
		                            kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
		CGGradientRelease(gradient);
	});
}

UIImage *SXGlassSwitch(UIImage *glyph, BOOL on) {
	const CGSize size = CGSizeMake(62, 64);
	const CGRect plate = CGRectMake(3, 2, 56, 56);
	const CGRect face = CGRectInset(plate, 4, 4);
	const CGRect box = CGRectInset(plate, 13, 14);
	UIImage *symbol = on ? tinted(glyph, size, box, RGB(0xa8deff), RGB(0x1a8cff)) : tinted(glyph, size, box, RGB(0x8b9096), RGB(0x64696f));
	return draw(size, ^(CGContextRef context) {
		CGContextSaveGState(context);
		CGContextSetShadowWithColor(context, CGSizeMake(0, 2), 3, BLACK(0.7).CGColor);
		[RGB(0x4a4d51) setFill];
		[rounded(plate, 12) fill];
		CGContextRestoreGState(context);
		shade(context, rounded(plate, 12), RGB(0xf4f5f7), RGB(0x6b6f74));
		shade(context, rounded(CGRectInset(plate, 1.5, 1.5), 11), RGB(0xb4b8bd), RGB(0x868b91));
		[RGB(0x060607) setFill];
		[rounded(CGRectInset(face, -1, -1), 9) fill];
		shade(context, rounded(face, 8), RGB(0x2b2e33), RGB(0x101114));

		CGContextSaveGState(context);
		[rounded(face, 8) addClip];
		if (on) { // light spills onto the glass around the symbol
			glow(context, CGPointMake(CGRectGetMidX(face), CGRectGetMidY(face)), 30, [UIColor colorWithRed:0.1 green:0.5 blue:1 alpha:0.55], [UIColor colorWithRed:0 green:0.4 blue:1 alpha:0]);
			CGContextSetShadowWithColor(context, CGSizeZero, 7, RGB(0x2f9dff).CGColor);
			[symbol drawAtPoint:CGPointZero];
			CGContextSetShadowWithColor(context, CGSizeZero, 2.5, RGB(0x7cc8ff).CGColor);
		} else {
			CGContextSetShadowWithColor(context, CGSizeMake(0, -1), 0, BLACK(0.8).CGColor);
		}
		[symbol drawAtPoint:CGPointZero];
		CGContextSetShadowWithColor(context, CGSizeZero, 0, NULL);
		// The curved shine across the top of the glass.
		shade(context, oval(CGRectMake(face.origin.x - 14, face.origin.y - 34, face.size.width + 28, 54)), WHITE(0.30), WHITE(0.05));
		CGContextRestoreGState(context);
	});
}

UIImage *SXSliderTrack(BOOL lit) {
	return [draw(CGSizeMake(15, 11), ^(CGContextRef context) {
		shade(context, rounded(CGRectMake(0, 0, 15, 11), 5.5), BLACK(0.6), WHITE(0.22));
		UIBezierPath *groove = rounded(CGRectMake(1, 1, 13, 9), 4.5);
		if (lit) shade(context, groove, RGB(0x0a5fc4), RGB(0x6cc0ff));
		else shade(context, groove, RGB(0x040405), RGB(0x2a2c2f));
	}) resizableImageWithCapInsets:UIEdgeInsetsMake(0, 7, 0, 7)];
}

UIImage *SXGloss(CGSize size) {
	static UIImage *gloss; // every card is the same size
	static CGSize made;
	if (gloss && CGSizeEqualToSize(made, size)) return gloss;
	UIImage *image = draw(size, ^(CGContextRef context) {
		UIBezierPath *shine = [UIBezierPath bezierPath];
		[shine moveToPoint:CGPointZero];
		[shine addLineToPoint:CGPointMake(size.width, 0)];
		[shine addLineToPoint:CGPointMake(size.width, size.height * 0.30)];
		[shine addLineToPoint:CGPointMake(0, size.height * 0.62)];
		[shine closePath];
		shade(context, shine, WHITE(0.26), WHITE(0.03));
		[WHITE(0.6) setFill];
		CGContextFillRect(context, CGRectMake(0, 0, size.width, 1));
		[BLACK(0.35) setFill];
		CGContextFillRect(context, CGRectMake(0, size.height - 1, size.width, 1));
	});
	gloss = image;
	made = size;
	return image;
}

UIImage *SXRecord(CGFloat side) {
	return draw(CGSizeMake(side, side), ^(CGContextRef context) {
		CGRect all = CGRectMake(0, 0, side, side);
		shade(context, [UIBezierPath bezierPathWithRect:all], RGB(0xc9cdd2), RGB(0x80858b));
		CGPoint center = CGPointMake(side / 2, side / 2);
		CGFloat radius = side * 0.45;
		CGRect disc = CGRectMake(center.x - radius, center.y - radius, 2 * radius, 2 * radius);
		CGContextSaveGState(context);
		CGContextSetShadowWithColor(context, CGSizeMake(0, 2), 4, BLACK(0.6).CGColor);
		[RGB(0x101011) setFill];
		[oval(disc) fill];
		CGContextRestoreGState(context);
		for (CGFloat r = radius - 3; r > radius * 0.42; r -= 2) {
			[WHITE(0.09) setStroke];
			UIBezierPath *groove = oval(CGRectMake(center.x - r, center.y - r, 2 * r, 2 * r));
			groove.lineWidth = 0.5;
			[groove stroke];
		}
		// Two wedges of light across the grooves.
		for (int i = 0; i < 2; i++) {
			UIBezierPath *light = [UIBezierPath bezierPath];
			[light moveToPoint:center];
			[light addArcWithCenter:center radius:radius - 2 startAngle:-1.2 + i * M_PI endAngle:-0.7 + i * M_PI clockwise:YES];
			[light closePath];
			[WHITE(0.13) setFill];
			[light fill];
		}
		CGFloat label = radius * 0.36;
		shade(context, oval(CGRectMake(center.x - label, center.y - label, 2 * label, 2 * label)), RGB(0xffc14d), RGB(0xc46a08));
		[RGB(0x2a1a0c) setFill];
		[oval(CGRectMake(center.x - 2.5, center.y - 2.5, 5, 5)) fill];
	});
}

UILabel *SXEngravedLabel(CGFloat fontSize, BOOL bright) {
	UILabel *label = [[UILabel alloc] init];
	label.font = [UIFont boldSystemFontOfSize:fontSize];
	label.textColor = bright ? RGB(0xffffff) : RGB(0xb4b9bf);
	label.shadowColor = BLACK(0.8);
	label.shadowOffset = CGSizeMake(0, -1);
	label.backgroundColor = [UIColor clearColor];
	return label;
}

void SXFrame(CALayer *layer, CGFloat radius) {
	layer.backgroundColor = RGB(0xf2f3f5).CGColor;
	layer.cornerRadius = radius;
	layer.borderWidth = 0.5;
	layer.borderColor = RGB(0x7c8086).CGColor;
	layer.shadowColor = [UIColor blackColor].CGColor;
	layer.shadowOpacity = 0.75;
	layer.shadowRadius = 4;
	layer.shadowOffset = CGSizeMake(0, 3);
}

void SXSetFrameShadow(CALayer *layer, CGFloat radius) {
	// Without a path, an old phone works out every shadow again on every frame.
	layer.shadowPath = rounded(layer.bounds, radius).CGPath;
}
