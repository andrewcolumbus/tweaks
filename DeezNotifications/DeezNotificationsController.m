// The Notification Center widget. SpringBoard creates it from /System/Library/WeeAppPlugins.
#import <BulletinBoard/BBWeeAppController.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import "DNCore.h"
#import "DNFolders.h"
#import "DNGlyphs.h"
#import "DNSystem.h"
#import "DNTileView.h"

static const CGFloat kTileHeight = 54, kPagerHeight = 12, kSliderHeight = 34;

@interface DNPanelView : UIView <UIScrollViewDelegate>
- (void)reload;
- (void)refresh;
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation DNPanelView {
	UIImageView *_background;
	UIScrollView *_scroller;
	UIPageControl *_pager;
	UISlider *_slider;
	NSArray *_tiles;
}

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		// The sunken panel behind iOS 6's own Tap to Tweet and Tap to Post buttons.
		UIImage *panel = DNSystemImage(DN_SHARE_WIDGET, @"Background");
		CGFloat x = floorf((panel.size.width - 1) / 2), y = floorf((panel.size.height - 1) / 2);
		_background = [[UIImageView alloc] initWithImage:[panel resizableImageWithCapInsets:UIEdgeInsetsMake(y, x, y, x)]];
		if (!panel) {
			_background.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
			_background.layer.cornerRadius = 6;
		}
		[self addSubview:_background];

		_scroller = [[UIScrollView alloc] init];
		_scroller.pagingEnabled = YES;
		_scroller.showsHorizontalScrollIndicator = NO;
		_scroller.scrollsToTop = NO;
		_scroller.delegate = self;
		[self addSubview:_scroller];

		_pager = [[UIPageControl alloc] init];
		_pager.userInteractionEnabled = NO;
		_pager.hidesForSinglePage = YES;
		[self addSubview:_pager];
	}
	return self;
}

- (void)reload {
	NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:DN_PREFERENCES_PATH];
	NSArray *wanted = DNVisibleTileIDs(saved[@"order"], saved[@"hidden"], DNSupportedTileIDs());
	if (![[_tiles valueForKey:@"tileID"] isEqual:wanted]) {
		[_tiles makeObjectsPerformSelector:@selector(removeFromSuperview)];
		NSMutableArray *tiles = [NSMutableArray array];
		for (NSString *tileID in wanted) {
			DNTileView *tile = [[DNTileView alloc] initWithTileID:tileID];
			tile.onLongPress = ^{ DNOpenSettings(DNSettingsURL(tileID)); };
			[_scroller addSubview:tile];
			[tiles addObject:tile];
		}
		_tiles = tiles;
	}

	id showSlider = saved[@"brightness"];
	BOOL slider = ![showSlider isKindOfClass:[NSNumber class]] || [showSlider boolValue];
	if (slider && !_slider) {
		_slider = [[UISlider alloc] init];
		_slider.accessibilityLabel = @"Brightness";
		[self styleSlider];
		[_slider addTarget:self action:@selector(brightnessChanged) forControlEvents:UIControlEventValueChanged];
		[self addSubview:_slider];
	} else if (!slider) {
		[_slider removeFromSuperview];
		_slider = nil;
	}
	[self refresh];
	[self setNeedsLayout];
}

// The metal knob and groove from the volume slider in the app switcher.
- (void)styleSlider {
	UIImage *knob = DNSystemImage(DN_SPRINGBOARD, @"SwitcherSliderThumb");
	UIImage *left = DNSystemImage(DN_SPRINGBOARD, @"SwitcherSliderTrackMin");
	UIImage *right = DNSystemImage(DN_SPRINGBOARD, @"SwitcherSliderTrackMax");
	if (knob && left && right) {
		[_slider setThumbImage:knob forState:UIControlStateNormal];
		[_slider setMinimumTrackImage:[left stretchableImageWithLeftCapWidth:5 topCapHeight:0] forState:UIControlStateNormal];
		[_slider setMaximumTrackImage:[right stretchableImageWithLeftCapWidth:5 topCapHeight:0] forState:UIControlStateNormal];
	}
	UIColor *grey = [UIColor colorWithWhite:0.65 alpha:1];
	_slider.minimumValueImage = DNSystemTemplate(DN_SETTINGS, @"LessBright", grey);
	_slider.maximumValueImage = DNSystemTemplate(DN_SETTINGS, @"MoreBright", grey);
}

