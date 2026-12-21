#import "SXStrip.h"
#import <QuartzCore/QuartzCore.h>
#import "SXStyle.h"
#import "SXSystem.h"

enum { PageCount = 3 };
typedef enum { GlyphPrevious, GlyphPlay, GlyphPause, GlyphNext } Glyph;

static void addTriangle(UIBezierPath *path, CGFloat fromX, CGFloat toX) {
	[path moveToPoint:CGPointMake(fromX, 4)];
	[path addLineToPoint:CGPointMake(toX, 12)];
	[path addLineToPoint:CGPointMake(fromX, 20)];
	[path closePath];
}

static UIImage *glyphImage(Glyph glyph) {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(24, 24), NO, 0);
	UIBezierPath *path = [UIBezierPath bezierPath];
	switch (glyph) {
		case GlyphPrevious: addTriangle(path, 12, 2); addTriangle(path, 22, 12); break;
		case GlyphNext: addTriangle(path, 2, 12); addTriangle(path, 12, 22); break;
		case GlyphPlay: addTriangle(path, 5, 20); break;
		case GlyphPause:
			[path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(5, 4, 5, 16)]];
			[path appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(14, 4, 5, 16)]];
			break;
	}
	[SXTextColor setFill];
	[path fill];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

// Lets a swipe that starts on a button change page, but never one that starts on a slider.
@interface SXPager : UIScrollView
@end

@implementation SXPager
- (BOOL)touchesShouldCancelInContentView:(UIView *)view {
	return ![view isKindOfClass:[UISlider class]];
}
@end

@interface SXStrip () <UIScrollViewDelegate>
@end

@implementation SXStrip {
	SXPager *_pager;
	UIPageControl *_dots;
	NSMutableArray *_toggles;
	NSMutableArray *_lamps;
	UILabel *_song;
	UILabel *_artist;
	UIButton *_nowPlaying;
	UIButton *_previous;
	UIButton *_play;
	UIButton *_next;
	UILabel *_brightnessLabel;
	UILabel *_volumeLabel;
	UISlider *_brightness;
	UISlider *_volume;
}

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		_pager = [[SXPager alloc] init];
		_pager.pagingEnabled = YES;
		_pager.showsHorizontalScrollIndicator = NO;
		_pager.delaysContentTouches = NO;
		_pager.scrollsToTop = NO;
		_pager.delegate = self;
		[self addSubview:_pager];

		_dots = [[UIPageControl alloc] init];
		_dots.numberOfPages = PageCount;
		_dots.userInteractionEnabled = NO;
		_dots.currentPageIndicatorTintColor = SXAccentColor;
		_dots.pageIndicatorTintColor = SXPanelColor;
		[self addSubview:_dots];

		[self addToggles];
		[self addMedia];
		[self addSliders];
	}
	return self;
}

- (void)addToggles {
	_toggles = [NSMutableArray array];
	_lamps = [NSMutableArray array];
	for (int i = 0; i < SXToggleCount; i++) {
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		button.tag = i;
		button.backgroundColor = SXPanelColor;
		button.layer.cornerRadius = 6;
		button.titleLabel.font = [UIFont boldSystemFontOfSize:11];
		button.titleLabel.adjustsFontSizeToFitWidth = YES;
		button.titleEdgeInsets = UIEdgeInsetsMake(10, 3, 0, 3);
		[button setTitle:SXToggleName(i) forState:UIControlStateNormal];
		[button addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventTouchUpInside];

		UIView *lamp = [[UIView alloc] init];
		lamp.userInteractionEnabled = NO;
		lamp.layer.cornerRadius = 2;
		[button addSubview:lamp];

		[_pager addSubview:button];
		[_toggles addObject:button];
		[_lamps addObject:lamp];
	}
}

- (UIButton *)mediaButton:(Glyph)glyph label:(NSString *)label action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	[button setImage:glyphImage(glyph) forState:UIControlStateNormal];
	button.accessibilityLabel = label;
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[_pager addSubview:button];
	return button;
}

- (void)addMedia {
	_song = SXLabel([UIFont boldSystemFontOfSize:13], SXTextColor);
	_artist = SXLabel([UIFont systemFontOfSize:11], SXDimTextColor);
	[_pager addSubview:_song];
	[_pager addSubview:_artist];

	_nowPlaying = [UIButton buttonWithType:UIButtonTypeCustom]; // over the labels
	_nowPlaying.accessibilityLabel = @"Open the playing app";
	[_nowPlaying addTarget:self action:@selector(openNowPlaying) forControlEvents:UIControlEventTouchUpInside];
	[_pager addSubview:_nowPlaying];

	_previous = [self mediaButton:GlyphPrevious label:@"Previous" action:@selector(previousTrack)];
	_play = [self mediaButton:GlyphPlay label:@"Play" action:@selector(playPause)];
	_next = [self mediaButton:GlyphNext label:@"Next" action:@selector(nextTrack)];
}

