// Finds out what is behind a view, because dark text may only turn light on a dark background.
#import <UIKit/UIKit.h>

// Remembers that Dark6 darkened this view's background.
void D6SetDarkened(UIView *view, BOOL darkened);

// YES for views whose light background has to stay.
BOOL D6KeepsBackground(UIView *view);

// NO if the background is light, or a picture that can't be judged.
BOOL D6IsOnDark(UIView *view);

// YES if the nearest background was light until Dark6 darkened it.
BOOL D6IsOnDarkened(UIView *view);

// Reads the pixel already drawn at a point. NO if there isn't one.
BOOL D6PixelLuma(CGContextRef context, CGPoint point, CGFloat *luma);
