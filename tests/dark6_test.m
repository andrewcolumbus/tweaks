// Runs Dark6's color, background and alert code on this Mac. Built and run by test_dark6.py.
#import <UIKit/UIKit.h>
#import "D6Settings.h"
#import "D6Surface.h"
#import "D6Theme.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

static float channel(float c) { return c <= 0.03928f ? c / 12.92f : powf((c + 0.055f) / 1.055f, 2.4f); }
static float light(D6RGB c) { return 0.2126f * channel(c.r) + 0.7152f * channel(c.g) + 0.0722f * channel(c.b); }
static float contrast(D6RGB a, D6RGB b) {
	float x = light(a), y = light(b);
	return (fmaxf(x, y) + 0.05f) / (fminf(x, y) + 0.05f);
}
static BOOL near(D6RGB a, D6RGB b) { return fabsf(a.r - b.r) + fabsf(a.g - b.g) + fabsf(a.b - b.b) < 0.01f; }

static void testColors(const D6Palette *p) {
	D6RGB white = { 1, 1, 1 }, black = { 0, 0, 0 };
	CHECK(D6DarkenBackground(p, &white) && near(white, p->base));
	CHECK(D6LightenText(p, &black) && near(black, p->text));

	// Text has to be readable on everything that a light background can turn into.
	D6RGB backgrounds[] = { p->base, p->line, p->group, p->cell, p->bar };
	for (int i = 0; i < 5; i++) CHECK(contrast(p->text, backgrounds[i]) >= 7 && D6Luma(backgrounds[i]) < D6_DARK_LUMA);
	CHECK(contrast(p->detail, p->base) >= 4.5 && contrast(p->detail, p->cell) >= 4.5 && contrast(p->detail, p->group) >= 4.5);

	// Apps read a color back and set it again, so a changed color must never change twice.
	bool (*changes[])(const D6Palette *, D6RGB *) = { D6DarkenBackground, D6LightenText, D6DarkenBar };
	for (int change = 0; change < 3; change++) {
		for (int i = 0; i < 11 * 11 * 11; i++) {
			D6RGB once = { i % 11 / 10.0f, i / 11 % 11 / 10.0f, i / 121 / 10.0f };
			if (!changes[change](p, &once)) continue;
			D6RGB twice = once;
			CHECK(!changes[change](p, &twice) && near(once, twice));
			if (change == 0) CHECK(D6Luma(once) < D6_DARK_LUMA);
			if (change == 1) CHECK(contrast(once, p->cell) >= 4.5 && contrast(once, p->base) >= 4.5);
		}
	}

	D6RGB yellow = { 1, 0.9f, 0.3f }, darkGray = { 0.2f, 0.2f, 0.2f }, link = { 0.2f, 0.31f, 0.52f };
	CHECK(!D6DarkenBackground(p, &yellow));   // a highlight stays a highlight
	CHECK(!D6DarkenBackground(p, &darkGray)); // already dark
	CHECK(D6LightenText(p, &link) && link.b > link.g && link.g > link.r);  // still blue
}

static NSMutableArray *kept;  // views don't hold on to their superview

static UIView *box(UIColor *color, UIView *parent) {
	UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 200, 100)];
	[kept addObject:view];
	view.backgroundColor = color;
	[parent addSubview:view];
	return view;
}

static UILabel *label(UIView *parent) {
	UILabel *view = [[UILabel alloc] initWithFrame:CGRectMake(10, 10, 100, 20)];
	view.backgroundColor = [UIColor clearColor];
	[parent addSubview:view];
	return view;
}

static UIImage *picture(CGSize size, void (^draw)(void)) {
	UIGraphicsBeginImageContextWithOptions(size, NO, 2);
	draw();
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

static void testSurfaces(void) {
	UIColor *yellow = [UIColor colorWithRed:1 green:0.9 blue:0.3 alpha:1];
	UIImage *paper = picture(CGSizeMake(10, 10), ^{ [yellow setFill]; UIRectFill(CGRectMake(0, 0, 10, 10)); });

	CHECK(D6IsOnDark(label(box(D6BaseColor, nil))));
	CHECK(D6IsOnDark(label(box(nil, box(D6BaseColor, nil)))));
	CHECK(!D6IsOnDark(label(box(yellow, box(D6BaseColor, nil)))));
	CHECK(!D6IsOnDark(label(box([UIColor colorWithPatternImage:paper], nil))));
	CHECK(!D6IsOnDark(label(box(nil, nil))));  // nothing known, so leave the text alone

	// A speech bubble or a button's art is a picture beside the label, not above it.
	UIView *view = box(D6BaseColor, nil);
	UIImageView *image = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 200, 100)];
	image.image = paper;
	[view addSubview:image];
	UILabel *text = label(view);
	CHECK(!D6IsOnDark(text));
	image.frame = CGRectMake(12, 12, 16, 16);  // only an icon
	CHECK(D6IsOnDark(text));
	image.frame = view.bounds;
	image.hidden = YES;
	CHECK(D6IsOnDark(text));

	UINavigationBar *bar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 0, 200, 44)];
	[box(D6BaseColor, nil) addSubview:bar];
	CHECK(!D6IsOnDark(label(bar)));

	UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 100, 30)];
	[box(D6BaseColor, nil) addSubview:field];
	CHECK(D6IsOnDark(field));
	field.borderStyle = UITextBorderStyleRoundedRect;
	CHECK(!D6IsOnDark(field));
	CHECK(D6KeepsBackground(field) && D6KeepsBackground(image) && !D6KeepsBackground(view) && !D6KeepsBackground(text));

	// Only a background that Dark6 darkened makes a see-through web page need white behind it.
	UIView *app = box([UIColor blackColor], nil), *changed = box(D6BaseColor, nil);
	D6SetDarkened(changed, YES);
	CHECK(!D6IsOnDarkened(label(app)) && D6IsOnDarkened(label(changed)));
	D6SetDarkened(changed, NO);
	CHECK(!D6IsOnDarkened(label(changed)));
}

