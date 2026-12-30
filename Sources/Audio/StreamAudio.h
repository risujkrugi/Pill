#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface PillStreamAudio : NSObject
@property(nonatomic) float volume;
- (BOOL)startWithProcesses:(NSArray<NSNumber *> *)processes;
- (void)stop;
- (BOOL)takeSignal;
@end
NS_ASSUME_NONNULL_END
