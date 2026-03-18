//
//  ViewController.m
//  slug-renderer-objc
//
//  Created by Stanislav Romanov on 18.03.2026.
//

#import "ViewController.h"
#import "SlugMetalRenderView.h"

@interface ViewController ()
@property (nonatomic, strong) SlugMetalRenderView *renderView;
@property (nonatomic, strong) NSPopUpButton *fontPopupButton;
@end

@implementation ViewController

- (void)viewDidLoad {
    [super viewDidLoad];

    self.renderView = [[SlugMetalRenderView alloc] initWithFrame:self.view.bounds];
    self.renderView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.renderView];

    NSTextField *fontLabel = [NSTextField labelWithString:@"Font"];
    fontLabel.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightMedium];

    self.fontPopupButton = [[NSPopUpButton alloc] initWithFrame:NSZeroRect pullsDown:NO];
    self.fontPopupButton.translatesAutoresizingMaskIntoConstraints = NO;
    NSArray<NSString *> *fontNames = [[[NSFontManager sharedFontManager] availableFonts]
                                      sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [self.fontPopupButton addItemsWithTitles:fontNames];
    [self.fontPopupButton selectItemWithTitle:self.renderView.renderFontName];
    self.fontPopupButton.target = self;
    self.fontPopupButton.action = @selector(fontPopupChanged:);

    NSStackView *controls = [[NSStackView alloc] init];
    controls.translatesAutoresizingMaskIntoConstraints = NO;
    controls.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    controls.alignment = NSLayoutAttributeCenterY;
    controls.spacing = 10.0;
    [controls addArrangedSubview:fontLabel];
    [controls addArrangedSubview:self.fontPopupButton];
    [self.view addSubview:controls];

    [self.fontPopupButton.widthAnchor constraintGreaterThanOrEqualToConstant:260.0].active = YES;

    [NSLayoutConstraint activateConstraints:@[
        [controls.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16.0],
        [controls.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:12.0],

        [self.renderView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.renderView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.renderView.topAnchor constraintEqualToAnchor:controls.bottomAnchor constant:12.0],
        [self.renderView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)fontPopupChanged:(NSPopUpButton *)sender {
    NSString *selectedFont = sender.selectedItem.title;
    if (selectedFont.length == 0) {
        return;
    }
    self.renderView.renderFontName = selectedFont;
}

@end