static void testPixels(void) {
	// Laid out like the bitmaps that Core Animation gives to drawRect: on a Retina screen.
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(NULL, 80, 40, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	CGContextTranslateCTM(context, 0, 40);
	CGContextScaleCTM(context, 2, -2);
	CGContextSetRGBFillColor(context, 1, 1, 1, 1);
	CGContextFillRect(context, CGRectMake(0, 0, 20, 10));   // white at the top left
	CGContextSetRGBFillColor(context, 0, 0, 0, 1);
	CGContextFillRect(context, CGRectMake(20, 0, 20, 10));  // black at the top right

	CGFloat luma = -1;
	CHECK(D6PixelLuma(context, CGPointMake(5, 5), &luma) && luma > 0.99);
	CHECK(D6PixelLuma(context, CGPointMake(25, 5), &luma) && luma < 0.01);
	CHECK(!D6PixelLuma(context, CGPointMake(5, 15), &luma));  // nothing drawn there yet
	CHECK(!D6PixelLuma(context, CGPointMake(-1, 5), &luma) && !D6PixelLuma(context, CGPointMake(5, -1), &luma));
	CHECK(!D6PixelLuma(context, CGPointMake(40, 5), &luma) && !D6PixelLuma(context, CGPointMake(5, 20), &luma));
	CGContextRelease(context);

	CGContextRef gray = CGBitmapContextCreate(NULL, 8, 8, 8, 0, NULL, kCGImageAlphaOnly);
	CHECK(!D6PixelLuma(gray, CGPointMake(1, 1), &luma));
	CGContextRelease(gray);
	CGColorSpaceRelease(space);
}

static void pixel(UIImage *image, CGPoint at, CGFloat out[4]) {
	uint8_t raw[4] = { 0 };
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef context = CGBitmapContextCreate(raw, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
	size_t width = CGImageGetWidth(image.CGImage), height = CGImageGetHeight(image.CGImage);
	CGContextDrawImage(context, CGRectMake(-at.x * image.scale, at.y * image.scale + 1 - (CGFloat)height, width, height), image.CGImage);
	CGContextRelease(context);
	CGColorSpaceRelease(space);
	for (int i = 0; i < 4; i++) out[i] = raw[i] / 255.0;
}

static void testAlertImage(void) {
	UIImage *blue = picture(CGSizeMake(40, 40), ^{
		[[UIColor colorWithRed:0.1 green:0.2 blue:0.6 alpha:0.8] setFill];
		[[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 40, 40) cornerRadius:12] fill];
	});
	UIImage *dark = D6AlertImage(blue);
	CGFloat corner[4], middle[4];
	pixel(dark, CGPointMake(0, 0), corner);
	pixel(dark, CGPointMake(20, 20), middle);
	CHECK(CGSizeEqualToSize(dark.size, blue.size) && dark.scale == blue.scale);  // UIAlertView stretches it by hand
	CHECK(corner[3] < 0.05);
	CHECK(fabs(middle[3] - 0.8) < 0.03);
	CHECK(middle[2] < 0.3 && middle[2] - middle[0] < 0.25);  // no longer bright blue
	CHECK(D6AlertImage(blue) == dark);
	CHECK(D6AlertImage(nil) == nil);
}

static void testColorObjects(void) {
	CGColorRef gone = D6CreateDarkBackground([UIColor clearColor].CGColor);
	CHECK(gone == NULL && D6CreateDarkBackground(NULL) == NULL);
	CGColorRef half = D6CreateDarkBackground([UIColor colorWithWhite:1 alpha:0.5].CGColor);
	CHECK(half && fabs(CGColorGetAlpha(half) - 0.5) < 0.01);
	CGColorRelease(half);
	UIColor *red = [UIColor colorWithRed:0.8 green:0 blue:0 alpha:1];
	CHECK(D6DarkBackground(red) == red && D6DarkBackground(nil) == nil && D6DarkBar(nil) == nil);
}

static void testSettings(void) {
	CHECK(D6AppStartsOn(@"com.apple.Preferences") && !D6AppStartsOn(@"com.apple.mobilenotes"));
	CHECK(D6Flag(nil, @"enabled", YES) && !D6Flag(nil, @"enabled", NO));
	CHECK(!D6Flag(@{ @"enabled": @NO }, @"enabled", YES));
	CHECK(D6Flag(@{ @"enabled": @[] }, @"enabled", YES));  // a damaged file must not crash every app
}

int main(void) {
	@autoreleasepool {
		kept = [NSMutableArray array];
		for (int theme = 0; theme < D6ThemeCount; theme++) testColors(D6PaletteForTheme(theme));
		CHECK(D6PaletteForTheme(99) == D6PaletteForTheme(D6ThemeDark));
		for (id theme in @[ @"dark", @"oled", @"blue", @"unknown", @7 ]) {
			D6LoadTheme(theme);
			testSurfaces();
			testAlertImage();
		}
		D6LoadTheme(nil);
		CHECK(D6Current == D6PaletteForTheme(D6ThemeDark));
		testColorObjects();
		testPixels();
		testSettings();
	}
	return failures != 0;
}
