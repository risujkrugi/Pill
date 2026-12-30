#import "VirtualDisplayBridge.h"
#import <AppKit/AppKit.h>

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width
                       height:(unsigned int)height
                  refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(nonatomic) unsigned int hiDPI;
@property(nonatomic, copy) NSArray<CGVirtualDisplayMode *> *modes;
@end

@interface CGVirtualDisplayDescriptor : NSObject
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, copy) NSString *name;
@property(nonatomic) unsigned int maxPixelsWide;
@property(nonatomic) unsigned int maxPixelsHigh;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) unsigned int productID;
@property(nonatomic) unsigned int vendorID;
@property(nonatomic) unsigned int serialNum;
@end

@interface CGVirtualDisplay : NSObject
@property(nonatomic, readonly) CGDirectDisplayID displayID;
- (nullable instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

@implementation PillVirtualDisplay {
  CGVirtualDisplay *_display;
}

- (nullable instancetype)initWithName:(NSString *)name
                                width:(uint32_t)width
                               height:(uint32_t)height
                          refreshRate:(double)refreshRate {
  self = [super init];
  if (!self) return nil;

  Class descCls = NSClassFromString(@"CGVirtualDisplayDescriptor");
  Class dispCls = NSClassFromString(@"CGVirtualDisplay");
  Class modeCls = NSClassFromString(@"CGVirtualDisplayMode");
  Class setCls = NSClassFromString(@"CGVirtualDisplaySettings");
  if (!descCls || !dispCls || !modeCls || !setCls) return nil;

  CGVirtualDisplayDescriptor *desc = [[descCls alloc] init];
  desc.queue = dispatch_get_main_queue();
  desc.name = name;
  desc.maxPixelsWide = width;
  desc.maxPixelsHigh = height;
  desc.sizeInMillimeters = CGSizeMake(531.0, 299.0);
  desc.productID = 0x5049;
  desc.vendorID = 0x524B;
  desc.serialNum = 1;

  CGVirtualDisplay *disp = [[dispCls alloc] initWithDescriptor:desc];
  if (!disp || disp.displayID == kCGNullDirectDisplay) return nil;

  CGVirtualDisplayMode *mode =
      [[modeCls alloc] initWithWidth:width height:height refreshRate:refreshRate];
  CGVirtualDisplaySettings *settings = [[setCls alloc] init];
  settings.hiDPI = 0;
  settings.modes = @[ mode ];
  if (![disp applySettings:settings]) return nil;

  _display = disp;
  _displayID = disp.displayID;
  return self;
}

+ (void)parkInCorner:(CGDirectDisplayID)displayID {
  CGRect mainBounds = CGDisplayBounds(CGMainDisplayID());
  CGDisplayConfigRef cfg = NULL;
  if (CGBeginDisplayConfiguration(&cfg) != kCGErrorSuccess || !cfg) return;
  // Touch the main display only at its far bottom-right corner so the pointer won't wander in.
  int32_t originX = (int32_t)CGRectGetMaxX(mainBounds);
  int32_t originY = (int32_t)(CGRectGetMaxY(mainBounds) - 1);
  CGConfigureDisplayOrigin(cfg, displayID, originX, originY);
  CGCompleteDisplayConfiguration(cfg, kCGConfigureForSession);
}

@end
