#import <UIKit/UIKit.h>

// Shows an alert each time SpringBoard starts, to prove the tweak loaded.
%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
	%orig;

	NSString *version = [[UIDevice currentDevice] systemVersion];
	NSLog(@"[HelloSix] loaded on iOS %@", version);

	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"HelloSix"
	                                                message:[NSString stringWithFormat:@"Running on iOS %@", version]
	                                               delegate:nil
	                                      cancelButtonTitle:@"OK"
	                                      otherButtonTitles:nil];
	[alert show];
}

%end
