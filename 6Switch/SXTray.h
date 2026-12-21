#import <UIKit/UIKit.h>

// Covers the stock switcher bar with app cards and the control strip.
@interface SXTray : UIView
- (void)showApps:(NSArray *)identifiers;
- (void)refreshControls;
- (void)unload; // frees the previews while the switcher is closed
@end
