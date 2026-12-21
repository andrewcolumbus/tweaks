#import <UIKit/UIKit.h>

@interface DNTileView : UIControl
@property (nonatomic, copy, readonly) NSString *tileID;
@property (nonatomic, copy) void (^onLongPress)(void);
- (id)initWithTileID:(NSString *)tileID;
- (void)refresh;
@end
