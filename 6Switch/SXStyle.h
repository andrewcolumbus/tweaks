#import <UIKit/UIKit.h>

#define SXColor(rgb) [UIColor colorWithRed:((rgb) >> 16 & 255) / 255.0f green:((rgb) >> 8 & 255) / 255.0f blue:((rgb) & 255) / 255.0f alpha:1]

#define SXTrayColor SXColor(0x1d2228)
#define SXPanelColor SXColor(0x2c333c)
#define SXTextColor SXColor(0xe8ebee)
#define SXDimTextColor SXColor(0x96a0ab)
#define SXAccentColor SXColor(0xffa630)

static inline UILabel *SXLabel(UIFont *font, UIColor *color) {
	UILabel *label = [[UILabel alloc] init];
	label.font = font;
	label.textColor = color;
	label.backgroundColor = [UIColor clearColor];
	return label;
}
