//
//  ViewController.m
//  slug-renderer-objc
//
//  Created by Stanislav Romanov on 18.03.2026.
//

#import "ViewController.h"
#import "SlugMetalRenderView.h"

@implementation ViewController

- (void)viewDidLoad {
    [super viewDidLoad];

    SlugMetalRenderView *renderView = [[SlugMetalRenderView alloc] initWithFrame:self.view.bounds];
    renderView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:renderView];

    [NSLayoutConstraint activateConstraints:@[
        [renderView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [renderView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [renderView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [renderView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

@end
