// The pages to the left of the apps.
#import <UIKit/UIKit.h>

@interface SXPage : UIView
- (void)refresh;
@end

@interface SXTogglesPage : SXPage // rocker switches and brightness
@end

@interface SXMusicPage : SXPage // album art, controls and volume
@end
