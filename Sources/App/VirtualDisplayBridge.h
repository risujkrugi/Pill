#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface PillVirtualDisplay : NSObject
@property(nonatomic, readonly) CGDirectDisplayID displayID;

- (nullable instancetype)initWithName:(NSString *)name
                                width:(uint32_t)width
                               height:(uint32_t)height
                          refreshRate:(double)refreshRate;

+ (void)parkInCorner:(CGDirectDisplayID)displayID;
@end

NS_ASSUME_NONNULL_END
