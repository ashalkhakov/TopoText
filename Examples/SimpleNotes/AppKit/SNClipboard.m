#import "SNClipboard.h"
#import "SNClip.h"
#import <AppKit/AppKit.h>

/* JPEG and GIF, by their Apple names (GNUstep's X pasteboard has PNG and
   TIFF only). */
static NSString * const SNPasteboardTypeJPEG = @"public.jpeg";
static NSString * const SNPasteboardTypeGIF = @"com.compuserve.gif";

@implementation SNClipboard

+ (void)writeClip:(SNClip *)clip {
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    NSArray *rows = clip.onlyTableRows;
    SNClipPart *image = clip.onlyImage;
    NSMutableArray *types = [NSMutableArray arrayWithObjects:SNClipPasteboardType, NSPasteboardTypeHTML, NSPasteboardTypeRTFD, NSPasteboardTypeRTF, NSPasteboardTypeString, nil];
    if (rows) [types addObject:NSPasteboardTypeTabularText];
    if (image) [types addObjectsFromArray:@[ NSPasteboardTypePNG, NSPasteboardTypeTIFF ]];
    [pb declareTypes:types owner:nil];
    [pb setData:clip.archive forType:SNClipPasteboardType];
    [pb setData:[clip.HTML dataUsingEncoding:NSUTF8StringEncoding] forType:NSPasteboardTypeHTML];
    NSAttributedString *rich = clip.attributedStringForOtherApplications;
    NSData *rtfd = [rich RTFDFromRange:NSMakeRange(0, rich.length) documentAttributes:@{}];
    NSData *rtf = [rich RTFFromRange:NSMakeRange(0, rich.length) documentAttributes:@{}];
    if (rtfd) [pb setData:rtfd forType:NSPasteboardTypeRTFD];
    if (rtf) [pb setData:rtf forType:NSPasteboardTypeRTF];
    [pb setString:clip.plainText forType:NSPasteboardTypeString];
    if (rows) [pb setString:[SNClip tabbedTextOfRows:rows] forType:NSPasteboardTypeTabularText];
    if (image) {
        NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:image.data];
        NSData *png = [image.type isEqual:@"image/png"] ? image.data : [rep representationUsingType:NSPNGFileType properties:@{}];
        if (png) [pb setData:png forType:NSPasteboardTypePNG];
        NSData *tiff = rep.TIFFRepresentation;
        if (tiff) [pb setData:tiff forType:NSPasteboardTypeTIFF];
    }
}

/* What -readClip reads. GNUstep's text view reads none of PNG, JPEG, GIF
   or HTML: a browser's Copy Image (an image and its <img>, no text) left
   its Paste off. */
+ (BOOL)mayHaveClip {
    NSArray *ours = @[ SNClipPasteboardType, NSPasteboardTypeHTML, NSPasteboardTypeTabularText, NSPasteboardTypeString,
                       NSPasteboardTypePNG, SNPasteboardTypeJPEG, NSPasteboardTypeTIFF, SNPasteboardTypeGIF ];
    return [[NSPasteboard generalPasteboard] availableTypeFromArray:ours] != nil;
}

+ (SNClip *)readClip {
    NSPasteboard *pb = [NSPasteboard generalPasteboard];
    NSArray *types = pb.types;
    NSMutableDictionary *contents = [NSMutableDictionary dictionary];
    if ([types containsObject:SNClipPasteboardType]) contents[SNClipContentArchive] = [pb dataForType:SNClipPasteboardType];
    if ([types containsObject:NSPasteboardTypeHTML]) {
        NSData *html = [pb dataForType:NSPasteboardTypeHTML];
        NSString *s = html ? [[NSString alloc] initWithData:html encoding:NSUTF8StringEncoding] ?: [[NSString alloc] initWithData:html encoding:NSISOLatin1StringEncoding] : nil;
        if (s) contents[SNClipContentHTML] = s;
    }
    if ([types containsObject:NSPasteboardTypeTabularText]) contents[SNClipContentTabbed] = [pb stringForType:NSPasteboardTypeTabularText];
    if ([types containsObject:NSPasteboardTypeString]) contents[SNClipContentString] = [pb stringForType:NSPasteboardTypeString];
    for (NSString *type in @[ NSPasteboardTypePNG, SNPasteboardTypeJPEG, NSPasteboardTypeTIFF, SNPasteboardTypeGIF ]) {
        NSData *data = [types containsObject:type] ? [pb dataForType:type] : nil;
        if (data.length) {
            contents[SNClipContentImage] = data;
            break;
        }
    }
    return [SNClip clipFromPasteboardContents:contents];
}

@end
