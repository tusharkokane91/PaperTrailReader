#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

static CGColorRef MakeColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[4] = {r, g, b, a};
    CGColorRef color = CGColorCreate(cs, comps);
    CGColorSpaceRelease(cs);
    return (CGColorRef)CFAutorelease(color);
}

static CGGradientRef MakeGradient(CGFloat *comps, CGFloat *locs, size_t count) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGGradientRef gradient = CGGradientCreateWithColorComponents(cs, comps, locs, count);
    CGColorSpaceRelease(cs);
    return (CGGradientRef)CFAutorelease(gradient);
}

static void FillRounded(CGContextRef ctx, CGRect rect, CGFloat radius, CGColorRef color) {
    CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
    CGContextAddPath(ctx, path);
    CGContextSetFillColorWithColor(ctx, color);
    CGContextFillPath(ctx);
    CGPathRelease(path);
}

static CGImageRef CreateMasterImage(void) {
    size_t side = 1024;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, side, side, 8, 0, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetAllowsAntialiasing(ctx, true);

    CGFloat inset = 100, box = 824, radius = 185;
    CGRect bgRect = CGRectMake(inset, inset, box, box);
    CGPathRef bgPath = CGPathCreateWithRoundedRect(bgRect, radius, radius, NULL);

    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, bgPath);
    CGContextClip(ctx);

    CGFloat gComps[8] = {0.46, 0.63, 1.00, 1.0,
                         0.33, 0.22, 0.90, 1.0};
    CGFloat gLocs[2] = {0.0, 1.0};
    CGGradientRef bgGradient = MakeGradient(gComps, gLocs, 2);
    CGContextDrawLinearGradient(ctx, bgGradient,
                                CGPointMake(inset, inset + box),
                                CGPointMake(inset + box, inset), 0);

    CGFloat hiComps[8] = {1, 1, 1, 0.24,
                          1, 1, 1, 0.0};
    CGGradientRef highlight = MakeGradient(hiComps, NULL, 2);
    CGPoint hiCenter = CGPointMake(inset + box * 0.27, inset + box * 0.80);
    CGContextDrawRadialGradient(ctx, highlight, hiCenter, 0, hiCenter, box * 0.72, 0);
    CGContextRestoreGState(ctx);

    CGContextAddPath(ctx, bgPath);
    CGContextSetStrokeColorWithColor(ctx, MakeColor(1, 1, 1, 0.16));
    CGContextSetLineWidth(ctx, 3);
    CGContextStrokePath(ctx);

    CGFloat x0 = 300, y0 = 236, w = 400, h = 500, pageRadius = 34;
    FillRounded(ctx, CGRectMake(x0 + 60, y0 + 60, w, h), pageRadius, MakeColor(1, 1, 1, 0.16));
    FillRounded(ctx, CGRectMake(x0 + 30, y0 + 30, w, h), pageRadius, MakeColor(1, 1, 1, 0.30));

    CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, -16), 30, MakeColor(0.04, 0.05, 0.12, 0.30));
    FillRounded(ctx, CGRectMake(x0, y0, w, h), pageRadius, MakeColor(1, 1, 1, 1.0));
    CGContextRestoreGState(ctx);

    FillRounded(ctx, CGRectMake(x0 + 48, y0 + h - 88, 200, 36), 18, MakeColor(0.31, 0.45, 0.94, 1.0));

    CGFloat lineY[4] = {572, 532, 492, 452};
    CGFloat lineW[4] = {250, 205, 250, 160};
    for (int i = 0; i < 4; i++) {
        FillRounded(ctx, CGRectMake(x0 + 48, lineY[i], lineW[i], 22), 11, MakeColor(0.80, 0.84, 0.90, 1.0));
    }

    FillRounded(ctx, CGRectMake(x0 + 48, y0 + 64, 304, 118), 20, MakeColor(0.93, 0.95, 0.98, 1.0));
    FillRounded(ctx, CGRectMake(x0 + 70, y0 + 64 + 74, 110, 12), 6, MakeColor(0.35, 0.70, 0.42, 1.0));
    FillRounded(ctx, CGRectMake(x0 + 70, y0 + 64 + 46, 150, 12), 6, MakeColor(0.88, 0.64, 0.31, 1.0));
    FillRounded(ctx, CGRectMake(x0 + 70, y0 + 64 + 18, 90, 12), 6, MakeColor(0.55, 0.49, 0.95, 1.0));

    CGPathRelease(bgPath);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return image;
}

static NSData *PNGForSize(CGImageRef master, int px) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, px, px, 8, 0, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    CGContextSetShouldAntialias(ctx, true);
    CGContextDrawImage(ctx, CGRectMake(0, 0, px, px), master);
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:image];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    CGImageRelease(image);
    CGContextRelease(ctx);
    return png;
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        NSString *outDir = argc > 1 ? [NSString stringWithUTF8String:argv[1]] : @"assets";
        NSString *iconsetDir = [outDir stringByAppendingPathComponent:@"AppIcon.iconset"];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:iconsetDir withIntermediateDirectories:YES attributes:nil error:nil];

        CGImageRef master = CreateMasterImage();

        NSArray<NSString *> *names = @[
            @"icon_16x16.png", @"icon_16x16@2x.png",
            @"icon_32x32.png", @"icon_32x32@2x.png",
            @"icon_128x128.png", @"icon_128x128@2x.png",
            @"icon_256x256.png", @"icon_256x256@2x.png",
            @"icon_512x512.png", @"icon_512x512@2x.png"
        ];
        int sizes[10] = {16, 32, 32, 64, 128, 256, 256, 512, 512, 1024};

        for (NSUInteger i = 0; i < names.count; i++) {
            NSData *png = PNGForSize(master, sizes[i]);
            NSString *path = [iconsetDir stringByAppendingPathComponent:names[i]];
            [png writeToFile:path atomically:YES];
        }

        NSData *preview = PNGForSize(master, 512);
        [preview writeToFile:[outDir stringByAppendingPathComponent:@"icon.png"] atomically:YES];

        CGImageRelease(master);
        fprintf(stdout, "Wrote iconset to %s\n", [iconsetDir UTF8String]);
    }
    return 0;
}
