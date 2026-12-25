// Throwaway helper for the issue 17828 e2e: a virtual display, its placement, and window bounds.
//   vdisplay create <width> <height> <id-file>   keeps a virtual display alive until killed
//   vdisplay place <display-id> above|left|below  moves it next to the main display
//   vdisplay placexy <display-id> <x> <y>         moves it to a CG global origin
//   vdisplay screens                              CG bounds and NSScreen frames
//   vdisplay windows <pid>                        layer-0 windows of pid, CG global coordinates
//   vdisplay cursor <x> <y>                       moves the pointer, CG global coordinates
#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>

@interface CGVirtualDisplayDescriptor : NSObject
@property(retain, nonatomic) dispatch_queue_t queue;
@property(retain, nonatomic) NSString *name;
@property(nonatomic) unsigned int maxPixelsHigh;
@property(nonatomic) unsigned int maxPixelsWide;
@property(nonatomic) CGSize sizeInMillimeters;
@property(nonatomic) unsigned int serialNum;
@property(nonatomic) unsigned int productID;
@property(nonatomic) unsigned int vendorID;
@property(copy, nonatomic) void (^terminationHandler)(id, id);
@end

@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)width
                       height:(unsigned int)height
                  refreshRate:(double)refreshRate;
@end

@interface CGVirtualDisplaySettings : NSObject
@property(retain, nonatomic) NSArray *modes;
@property(nonatomic) unsigned int hiDPI;
@end

@interface CGVirtualDisplay : NSObject
@property(readonly, nonatomic) unsigned int displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings;
@end

static int create(unsigned int w, unsigned int h, const char *idFile) {
  CGVirtualDisplayDescriptor *d = [[CGVirtualDisplayDescriptor alloc] init];
  d.queue = dispatch_get_main_queue();
  d.name = @"e2e virtual display";
  d.maxPixelsWide = w;
  d.maxPixelsHigh = h;
  d.sizeInMillimeters = CGSizeMake(w * 0.2646, h * 0.2646);
  d.serialNum = 17828;
  d.productID = 0x1755;
  d.vendorID = 0x1755;
  d.terminationHandler = ^(id a, id b) {
    fprintf(stderr, "virtual display terminated\n");
    exit(3);
  };
  CGVirtualDisplay *display = [[CGVirtualDisplay alloc] initWithDescriptor:d];
  if (!display || display.displayID == 0) {
    fprintf(stderr, "CGVirtualDisplay init failed\n");
    return 1;
  }
  CGVirtualDisplaySettings *s = [[CGVirtualDisplaySettings alloc] init];
  s.hiDPI = 0;
  s.modes = @[ [[CGVirtualDisplayMode alloc] initWithWidth:w height:h refreshRate:60] ];
  if (![display applySettings:s]) {
    fprintf(stderr, "applySettings failed\n");
    return 2;
  }
  FILE *f = fopen(idFile, "w");
  fprintf(f, "%u\n", display.displayID);
  fclose(f);
  printf("virtual display %u (%ux%u)\n", display.displayID, w, h);
  fflush(stdout);
  CFRunLoopRun();
  return 0;
}

static int place(CGDirectDisplayID vid, const char *where) {
  CGRect m = CGDisplayBounds(CGMainDisplayID());
  CGRect v = CGDisplayBounds(vid);
  int32_t x = 0, y = 0;
  if (strcmp(where, "above") == 0) {
    y = -(int32_t)v.size.height;
  } else if (strcmp(where, "left") == 0) {
    x = -(int32_t)v.size.width;
  } else if (strcmp(where, "below") == 0) {
    y = (int32_t)m.size.height;
  } else {
    fprintf(stderr, "unknown placement %s\n", where);
    return 1;
  }
  CGDisplayConfigRef c;
  CGError e = CGBeginDisplayConfiguration(&c);
  if (e == kCGErrorSuccess) e = CGConfigureDisplayOrigin(c, vid, x, y);
  if (e == kCGErrorSuccess) e = CGCompleteDisplayConfiguration(c, kCGConfigureForSession);
  if (e != kCGErrorSuccess) {
    fprintf(stderr, "display configuration failed: %d\n", e);
    return 1;
  }
  return 0;
}