- (void)refresh {
	[_tiles makeObjectsPerformSelector:@selector(refresh)];
	if (!_slider.tracking) _slider.value = DNBrightness();
}

- (void)brightnessChanged {
	DNSetBrightness(_slider.value);
}

- (CGFloat)heightForWidth:(CGFloat)width {
	CGFloat height = _slider ? kSliderHeight : 0;
	if (_tiles.count) height += kTileHeight;
	if (DNLayoutMake(_tiles.count, width).pages > 1) height += kPagerHeight;
	return MAX(height, 1);
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, y = _tiles.count ? kTileHeight : 0;
	_background.frame = CGRectInset(self.bounds, 2, 0);

	DNLayout layout = DNLayoutMake(_tiles.count, width);
	NSInteger page = MIN(_pager.currentPage, (NSInteger)layout.pages - 1);
	_scroller.frame = CGRectMake(0, 0, width, y);
	_scroller.contentSize = CGSizeMake(width * layout.pages, y);
	[_tiles enumerateObjectsUsingBlock:^(DNTileView *tile, NSUInteger i, BOOL *stop) {
		tile.frame = DNTileFrame(layout, i, width, kTileHeight);
		tile.showsDivider = (i + 1) % layout.columns != 0 && i + 1 < _tiles.count;
		[tile setNeedsDisplay];
	}];
	_pager.numberOfPages = layout.pages;
	_pager.currentPage = page;
	if (!_scroller.dragging && !_scroller.decelerating) _scroller.contentOffset = CGPointMake(page * width, 0);
	if (layout.pages > 1) {
		_pager.frame = CGRectMake(0, y - 2, width, kPagerHeight);
		y += kPagerHeight;
	}
	_slider.frame = CGRectMake(14, y + (kSliderHeight - 28) / 2 - 1, width - 28, 28);
}

- (void)scrollViewDidScroll:(UIScrollView *)scroller {
	// Ignore the movement that layout causes, so rotating doesn't lose the page.
	if (!scroller.dragging && !scroller.decelerating) return;
	CGFloat width = scroller.bounds.size.width;
	if (width > 0) _pager.currentPage = (NSInteger)roundf(scroller.contentOffset.x / width);
}

@end

@protocol DNWidgetHost <NSObject>
- (void)weeAppWantsSizeUpdate:(id)widget;
@end

@interface DeezNotificationsController : NSObject <BBWeeAppController>
@end

@implementation DeezNotificationsController {
	DNPanelView *_panel;
	NSTimer *_timer;
	__weak id _host;
	float _reportedHeight;
}

- (id)host { return _host; }
- (void)setHost:(id)host { _host = host; }

- (UIView *)view {
	if (!_panel) {
		_panel = [[DNPanelView alloc] initWithFrame:CGRectMake(0, 0, 320, kTileHeight)];
		[_panel reload];
	}
	return _panel;
}

- (void)loadPlaceholderView { [self view]; }
- (void)loadFullView { [self view]; }

- (void)unloadView {
	[self stopTimer];
	[_panel removeFromSuperview];
	_panel = nil;
}

- (float)viewHeight {
	UIView *view = [self view];
	return _reportedHeight = [_panel heightForWidth:view.bounds.size.width];
}

- (void)viewWillAppear {
	[self view];
	[_panel reload]; // picks up changes made in Settings
	float old = _reportedHeight;
	if (old > 0 && [self viewHeight] != old && [_host respondsToSelector:@selector(weeAppWantsSizeUpdate:)]) {
		[(id<DNWidgetHost>)_host weeAppWantsSizeUpdate:self];
	}
}

// Settings can change elsewhere while the panel is open, so keep the tiles honest.
- (void)viewDidAppear {
	[self stopTimer];
	_timer = [NSTimer timerWithTimeInterval:1 target:self selector:@selector(tick) userInfo:nil repeats:YES];
	[[NSRunLoop mainRunLoop] addTimer:_timer forMode:NSRunLoopCommonModes];
}

- (void)viewDidDisappear { [self stopTimer]; }
- (void)tick { [_panel refresh]; }

- (void)stopTimer {
	[_timer invalidate];
	_timer = nil;
}

@end
