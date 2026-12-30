#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Passive, unmuted CoreAudio process tap computing RMS level, sub-bass energy, and 6 bands.
@interface PillAudioMeter : NSObject
@property(nonatomic, readonly) BOOL running;
- (BOOL)startWithProcesses:(NSArray<NSNumber *> *)processes;
- (void)stop;
- (void)readLevel:(float *)level bass:(float *)bass bands:(float *)bands;
@end

NS_ASSUME_NONNULL_END
