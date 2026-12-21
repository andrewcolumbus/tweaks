// The leather, brass, glass and lamps that 6Switch is made of, all drawn in code.
#import <UIKit/UIKit.h>

typedef enum { SXGlyphPrevious, SXGlyphPlay, SXGlyphPause, SXGlyphNext } SXGlyph;

UIColor *SXLeather(void);                            // a tile that repeats
UIImage *SXRocker(BOOL on);                          // a rocker switch with a lamp
UIImage *SXBrassButton(SXGlyph glyph, BOOL pressed); // a round button with an engraved symbol
UIImage *SXBrassKnob(void);
UIImage *SXSliderTrack(BOOL lit);                    // stretches sideways
UIImage *SXGloss(CGSize size);                       // the shine on a card or a record sleeve
UIImage *SXRecord(CGFloat side);                     // stands in for missing album art

UILabel *SXEngravedLabel(CGFloat fontSize, BOOL bright); // text pressed into the leather
void SXFrame(CALayer *layer, CGFloat radius);            // an ivory frame with a shadow under it
void SXSetFrameShadow(CALayer *layer, CGFloat radius);   // call this when the size changes
