#import "SXPages.h"
#import <QuartzCore/QuartzCore.h>
#import "SXGlyphs.h"
#import "SXMaterials.h"
#import "SXSystem.h"

// Only the knob takes touches, so a swipe across the rest of the slider changes page.
@interface SXSlider : UISlider
@end

@implementation SXSlider
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
	CGRect knob = [self thumbRectForBounds:self.bounds trackRect:[self trackRectForBounds:self.bounds] value:self.value];
	return CGRectContainsPoint(CGRectInset(knob, -12, -12), point);
}
@end

@implementation SXPage

- (void)refresh {
}

- (UISlider *)addSlider:(NSString *)name action:(SEL)action {
	UISlider *slider = [[SXSlider alloc] init];
	[slider setThumbImage:SXSteelKnob() forState:UIControlStateNormal];
	[slider setThumbImage:SXSteelKnob() forState:UIControlStateHighlighted];
	[slider setMinimumTrackImage:SXSliderTrack(YES) forState:UIControlStateNormal];
	[slider setMaximumTrackImage:SXSliderTrack(NO) forState:UIControlStateNormal];
	slider.accessibilityLabel = name;
	[slider addTarget:self action:action forControlEvents:UIControlEventValueChanged];
	[self addSubview:slider];
	return slider;
}

@end

@implementation SXTogglesPage {
	NSMutableArray *_switches;
	NSMutableArray *_names;
	UILabel *_brightnessName;
	UISlider *_brightness;
}

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		_switches = [NSMutableArray array];
		_names = [NSMutableArray array];
		for (int i = 0; i < SXToggleCount; i++) {
			UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
			button.tag = i;
			UIImage *glyph = SXToggleGlyph(i);
			button.accessibilityLabel = SXToggleName(i);
			[button setImage:SXGlassSwitch(glyph, NO) forState:UIControlStateNormal];
			[button setImage:SXGlassSwitch(glyph, YES) forState:UIControlStateSelected];
			[button addTarget:self action:@selector(toggled:) forControlEvents:UIControlEventTouchUpInside];
			[self addSubview:button];
			[_switches addObject:button];

			UILabel *name = SXEngravedLabel(11, YES);
			name.text = SXToggleName(i);
			name.textAlignment = NSTextAlignmentCenter;
			name.adjustsFontSizeToFitWidth = YES;
			[self addSubview:name];
			[_names addObject:name];
		}
		_brightnessName = SXEngravedLabel(11, NO);
		_brightnessName.text = @"Brightness";
		[self addSubview:_brightnessName];
		_brightness = [self addSlider:@"Brightness" action:@selector(brightnessChanged)];
	}
	return self;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, margin = 14;
	// Switch 64, name 16, brightness 14 and 34. The rest is shared out between them.
	CGFloat gap = floorf((self.bounds.size.height - 128) / 3), y = gap;
	CGFloat column = (width - 2 * margin) / SXToggleCount;
	for (int i = 0; i < SXToggleCount; i++) {
		CGFloat x = margin + i * column;
		[_switches[i] setFrame:CGRectMake(floorf(x + (column - 62) / 2), y, 62, 64)];
		[_names[i] setFrame:CGRectMake(x + 1, y + 64, column - 2, 16)];
	}
	y += 80 + gap;
	_brightnessName.frame = CGRectMake(margin + 6, y, width - 2 * margin, 14);
	_brightness.frame = CGRectMake(margin, y + 14, width - 2 * margin, 34);
}

- (void)refresh {
	for (UIButton *button in _switches) [self show:button on:SXToggleIsOn((SXToggle)button.tag)];
	if (!_brightness.tracking) _brightness.value = SXBrightness();
}

- (void)show:(UIButton *)button on:(BOOL)on {
	button.selected = on;
	button.accessibilityValue = on ? @"On" : @"Off";
}

- (void)toggled:(UIButton *)button {
	BOOL on = !button.selected;
	SXSetToggle((SXToggle)button.tag, on);
	[self show:button on:on];
	// Radios take a moment. Then show what really happened.
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(refresh) object:nil];
	[self performSelector:@selector(refresh) withObject:nil afterDelay:1.5];
}

- (void)brightnessChanged { SXSetBrightness(_brightness.value); }

@end

