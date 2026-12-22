// The steel and glass that 6Switch is made of, all drawn in code.
#import <UIKit/UIKit.h>

typedef enum { SXGlyphPrevious, SXGlyphPlay, SXGlyphPause, SXGlyphNext } SXGlyph;

UIImage *SXGlassSwitch(UIImage *glyph, BOOL on);     // a glass button that lights its symbol blue
UIImage *SXSteelButton(SXGlyph glyph, BOOL pressed); // a round button with an engraved symbol
UIImage *SXSteelKnob(void);
UIImage *SXSliderTrack(BOOL lit);                    // stretches sideways
UIImage *SXGloss(CGSize size);                       // the shine on a card or a record sleeve
UIImage *SXRecord(CGFloat side);                     // stands in for missing album art

UILabel *SXEngravedLabel(CGFloat fontSize, BOOL bright); // text pressed into the background
void SXFrame(CALayer *layer, CGFloat radius);            // a white frame with a shadow under it
void SXSetFrameShadow(CALayer *layer, CGFloat radius);   // call this when the size changes
