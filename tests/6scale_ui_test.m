// Runs 6Scale's Settings screens on this Mac, with stand-ins for the Settings app and the daemon.
// Built and run by test_6scale_ui.py. Give it a folder to save pictures there.
#import <CoreImage/CoreImage.h>
#import <UIKit/UIKit.h>
#import "../6Scale/prefs/Daemon.h"
#import "../6Scale/prefs/Headers.h"

static int failures = 0;
#define CHECK(condition) \
	do { if (!(condition)) { failures++; fprintf(stderr, "line %d: %s\n", __LINE__, #condition); } } while (0)

static NSDictionary *status;
static NSMutableArray *requests;
void SSAsk(NSDictionary *request, void (^reply)(NSDictionary *)) {
	[requests addObject:request];
	if (reply) reply(status);
}

@implementation SixScaleTestAlert
- (id)initWithTitle:(NSString *)t message:(NSString *)m delegate:(id)d cancelButtonTitle:(NSString *)c otherButtonTitles:(NSString *)o, ... { return [super init]; }
- (void)show {}
@end
@implementation SixScaleTestSheet
- (id)initWithTitle:(NSString *)t delegate:(id)d cancelButtonTitle:(NSString *)c destructiveButtonTitle:(NSString *)x otherButtonTitles:(NSString *)o, ... { return [super init]; }
- (void)showInView:(UIView *)view {}
@end

// ---- The parts of the Settings app that the screens use

@implementation PSSpecifier { NSMutableDictionary *_all; }
- (id)propertyForKey:(NSString *)key { return _all[key]; }
- (void)setProperty:(id)value forKey:(NSString *)key { if (!_all) _all = [NSMutableDictionary dictionary]; _all[key] = value; }
- (NSString *)identifier { return _all[@"id"]; }
@end

@implementation PSViewController
@end

static NSString *plist;
@implementation PSListController
- (NSMutableArray *)loadSpecifiersFromPlistName:(NSString *)name target:(PSListController *)target {
	NSMutableArray *list = [NSMutableArray array];
	for (NSDictionary *item in [NSDictionary dictionaryWithContentsOfFile:plist][@"items"]) {
		PSSpecifier *s = [PSSpecifier new];
		for (NSString *key in item) [s setProperty:item[key] forKey:key];
		for (NSString *key in @[@"get", @"set", @"action"]) if (item[key]) CHECK([target respondsToSelector:NSSelectorFromString(item[key])]);
		if (item[@"detail"]) CHECK(NSClassFromString(item[@"detail"]));
		[list addObject:s];
	}
	return list;
}
- (void)reloadSpecifiers { _specifiers = nil; [self specifiers]; }
@end

// ---- The tests

static NSDictionary *Machine(NSString *name, NSString *ip, NSString *os, BOOL online, NSString *path) {
	return @{@"name": name, @"full_name": [name stringByAppendingString:@".example.ts.net"], @"ip": ip, @"os": os, @"online": @(online), @"path": path};
}

static UIViewController *Show(NSString *class, NSString *picture, const char *folder) {
	UIViewController *screen = [NSClassFromString(class) new];
	screen.view.frame = CGRectMake(0, 0, 320, 480);
	[screen viewWillAppear:NO];
	[screen.view setNeedsLayout];
	[screen.view layoutIfNeeded];
	[screen viewWillLayoutSubviews];
	if (folder) {
		UIGraphicsBeginImageContextWithOptions(CGSizeMake(320, 480), YES, 2);
		[screen.view.layer renderInContext:UIGraphicsGetCurrentContext()];
		[UIImagePNGRepresentation(UIGraphicsGetImageFromCurrentImageContext()) writeToFile:[NSString stringWithFormat:@"%s/%@.png", folder, picture] atomically:YES];
		UIGraphicsEndImageContext();
	}
	[screen viewWillDisappear:NO];
	return screen;
}

static NSArray *Labels(PSListController *root) {
	NSMutableArray *labels = [NSMutableArray array];
	for (PSSpecifier *s in [root specifiers]) if ([s propertyForKey:@"label"]) [labels addObject:[s propertyForKey:@"label"]];
	return labels;
}
static NSString *Footer(PSListController *root) { return [[root specifiers][0] propertyForKey:@"footerText"]; }

int main(int argc, char **argv) {
	@autoreleasepool {
		const char *folder = argc > 2 ? argv[2] : NULL;
		plist = @(argv[1]);
		requests = [NSMutableArray array];

		// The code must scan, at both the usual length and a long one.
		for (NSString *url in @[@"https://login.tailscale.com/a/1a2b3c4d5e6f7", [@"https://headscale.example.com/register/" stringByPaddingToLength:180 withString:@"a1B2" startingAtIndex:0]]) {
			status = @{@"state": @"login", @"auth_url": url};
			UIViewController *login = Show(@"SSLoginController", url.length < 100 ? @"login" : @"login-long", folder);
			UIImage *code = [[login valueForKey:@"code"] image];
			CHECK(code != nil);
			if (!code) continue;
			CIDetector *detector = [CIDetector detectorOfType:CIDetectorTypeQRCode context:nil options:@{CIDetectorAccuracy: CIDetectorAccuracyHigh}];
			NSArray *found = [detector featuresInImage:[CIImage imageWithCGImage:code.CGImage]];
			CHECK(found.count == 1 && [[found[0] messageString] isEqual:url]);
			[login performSelector:@selector(copyAddress)];
		}

		// Machines: online ones first, then by name.
		status = @{@"state": @"on", @"peers": @[
			Machine(@"zebra", @"100.64.0.3", @"linux", YES, @"direct 192.168.1.4:41641"), Machine(@"attic", @"100.64.0.4", @"windows", NO, @""),
			Machine(@"Mac-mini", @"100.64.0.2", @"macOS", YES, @"relay ord")]};
		UIViewController *machines = Show(@"SSMachinesController", @"machines", folder);
		CHECK([[[machines valueForKey:@"machines"] valueForKey:@"name"] isEqual:(@[@"Mac-mini", @"zebra", @"attic"])]);

		// The main screen, in each state.
		PSListController *root = [NSClassFromString(@"SSRootListController") new];
		CHECK([Footer(root) isEqual:@" "]);
		status = nil;
		[root performSelector:@selector(refresh)];
		CHECK([Footer(root) hasPrefix:@"The 6Scale service isn't running"] && Labels(root).count == 0);
		status = @{@"state": @"off", @"wanted": @NO, @"dns": @YES};
		[root performSelector:@selector(refresh)];
		CHECK([Labels(root) isEqual:(@[@"6Scale", @"MagicDNS", @"Block Incoming"])]);
		status = @{@"state": @"login", @"wanted": @YES, @"dns": @YES, @"auth_url": @"https://login.tailscale.com/a/1"};
		[root performSelector:@selector(refresh)];
		CHECK([Labels(root) isEqual:(@[@"6Scale", @"Log In", @"MagicDNS", @"Block Incoming"])]);
		status = @{@"state": @"on", @"wanted": @YES, @"dns": @YES, @"magic_dns": @YES, @"logged_in": @YES, @"relay_up": @YES, @"user": @"someone",
			@"ip": @"100.64.0.1", @"name": @"phone", @"peers": @[Machine(@"mac", @"100.64.0.2", @"macOS", YES, @"")]};
		[root performSelector:@selector(refresh)];
		CHECK([Labels(root) isEqual:(@[@"6Scale", @"Name", @"Address", @"Machines", @"MagicDNS", @"Block Incoming", @"Log Out"])]);
		CHECK([Footer(root) isEqual:@"Connected as someone."]);
		status = @{@"state": @"starting", @"wanted": @YES, @"error": @"No internet connection."};
		[root performSelector:@selector(refresh)];
		CHECK([Footer(root) isEqual:@"No internet connection."]);

		// The main switch is called "wanted" in the status and "on" in a request.
		PSSpecifier *s = [PSSpecifier new];
		[s setProperty:@"wanted" forKey:@"key"];
		[requests removeAllObjects];
		[root performSelector:@selector(changeSetting:specifier:) withObject:@NO withObject:s];
		CHECK([requests[0] isEqual:(@{@"cmd": @"set", @"on": @NO})]);
		status = nil;                                       // switching must not crash if the daemon went away
		[root performSelector:@selector(refresh)];
		[root performSelector:@selector(changeSetting:specifier:) withObject:@YES withObject:s];
	}
	return failures != 0;
}
