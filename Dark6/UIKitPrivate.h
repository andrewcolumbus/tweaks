// Parts of iOS 6 that its public headers leave out. tests/test_dark6.py checks that they exist.
#import <UIKit/UIKit.h>

@interface UIApplication (Dark6)
- (void)_setDefaultTopNavBarTintColor:(UIColor *)color;
- (void)relaunchSpringBoard;  // only in SpringBoard
@end

@interface UITableViewBackgroundView : UIView
@end

@interface UIGroupTableViewCellBackground : UIView
@end

@interface UIDateLabel : UILabel
@end

@interface UIWebDocumentView : UIView
@end

@interface UITextInputTraits : NSObject
@end

// Private in Core Graphics, but UIKit's own string drawing uses it.
typedef CGColorRef (*D6GetColor)(CGContextRef);
