// Tile glyphs in iOS 6's style. They come from the system's own files on the device, so nothing of
// Apple's is in this package. A glyph that isn't there is drawn by DNIcons instead.
#import <UIKit/UIKit.h>

typedef enum { DNGlyphOff, DNGlyphOn, DNGlyphWarning } DNGlyphState;

UIImage *DNTileGlyph(NSString *tileID, DNGlyphState state);

// An image from a system folder, such as SpringBoard's slider knob, or nil.
UIImage *DNSystemImage(NSString *folder, NSString *name);
// The same image flattened to one color, at its own size, or nil.
UIImage *DNSystemTemplate(NSString *folder, NSString *name, UIColor *color);
