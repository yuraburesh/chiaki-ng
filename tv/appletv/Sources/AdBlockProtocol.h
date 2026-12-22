#import <Foundation/Foundation.h>
/// Блокує завантаження з рекламних адрес (список доменів + правила для адрес). Працює для рушія сторінок.
@interface AdBlockProtocol : NSURLProtocol
+ (void)setEnabled:(BOOL)on;
+ (BOOL)enabled;
+ (NSInteger)blockedCount;
@end
