#include "D6Color.h"

#define HEX(v) { ((v) >> 16 & 0xff) / 255.0f, ((v) >> 8 & 0xff) / 255.0f, ((v) & 0xff) / 255.0f }

static const D6Palette kPalettes[D6ThemeCount] = {
	[D6ThemeDark] = {
		.base = HEX(0x1b1b1d), .line = HEX(0x3d3d42), .group = HEX(0x141416), .cell = HEX(0x252528),
		.bar = HEX(0x2b2b2f), .separator = HEX(0x3a3a3f), .text = HEX(0xededf0), .detail = HEX(0x9d9da5),
		.alert = 0.75f,
	},
	[D6ThemeOLED] = {
		.base = HEX(0x000000), .line = HEX(0x2c2c2f), .group = HEX(0x000000), .cell = HEX(0x0f0f11),
		.bar = HEX(0x000000), .separator = HEX(0x29292c), .text = HEX(0xededf0), .detail = HEX(0x9d9da5),
		.alert = 0.35f,
	},
	[D6ThemeBlue] = {
		.base = HEX(0x0e1a2e), .line = HEX(0x2b4166), .group = HEX(0x0a1322), .cell = HEX(0x152541),
		.bar = HEX(0x172b4d), .separator = HEX(0x263a5c), .text = HEX(0xe6edf7), .detail = HEX(0x92a6c5),
		.alert = 0.75f,
	},
};

static const float kLightBackground = 0.55f;  // darker backgrounds stay as they are
static const float kReadableText = 0.6f;      // lighter text stays as it is
static const float kDarkBar = 0.3f;           // darker bars stay as they are
static const float kTinted = 0.25f;           // more colorful than this isn't gray or off-white

const D6Palette *D6PaletteForTheme(D6Theme theme) {
	return &kPalettes[theme >= 0 && theme < D6ThemeCount ? theme : D6ThemeDark];
}

float D6Luma(D6RGB c) {
	return 0.299f * c.r + 0.587f * c.g + 0.114f * c.b;
}

static float chroma(D6RGB c) {
	float max = c.r > c.g ? c.r : c.g, min = c.r < c.g ? c.r : c.g;
	return (c.b > max ? c.b : max) - (c.b < min ? c.b : min);
}

static D6RGB mix(D6RGB a, D6RGB b, float t) {
	return (D6RGB){ a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t };
}

bool D6DarkenBackground(const D6Palette *palette, D6RGB *color) {
	float luma = D6Luma(*color);
	if (luma < kLightBackground || chroma(*color) > kTinted) return false;
	// White becomes the darkest color, so shades keep their order, only upside down.
	*color = mix(palette->line, palette->base, (luma - kLightBackground) / (1 - kLightBackground));
	return true;
}

bool D6LightenText(const D6Palette *palette, D6RGB *color) {
	float luma = D6Luma(*color);
	if (luma > kReadableText - 0.005f) return false;
	if (chroma(*color) < kTinted) {
		*color = mix(palette->text, palette->detail, luma / kReadableText);
	} else {
		// Links and values keep their hue. Add only as much white as it takes to read them.
		*color = mix(*color, (D6RGB){ 1, 1, 1 }, (kReadableText - luma) / (1 - luma));
	}
	return true;
}

bool D6DarkenBar(const D6Palette *palette, D6RGB *color) {
	float luma = D6Luma(*color);
	if (luma < kDarkBar + 0.005f) return false;
	*color = chroma(*color) < kTinted ? palette->bar : mix((D6RGB){ 0, 0, 0 }, *color, kDarkBar / luma);
	return true;
}
