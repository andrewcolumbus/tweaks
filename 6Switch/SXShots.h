// Real pictures of apps, kept at card size in memory and on disk. Call these on the main thread.
#import <UIKit/UIKit.h>

void SXShotSave(NSString *identifier, UIImage *screen, int orientation, CGSize size);
UIImage *SXShotLoad(NSString *identifier); // nil if there is none
void SXShotDelete(NSString *identifier);

// Turns a picture of the whole screen the right way up and fills size with it.
// Returns nil if the screen came out blank, which means that it could not be captured.
UIImage *SXShotPrepare(UIImage *screen, int orientation, CGSize size, CGFloat scale);
