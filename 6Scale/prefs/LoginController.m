#import "Headers.h"
#include "../vendor/qrcodegen/qrcodegen.h"
#import "Daemon.h"

// Tailscale's login page needs a newer browser than iOS 6 has, so this shows a code for another device to scan.
@interface SSLoginController : PSViewController
@end

static UIImage *CodeImage(NSString *text, CGFloat side) {
	uint8_t code[qrcodegen_BUFFER_LEN_MAX], temp[qrcodegen_BUFFER_LEN_MAX];
	if (!qrcodegen_encodeText(text.UTF8String, temp, code, qrcodegen_Ecc_LOW, qrcodegen_VERSION_MIN, qrcodegen_VERSION_MAX, qrcodegen_Mask_AUTO, true)) return nil;
	int n = qrcodegen_getSize(code);
	CGFloat scale = [UIScreen mainScreen].scale, dot = floor(side * scale / (n + 8)) / scale;   // whole pixels, with the quiet border
	CGFloat edge = floor((side - dot * n) / 2 * scale) / scale;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 0);
	[[UIColor whiteColor] setFill];
	UIRectFill(CGRectMake(0, 0, side, side));
	[[UIColor blackColor] setFill];
	for (int y = 0; y < n; y++) for (int x = 0; x < n; x++)
		if (qrcodegen_getModule(code, x, y)) UIRectFill(CGRectMake(edge + x * dot, edge + y * dot, dot, dot));
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@implementation SSLoginController {
	UIImageView *_code;
	UILabel *_help, *_address;
	UIButton *_copy;
	NSString *_url;
	NSTimer *_timer;
}

- (UILabel *)label:(CGFloat)size {
	UILabel *l = [[UILabel alloc] initWithFrame:CGRectZero];
	l.backgroundColor = [UIColor clearColor];
	l.textColor = [UIColor colorWithRed:0.3 green:0.34 blue:0.42 alpha:1];
	l.shadowColor = [UIColor colorWithWhite:1 alpha:0.8];
	l.shadowOffset = CGSizeMake(0, 1);
	l.font = [UIFont systemFontOfSize:size];
	l.textAlignment = NSTextAlignmentCenter;
	l.numberOfLines = 0;
	[self.view addSubview:l];
	return l;
}

- (void)loadView {
	UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame];
	scroll.backgroundColor = [UIColor groupTableViewBackgroundColor];
	self.view = scroll;
	self.title = @"Log In";
	_help = [self label:15];
	_help.text = @"Scan this with another phone, or open the address below on a computer. Then log in to Tailscale.";
	_code = [[UIImageView alloc] initWithFrame:CGRectZero];
	[self.view addSubview:_code];
	_address = [self label:13];
	_copy = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	[_copy setTitle:@"Copy Address" forState:UIControlStateNormal];
	[_copy addTarget:self action:@selector(copyAddress) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:_copy];
}

- (void)viewWillLayoutSubviews {
	[super viewWillLayoutSubviews];
	CGFloat w = self.view.bounds.size.width, side = 220, y = 16;
	CGSize fit = [_help sizeThatFits:CGSizeMake(w - 40, 200)];
	_help.frame = CGRectMake(20, y, w - 40, fit.height);
	y += fit.height + 16;
	_code.frame = CGRectMake(floor((w - side) / 2), y, side, side);
	y += side + 14;
	fit = [_address sizeThatFits:CGSizeMake(w - 40, 200)];
	_address.frame = CGRectMake(20, y, w - 40, fit.height);
	y += fit.height + 14;
	_copy.frame = CGRectMake(20, y, w - 40, 44);
	((UIScrollView *)self.view).contentSize = CGSizeMake(w, y + 60);
}

- (void)copyAddress { if (_url) [UIPasteboard generalPasteboard].string = _url; }

- (void)refresh {
	SSAsk(@{@"cmd": @"status"}, ^(NSDictionary *status) {
		NSString *url = status[@"auth_url"];
		if (status && !url) {     // logged in
			if (_timer && self.navigationController.topViewController == self) [self.navigationController popViewControllerAnimated:YES];
			return;
		}
		if (!url || [url isEqual:_url]) return;
		_url = url;
		_address.text = url;
		_code.image = CodeImage(url, 220);
		[self.view setNeedsLayout];
	});
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refresh];
	_timer = [NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[_timer invalidate];
	_timer = nil;
}

@end
