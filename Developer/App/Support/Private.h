// Private AppKit-Schnittstellen für die systemweite Touch Bar (wie Pock/MTMR).
// In P0 auf macOS 27.3 bestätigt. Nicht App-Store-fähig, kann mit macOS-Updates brechen.
#import <AppKit/AppKit.h>

@interface NSTouchBarItem (ClaudeTouchPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item;
+ (void)removeSystemTrayItem:(NSTouchBarItem *)item;
@end

@interface NSTouchBar (ClaudeTouchPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)touchBar placement:(long long)placement systemTrayItemIdentifier:(NSTouchBarItemIdentifier)identifier;
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)touchBar;
+ (void)minimizeSystemModalTouchBar:(NSTouchBar *)touchBar;
@end
