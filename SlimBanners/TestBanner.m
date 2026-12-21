// Does what SpringBoard's own -showTestBanner does, with the user's text. The banner takes the same
// path as a real one, but never reaches Notification Center.
#import "TestBanner.h"
#import <objc/runtime.h>

@interface BBAction : NSObject
+ (instancetype)actionWithLaunchBundleID:(NSString *)bundleID callblock:(id)block;
@end

@interface BBBulletinRequest : NSObject
@property (nonatomic, copy) NSString *bulletinID, *sectionID, *title, *message;
@property (nonatomic, copy) BBAction *defaultAction;
@end

@interface SBBulletinBannerController : NSObject
+ (instancetype)sharedInstance;
- (void)observer:(id)observer addBulletin:(BBBulletinRequest *)bulletin forFeed:(NSUInteger)feed;
@end

static NSString *TextOr(id saved, NSString *sample) {
	if (![saved isKindOfClass:[NSString class]]) return sample;
	NSString *visible = [saved stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	return visible.length ? saved : sample;
}

void SlimShowTestBanner(NSDictionary *saved) {
	NSString *section = @"com.apple.Preferences";  // the banner gets this app's icon, and opens it
	BBBulletinRequest *bulletin = [[objc_getClass("BBBulletinRequest") alloc] init];
	CFUUIDRef uuid = CFUUIDCreate(NULL);
	bulletin.bulletinID = CFBridgingRelease(CFUUIDCreateString(NULL, uuid));  // a repeated ID replaces the last banner
	CFRelease(uuid);
	bulletin.sectionID = section;
	bulletin.title = TextOr(saved[@"testTitle"], @"Test Notification");
	bulletin.message = TextOr(saved[@"testMessage"], @"This is how a banner looks.");
	bulletin.defaultAction = [objc_getClass("BBAction") actionWithLaunchBundleID:section callblock:nil];
	[[objc_getClass("SBBulletinBannerController") sharedInstance] observer:nil addBulletin:bulletin forFeed:2];  // 2 is banners
}
