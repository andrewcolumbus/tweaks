#import <UIKit/UIKit.h>

// Replaces what is in the stock switcher bar, and keeps the bar's own background.
@interface SXTray : UIView
// Fills bar, hides everything else in it and stretches background to fit. SpringBoard can show
// its views again, so call this each time that bar lays itself out.
- (void)coverBar:(UIView *)bar background:(UIView *)background;
- (void)showApps:(NSArray *)identifiers;
- (void)refreshControls;
- (void)unload; // frees the previews while the switcher is closed
@end
