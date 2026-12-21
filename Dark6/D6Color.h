// Works out the dark version of a color. Plain C, so that the tests can run it on a Mac.
#pragma once
#include <stdbool.h>

typedef struct { float r, g, b; } D6RGB;

typedef struct {
	D6RGB base;       // replaces white
	D6RGB line;       // replaces mid gray, such as an app's own divider lines
	D6RGB group;      // behind a grouped table
	D6RGB cell;       // a grouped table's cells, and rounded buttons
	D6RGB bar;        // the tint of navigation bars, toolbars and tab bars
	D6RGB separator;  // between table cells
	D6RGB text;       // replaces black text
	D6RGB detail;     // replaces gray text
	float alert;      // how much of its brightness an alert keeps
} D6Palette;

typedef enum { D6ThemeDark, D6ThemeOLED, D6ThemeBlue, D6ThemeCount } D6Theme;

// A background darker than this counts as dark, so the text on it must be light.
#define D6_DARK_LUMA 0.4f

const D6Palette *D6PaletteForTheme(D6Theme theme);
float D6Luma(D6RGB color);

// Each changes the color and returns true, or leaves it alone and returns false. A color that
// has been changed is never changed again, because apps read colors back and set them elsewhere.
bool D6DarkenBackground(const D6Palette *palette, D6RGB *color);
bool D6LightenText(const D6Palette *palette, D6RGB *color);
bool D6DarkenBar(const D6Palette *palette, D6RGB *color);
