#import "SNAttachment.h"
#import "SNModel.h"
#import "SNNote.h"

NSString * const SNAttachmentKindImage = @"image";
NSString * const SNAttachmentKindTable = @"table";
NSString * const SNAttachmentKindFile = @"file";
NSString * const SNTableType = @"application/x-topotext-table";

const NSUInteger SNAttachmentMaxFileBytes = 25 * 1024 * 1024;

NSString *SNTypeOfFileNamed(NSString *name) {
    static NSDictionary *types;
    if (!types)
        types = @{ @"pdf": @"application/pdf", @"txt": @"text/plain", @"md": @"text/markdown", @"csv": @"text/csv",
                   @"html": @"text/html", @"htm": @"text/html", @"rtf": @"application/rtf", @"json": @"application/json",
                   @"xml": @"application/xml", @"zip": @"application/zip", @"gz": @"application/gzip",
                   @"doc": @"application/msword",
                   @"docx": @"application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                   @"xls": @"application/vnd.ms-excel",
                   @"xlsx": @"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                   @"ppt": @"application/vnd.ms-powerpoint",
                   @"pptx": @"application/vnd.openxmlformats-officedocument.presentationml.presentation",
                   @"odt": @"application/vnd.oasis.opendocument.text", @"ods": @"application/vnd.oasis.opendocument.spreadsheet",
                   @"pages": @"application/vnd.apple.pages", @"numbers": @"application/vnd.apple.numbers",
                   @"key": @"application/vnd.apple.keynote", @"mp3": @"audio/mpeg", @"m4a": @"audio/mp4",
                   @"wav": @"audio/wav", @"mp4": @"video/mp4", @"mov": @"video/quicktime", @"png": @"image/png",
                   @"jpg": @"image/jpeg", @"jpeg": @"image/jpeg", @"gif": @"image/gif", @"heic": @"image/heic",
                   @"svg": @"image/svg+xml" };
    return types[name.pathExtension.lowercaseString] ?: @"application/octet-stream";
}

NSString *SNFileDescription(NSString *name, NSUInteger bytes) {
    NSString *ext = name.pathExtension.uppercaseString;
    NSString *size;
    if (bytes < 1024) size = [NSString stringWithFormat:@"%lu bytes", (unsigned long)bytes];
    else if (bytes < 1024 * 1024) size = [NSString stringWithFormat:@"%.0f KB", bytes / 1024.0];
    else size = [NSString stringWithFormat:@"%.1f MB", bytes / (1024.0 * 1024.0)];
    return ext.length ? [NSString stringWithFormat:@"%@ · %@", ext, size] : size;
}

@implementation SNAttachment

+ (instancetype)sn_newInNote:(SNNote *)note kind:(NSString *)kind type:(NSString *)type data:(NSData *)data {
    SNAttachment *a = [self sn_newOfEntity:SNAttachmentEntity inContext:note.managedObjectContext];
    a.kind = kind;
    a.type = type;
    a.data = data;
    a.note = note;
    return a;
}

+ (instancetype)sn_newImageInNote:(SNNote *)note data:(NSData *)data type:(NSString *)type width:(double)width height:(double)height {
    SNAttachment *a = [self sn_newInNote:note kind:SNAttachmentKindImage type:type data:data];
    a.width = @(width);
    a.height = @(height);
    return a;
}

+ (instancetype)sn_newTableInNote:(SNNote *)note table:(TTTable *)table {
    return [self sn_newInNote:note kind:SNAttachmentKindTable type:SNTableType data:table.data];
}

+ (instancetype)sn_newFileInNote:(SNNote *)note data:(NSData *)data name:(NSString *)name type:(NSString *)type {
    SNAttachment *a = [self sn_newInNote:note kind:SNAttachmentKindFile type:type.length ? type : @"application/octet-stream" data:data];
    if ([a.entity.attributesByName objectForKey:@"name"]) [a setValue:name forKey:@"name"];
    return a;
}

@end

@implementation TTTable (SNRows)

+ (instancetype)sn_tableWithRows:(NSArray<NSArray<NSString *> *> *)rows {
    NSUInteger columns = 0;
    for (NSArray *row in rows) columns = MAX(columns, row.count);
    if (!rows.count || !columns) return nil;
    TTTable *table = [TTTable tableWithRows:rows.count columns:columns replica:0];
    for (NSUInteger r = 0; r < rows.count; r++)
        for (NSUInteger c = 0; c < rows[r].count; c++)
            if (rows[r][c].length) [[table textAtRow:r column:c] insertString:rows[r][c] atIndex:0 attributes:nil];
    return table;
}

@end