@implementation SXMusicPage {
	UIButton *_sleeve; // the framed album art, which opens the player
	UIImageView *_art;
	UIImageView *_gloss;
	UILabel *_song;
	UILabel *_artist;
	UIButton *_previous;
	UIButton *_play;
	UIButton *_next;
	UISlider *_volume;
	UIImage *_record;
}

- (id)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])) {
		_sleeve = [UIButton buttonWithType:UIButtonTypeCustom];
		_sleeve.accessibilityLabel = @"Open the playing app";
		SXFrame(_sleeve.layer, 4);
		[_sleeve addTarget:self action:@selector(openPlayer) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_sleeve];
		_art = [[UIImageView alloc] init];
		_art.contentMode = UIViewContentModeScaleAspectFill;
		_art.clipsToBounds = YES;
		[_sleeve addSubview:_art];
		_gloss = [[UIImageView alloc] init];
		[_sleeve addSubview:_gloss];

		_record = SXRecord(120);
		_song = SXEngravedLabel(15, YES);
		_artist = SXEngravedLabel(12, NO);
		[self addSubview:_song];
		[self addSubview:_artist];

		_previous = [self addButton:@"Previous" action:@selector(previousTrack)];
		_play = [self addButton:@"Play" action:@selector(playPause)];
		_next = [self addButton:@"Next" action:@selector(nextTrack)];
		[self setGlyph:SXGlyphPrevious on:_previous];
		[self setGlyph:SXGlyphNext on:_next];
		_volume = [self addSlider:@"Volume" action:@selector(volumeChanged)];
	}
	return self;
}

- (UIButton *)addButton:(NSString *)name action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.accessibilityLabel = name;
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[self addSubview:button];
	return button;
}

- (void)setGlyph:(SXGlyph)glyph on:(UIButton *)button {
	[button setImage:SXSteelButton(glyph, NO) forState:UIControlStateNormal];
	[button setImage:SXSteelButton(glyph, YES) forState:UIControlStateHighlighted];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat width = self.bounds.size.width, height = self.bounds.size.height, margin = 16;
	CGFloat side = floorf(MIN(height - 2 * margin, width * 0.43));
	_sleeve.frame = CGRectMake(margin, floorf((height - side) / 2), side, side);
	SXSetFrameShadow(_sleeve.layer, 4);
	_art.frame = CGRectInset(_sleeve.bounds, 4, 4);
	_gloss.frame = _art.frame;
	_gloss.image = SXGloss(_art.frame.size);

	CGFloat x = margin + side + 14, column = width - x - 12;
	CGFloat y = floorf((height - 136) / 2); // song 20, artist 16, buttons 48, volume 34 and the gaps
	_song.frame = CGRectMake(x + 2, y, column - 2, 20);
	_artist.frame = CGRectMake(x + 2, y + 20, column - 2, 16);
	CGFloat space = MIN(floorf((column - 3 * 46) / 2), 18);
	CGFloat first = floorf(x + (column - 3 * 46 - 2 * space) / 2);
	_previous.frame = CGRectMake(first, y + 44, 46, 48);
	_play.frame = CGRectMake(first + 46 + space, y + 44, 46, 48);
	_next.frame = CGRectMake(first + 2 * (46 + space), y + 44, 46, 48);
	_volume.frame = CGRectMake(x, y + 102, column, 34);
}

- (void)refresh {
	NSString *song = SXNowPlayingTitle();
	_song.text = song.length ? song : @"Nothing playing";
	_artist.text = SXNowPlayingArtist();
	_art.image = SXNowPlayingArtwork() ?: _record;
	BOOL playing = SXIsPlaying();
	[self setGlyph:playing ? SXGlyphPause : SXGlyphPlay on:_play];
	_play.accessibilityLabel = playing ? @"Pause" : @"Play";
	if (!_volume.tracking) _volume.value = SXVolume();
}

- (void)openPlayer {
	NSString *identifier = SXNowPlayingApp();
	if (identifier) SXOpenApp(identifier);
}

- (void)previousTrack { SXChangeTrack(-1); }
- (void)playPause { SXPlayPause(); }
- (void)nextTrack { SXChangeTrack(1); }
- (void)volumeChanged { SXSetVolume(_volume.value); }

@end
