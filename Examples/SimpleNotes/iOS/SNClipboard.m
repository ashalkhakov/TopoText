#import "SNClipboard.h"
#import "SNClip.h"
#import <UIKit/UIKit.h>

static NSString * const SNTypeHTML = @"public.html";
static NSString * const SNTypeTabbed = @"public.utf8-tab-separated-values-text";
static NSString * const SNTypeText = @"public.utf8-plain-text";

@implementation SNClipboard

+ (void)writeClip:(SNClip *)clip {
    NSMutableDictionary *item = [NSMutableDictionary dictionary];
    item[SNClipPasteboardType] = clip.archive;
    item[SNTypeHTML] = clip.HTML;
    item[SNTypeText] = clip.plainText;
    NSArray *rows = clip.onlyTableRows;
    if (rows) item[SNTypeTabbed] = [SNClip tabbedTextOfRows:rows];
    SNClipPart *image = clip.onlyImage;
    if (image) item[[image.type isEqual:@"image/png"] ? @"public.png" : @"public.jpeg"] = image.data;
    [UIPasteboard generalPasteboard].items = @[ item ];
}

/* Its types only: reading what it has asks the user (iOS 16 on), which a
   paste the user chose does not. */
+ (BOOL)mayHaveClip {
    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    return pb.hasImages || pb.hasStrings || [pb containsPasteboardTypes:@[ SNClipPasteboardType, SNTypeHTML, SNTypeTabbed ]];
}

static NSString *SNStringOf(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSData class]]) return [[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding];
    return nil;
}

+ (SNClip *)readClip {
    UIPasteboard *pb = [UIPasteboard generalPasteboard];
    NSMutableDictionary *contents = [NSMutableDictionary dictionary];
    NSData *archive = [pb dataForPasteboardType:SNClipPasteboardType];
    if (archive) contents[SNClipContentArchive] = archive;
    NSString *html = [pb containsPasteboardTypes:@[ SNTypeHTML ]] ? SNStringOf([pb valueForPasteboardType:SNTypeHTML]) : nil;
    if (html) contents[SNClipContentHTML] = html;
    NSString *tabbed = [pb containsPasteboardTypes:@[ SNTypeTabbed ]] ? SNStringOf([pb valueForPasteboardType:SNTypeTabbed]) : nil;
    if (tabbed) contents[SNClipContentTabbed] = tabbed;
    if (pb.hasStrings && pb.string) contents[SNClipContentString] = pb.string;
    if (pb.hasImages) {
        NSData *data = nil;
        for (NSString *type in @[ @"public.png", @"public.jpeg", @"public.heic", @"public.tiff", @"com.compuserve.gif" ])
            if ((data = [pb dataForPasteboardType:type])) break;
        if (!data) data = UIImagePNGRepresentation(pb.image);
        if (data) contents[SNClipContentImage] = data;
    }
    return [SNClip clipFromPasteboardContents:contents];
}

@end
