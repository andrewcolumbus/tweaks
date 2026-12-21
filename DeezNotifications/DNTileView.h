#import <UIKit/UIKit.h>

@interface DNTileView : UIControl
@property (nonatomic, copy, readonly) NSString *tileID;
@property (nonatomic, copy) void (^onLongPress)(void);
@property (nonatomic) BOOL showsDivider; // a groove along the right edge
- (id)initWithTileID:(NSString *)tileID;
- (void)refresh;
@end
