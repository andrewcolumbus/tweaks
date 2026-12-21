// Theos's Settings headers use a macro that the iOS 6 SDK doesn't have.
#pragma once
#ifndef API_AVAILABLE
#define API_AVAILABLE(...)
#endif
#import <UIKit/UIKit.h>
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <Preferences/PSViewController.h>