- (UISlider *)slider:(NSString *)label action:(SEL)action {
	UISlider *slider = [[UISlider alloc] init];
	slider.minimumTrackTintColor = SXAccentColor;
	slider.accessibilityLabel = label;
	[slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
	[_pager addSubview:slider];
	return slider;
}

- (void)addSliders {
	_brightnessLabel = SXLabel([UIFont boldSystemFontOfSize:10], SXDimTextColor);
	_brightnessLabel.text = @"Brightness";
	_volumeLabel = SXLabel([UIFont boldSystemFontOfSize:10], SXDimTextColor);
	_volumeLabel.text = @"Volume";
	[_pager addSubview:_brightnessLabel];
	[_pager addSubview:_volumeLabel];
	_brightness = [self slider:@"Brightness" action:@selector(brightnessChanged)];
	_volume = [self slider:@"Volume" action:@selector(volumeChanged)];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, height = self.bounds.size.height - 12, margin = 10;

	NSInteger page = _dots.currentPage; // stay on the same page when the device turns
	if (_pager.bounds.size.width != width) {
		_pager.frame = CGRectMake(0, 0, width, height);
		_pager.contentSize = CGSizeMake(width * PageCount, height);
		_pager.contentOffset = CGPointMake(width * page, 0);
	}
	_dots.frame = CGRectMake(0, height, width, 12);

	CGFloat gap = 6, toggleWidth = (width - 2 * margin - gap * (SXToggleCount - 1)) / SXToggleCount;
	for (int i = 0; i < SXToggleCount; i++) {
		[_toggles[i] setFrame:CGRectMake(margin + i * (toggleWidth + gap), 0, toggleWidth, height)];
		[_lamps[i] setFrame:CGRectMake((toggleWidth - 18) / 2, 8, 18, 4)];
	}

	CGFloat x = width + margin, buttonsX = 2 * width - margin - 3 * 44;
	_song.frame = CGRectMake(x, 3, buttonsX - x - 8, 18);
	_artist.frame = CGRectMake(x, 21, buttonsX - x - 8, 15);
	_nowPlaying.frame = CGRectMake(x, 0, buttonsX - x - 8, height);
	_previous.frame = CGRectMake(buttonsX, 0, 44, height);
	_play.frame = CGRectMake(buttonsX + 44, 0, 44, height);
	_next.frame = CGRectMake(buttonsX + 88, 0, 44, height);

	CGFloat half = (width - 3 * margin) / 2;
	x = 2 * width + margin;
	_brightnessLabel.frame = CGRectMake(x + 2, 0, half, 13);
	_brightness.frame = CGRectMake(x, 14, half, 23);
	_volumeLabel.frame = CGRectMake(x + half + margin + 2, 0, half, 13);
	_volume.frame = CGRectMake(x + half + margin, 14, half, 23);
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
	_dots.currentPage = lroundf(_pager.contentOffset.x / MAX(1, _pager.bounds.size.width));
}

- (void)refresh {
	for (int i = 0; i < SXToggleCount; i++) [self showToggle:i on:SXToggleIsOn(i)];

	NSString *song = SXNowPlayingTitle();
	_song.text = song.length ? song : @"Nothing playing";
	_artist.text = SXNowPlayingArtist();
	BOOL playing = SXIsPlaying();
	[_play setImage:glyphImage(playing ? GlyphPause : GlyphPlay) forState:UIControlStateNormal];
	_play.accessibilityLabel = playing ? @"Pause" : @"Play";

	if (!_brightness.tracking) _brightness.value = SXBrightness();
	if (!_volume.tracking) _volume.value = SXVolume();
}

- (void)showToggle:(int)index on:(BOOL)on {
	UIButton *button = _toggles[index];
	button.selected = on;
	button.accessibilityValue = on ? @"On" : @"Off";
	[button setTitleColor:on ? SXTextColor : SXDimTextColor forState:UIControlStateNormal];
	[button setTitleColor:SXTextColor forState:UIControlStateSelected];
	[_lamps[index] setBackgroundColor:on ? SXAccentColor : SXTrayColor];
}

- (void)toggled:(UIButton *)button {
	BOOL on = !button.selected;
	SXSetToggle((SXToggle)button.tag, on);
	[self showToggle:(int)button.tag on:on];
	// Radios take a moment. Then show what really happened.
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refresh) object:nil];
	[self performSelector:@selector(refresh) withObject:nil afterDelay:1.5];
}

- (void)openNowPlaying {
	NSString *identifier = SXNowPlayingApp();
	if (identifier) SXOpenApp(identifier);
}

- (void)previousTrack { SXChangeTrack(-1); }
- (void)playPause { SXPlayPause(); }
- (void)nextTrack { SXChangeTrack(1); }
- (void)brightnessChanged { SXSetBrightness(_brightness.value); }
- (void)volumeChanged { SXSetVolume(_volume.value); }

@end
