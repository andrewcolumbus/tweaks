// UIKit for Mac has no UIAlertView or UIActionSheet, so the test gives the Settings screens empty ones.
#ifdef __OBJC__
#import <UIKit/UIKit.h>
#define UIAlertView SixScaleTestAlert
#define UIAlertViewDelegate NSObject
#define UIActionSheet SixScaleTestSheet
#define UIActionSheetDelegate NSObject
@interface SixScaleTestAlert : NSObject
@property (nonatomic) NSInteger cancelButtonIndex;
- (id)initWithTitle:(NSString *)t message:(NSString *)m delegate:(id)d cancelButtonTitle:(NSString *)c otherButtonTitles:(NSString *)o, ...;
- (void)show;
@end
@interface SixScaleTestSheet : NSObject
- (id)initWithTitle:(NSString *)t delegate:(id)d cancelButtonTitle:(NSString *)c destructiveButtonTitle:(NSString *)x otherButtonTitles:(NSString *)o, ...;
- (void)showInView:(UIView *)view;
@end
#endif