static int placexy(CGDirectDisplayID vid, int32_t x, int32_t y) {
  CGDisplayConfigRef c;
  CGError e = CGBeginDisplayConfiguration(&c);
  if (e == kCGErrorSuccess) e = CGConfigureDisplayOrigin(c, vid, x, y);
  if (e == kCGErrorSuccess) e = CGCompleteDisplayConfiguration(c, kCGConfigureForSession);
  if (e != kCGErrorSuccess) {
    fprintf(stderr, "display configuration failed: %d\n", e);
    return 1;
  }
  return 0;
}

static CGPoint pointer(void) {
  CGEventRef ev = CGEventCreate(NULL);
  CGPoint p = CGEventGetLocation(ev);
  CFRelease(ev);
  return p;
}

static int cursor(double x, double y) {
  CGError e = CGWarpMouseCursorPosition(CGPointMake(x, y));
  CGAssociateMouseAndMouseCursorPosition(true);
  CGPoint p = pointer();
  printf("cursor x=%.0f y=%.0f (warp %d)\n", p.x, p.y, e);
  return e == kCGErrorSuccess ? 0 : 1;
}

static void screens(void) {
  CGDirectDisplayID ids[16];
  uint32_t n = 0;
  CGGetActiveDisplayList(16, ids, &n);
  for (uint32_t i = 0; i < n; i++) {
    CGRect b = CGDisplayBounds(ids[i]);
    printf("cg display %u%s: x=%.0f y=%.0f w=%.0f h=%.0f\n", ids[i],
           ids[i] == CGMainDisplayID() ? " (main)" : "", b.origin.x, b.origin.y, b.size.width,
           b.size.height);
  }
  NSArray<NSScreen *> *list = [NSScreen screens];
  for (NSUInteger i = 0; i < list.count; i++) {
    NSRect f = list[i].frame, v = list[i].visibleFrame;
    printf("nsscreen[%lu]: frame=(%.0f,%.0f %.0fx%.0f) visible=(%.0f,%.0f %.0fx%.0f) scale=%.1f\n",
           (unsigned long)i, f.origin.x, f.origin.y, f.size.width, f.size.height, v.origin.x,
           v.origin.y, v.size.width, v.size.height, list[i].backingScaleFactor);
  }
}

static void windows(pid_t pid) {
  CFArrayRef all = CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID);
  for (NSDictionary *w in (__bridge NSArray *)all) {
    if ([w[(id)kCGWindowOwnerPID] intValue] != pid) continue;
    if ([w[(id)kCGWindowLayer] intValue] != 0) continue;
    CGRect b;
    CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)w[(id)kCGWindowBounds], &b);
    if (b.size.width < 100 || b.size.height < 100) continue;
    printf("window x=%.0f y=%.0f w=%.0f h=%.0f onscreen=%d\n", b.origin.x, b.origin.y,
           b.size.width, b.size.height, [w[(id)kCGWindowIsOnscreen] boolValue]);
  }
  CFRelease(all);
}

int main(int argc, const char *argv[]) {
  @autoreleasepool {
    if (argc == 5 && strcmp(argv[1], "create") == 0)
      return create(atoi(argv[2]), atoi(argv[3]), argv[4]);
    if (argc == 4 && strcmp(argv[1], "place") == 0) return place(atoi(argv[2]), argv[3]);
    if (argc == 5 && strcmp(argv[1], "placexy") == 0)
      return placexy(atoi(argv[2]), atoi(argv[3]), atoi(argv[4]));
    if (argc == 2 && strcmp(argv[1], "screens") == 0) {
      screens();
      return 0;
    }
    if (argc == 4 && strcmp(argv[1], "cursor") == 0) return cursor(atof(argv[2]), atof(argv[3]));
    if (argc == 3 && strcmp(argv[1], "windows") == 0) {
      windows(atoi(argv[2]));
      return 0;
    }
    fprintf(stderr, "usage: see the header of vdisplay.m\n");
    return 64;
  }
}
