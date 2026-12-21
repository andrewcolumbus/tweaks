#import <UIKit/UIKit.h>

@class SXCard;

@protocol SXCardDelegate <NSObject>
- (void)cardTapped:(SXCard *)card;
- (void)cardSwipedAway:(SXCard *)card;
- (void)cardHeld:(SXCard *)card;
@end

// One app: its preview, icon and name.
@interface SXCard : UIView
@property (nonatomic, readonly) NSString *identifier;
@property (nonatomic, readonly) UIPanGestureRecognizer *pan;
@property (nonatomic, weak) id<SXCardDelegate> delegate;
@property (nonatomic) BOOL previewLoaded;
- (id)initWithIdentifier:(NSString *)identifier;
- (void)loadPreview;
- (void)putBack; // after a swipe that didn't quit the app
@end
