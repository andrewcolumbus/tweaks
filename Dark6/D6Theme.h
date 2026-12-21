// The chosen theme, as UIKit colors.
#import <UIKit/UIKit.h>
#import "D6Color.h"

extern const D6Palette *D6Current;

// The theme's own colors. UIKit stores its table colors without retaining them, because the ones it
// makes ignore retain and release. These are the same kind, so they can stand in for them.
extern UIColor *D6BaseColor, *D6GroupColor, *D6CellColor, *D6BarColor, *D6SeparatorColor, *D6NoColor;

void D6LoadTheme(NSString *name);

// NO for patterns and other colors that aren't plain RGB or gray.
BOOL D6ReadColor(CGColorRef color, D6RGB *rgb, CGFloat *alpha);

// NULL if the color should stay as it is. The caller releases the result.
CGColorRef D6CreateDarkBackground(CGColorRef color);
CGColorRef D6CreateLightText(CGColorRef color);

// These return the same color if it should stay as it is.
UIColor *D6DarkBackground(UIColor *color);
UIColor *D6LightText(UIColor *color);
UIColor *D6DarkBar(UIColor *color);

UIImage *D6AlertImage(UIImage *image);
