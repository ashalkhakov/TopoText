#import "SNClip.h"
#import "SNRichText.h"
#import "SNAttachment.h"
#import "SNMarkdown.h"
#import "SNTextSystem.h"
#import <TopoText/TopoText.h>

NSString * const SNClipContentArchive = @"archive";
NSString * const SNClipContentHTML = @"html";
NSString * const SNClipContentTabbed = @"tabbed";
NSString * const SNClipContentString = @"string";
NSString * const SNClipContentImage = @"image";
NSString * const SNClipPasteboardType = @"io.github.ashalkhakov.simplenotes.clip";

static const unichar SNObjectCharacter = 0xFFFC;
/* Images in HTML no wider than this (CSS pixels): a note's are up to 1600. */
static const double SNClipHTMLImageWidth = 600;

@implementation SNClipPart

- (NSArray<NSArray<NSString *> *> *)tableRows {
    if (![_kind isEqual:SNAttachmentKindTable]) return nil;
    return [TTTable tableWithData:_data replica:0 error:NULL].strings;
}

- (NSDictionary *)propertyList {
    NSMutableDictionary *p = [NSMutableDictionary dictionaryWithDictionary:@{ @"kind": _kind, @"data": _data, @"width": @(_width), @"height": @(_height) }];
    if (_type) p[@"type"] = _type;
    if (_name) p[@"name"] = _name;
    return p;
}

+ (instancetype)partWithPropertyList:(NSDictionary *)p {
    if (![p isKindOfClass:[NSDictionary class]] || ![p[@"kind"] isKindOfClass:[NSString class]] || ![p[@"data"] isKindOfClass:[NSData class]]) return nil;
    SNClipPart *part = [[SNClipPart alloc] init];
    part.kind = p[@"kind"];
    part.data = p[@"data"];
    part.type = [p[@"type"] isKindOfClass:[NSString class]] ? p[@"type"] : nil;
    part.name = [p[@"name"] isKindOfClass:[NSString class]] ? p[@"name"] : nil;
    part.width = [p[@"width"] respondsToSelector:@selector(doubleValue)] ? [p[@"width"] doubleValue] : 0;
    part.height = [p[@"height"] respondsToSelector:@selector(doubleValue)] ? [p[@"height"] doubleValue] : 0;
    return part;
}

@end

#pragma mark HTML read

/* &amp; and the rest, &#NNN; and &#xHH; made characters. */
static NSString *SNDecodeEntities(NSString *s) {
    if ([s rangeOfString:@"&"].location == NSNotFound) return s;
    static NSDictionary *named;
    if (!named)
        named = @{ @"amp": @"&", @"lt": @"<", @"gt": @">", @"quot": @"\"", @"apos": @"'", @"nbsp": @" ",
                   @"ndash": @"\u2013", @"mdash": @"\u2014", @"hellip": @"\u2026" };
    NSMutableString *out = [NSMutableString string];
    NSUInteger i = 0, n = s.length;
    while (i < n) {
        unichar c = [s characterAtIndex:i];
        NSRange semi = c == '&' ? [s rangeOfString:@";" options:0 range:NSMakeRange(i, MIN(n - i, 12))] : NSMakeRange(NSNotFound, 0);
        if (semi.location == NSNotFound) {
            [out appendFormat:@"%C", c];
            i++;
            continue;
        }
        NSString *name = [s substringWithRange:NSMakeRange(i + 1, semi.location - i - 1)];
        NSString *made = named[name.lowercaseString];
        if (!made && [name hasPrefix:@"#"] && name.length > 1) {
            unsigned code = 0;
            if ([name hasPrefix:@"#x"] || [name hasPrefix:@"#X"])
                [[NSScanner scannerWithString:[name substringFromIndex:2]] scanHexInt:&code];
            else
                code = (unsigned)[name substringFromIndex:1].integerValue;
            if (code > 0 && code < 0x110000) {
                UTF32Char u = code;
                made = [[NSString alloc] initWithBytes:&u length:4 encoding:NSUTF32LittleEndianStringEncoding];
            }
        }
        if (made) {
            [out appendString:made];
            i = NSMaxRange(semi);
        } else {
            [out appendString:@"&"];
            i++;
        }
    }
    return out;
}

/* HTML's text: each run of white space one space. */
static NSString *SNCollapseSpace(NSString *s) {
    NSMutableString *out = [NSMutableString string];
    BOOL space = NO;
    NSCharacterSet *white = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if ([white characterIsMember:c]) {
            if (!space) [out appendString:@" "];
            space = YES;
        } else {
            [out appendFormat:@"%C", c];
            space = NO;
        }
    }
    return out;
}

/* A cell's text: its lines (a <br>'s, a paragraph's) each trimmed. */
static NSString *SNCellText(NSString *s) {
    NSMutableArray *lines = [NSMutableArray array];
    for (NSString *line in [s componentsSeparatedByString:@"\n"]) {
        NSString *t = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (t.length || lines.count) [lines addObject:t];
    }
    while (lines.count && ![lines.lastObject length]) [lines removeLastObject];
    return [lines componentsJoinedByString:@"\n"];
}

/* A tag's attribute's value (colspan="2"); nil: not there. */
static NSString *SNTagAttribute(NSString *tag, NSString *name) {
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
                               [NSString stringWithFormat:@"\\b%@\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))", name]
                                                                         options:NSRegularExpressionCaseInsensitive error:NULL];
    NSTextCheckingResult *m = [re firstMatchInString:tag options:0 range:NSMakeRange(0, tag.length)];
    if (!m) return nil;
    for (NSUInteger g = 2; g <= 4; g++)
        if ([m rangeAtIndex:g].location != NSNotFound) return [tag substringWithRange:[m rangeAtIndex:g]];
    return nil;
}

/* What an HTML page has: its one table's rows, and whether anything else
   shows (text, an image, another table). */
@interface SNHTMLReading : NSObject
@property (nonatomic, readonly) NSMutableArray<NSMutableArray<NSString *> *> *rows;
@property (nonatomic, readonly) NSUInteger tables;
@property (nonatomic, readonly) BOOL othersShow;
@property (nonatomic, readonly) NSMutableString *outside;
- (instancetype)initWithHTML:(NSString *)html;
@end

@implementation SNHTMLReading {
    NSUInteger _depth;            /* tables open */
    NSMutableArray *_row;         /* the row open (nil: none) */
    NSMutableString *_cell;       /* the cell open (nil: none) */
    NSUInteger _span;             /* its colspan */
    BOOL _caption;
    BOOL _othersShow;             /* an image outside the table */
}

- (instancetype)initWithHTML:(NSString *)html {
    if (!(self = [super init])) return nil;
    _rows = [NSMutableArray array];
    _outside = [NSMutableString string];
    /* Windows' clipboard HTML has a header first (Version:0.9...). */
    NSRange first = [html rangeOfString:@"<"];
    if ([html hasPrefix:@"Version:"] && first.location != NSNotFound) html = [html substringFromIndex:first.location];
    NSUInteger i = 0, n = html.length;
    while (i < n) {
        NSRange lt = [html rangeOfString:@"<" options:0 range:NSMakeRange(i, n - i)];
        NSUInteger end = lt.location == NSNotFound ? n : lt.location;
        if (end > i) [self text:SNDecodeEntities(SNCollapseSpace([html substringWithRange:NSMakeRange(i, end - i)]))];
        if (lt.location == NSNotFound) break;
        if ([html rangeOfString:@"<!--" options:NSAnchoredSearch range:NSMakeRange(lt.location, n - lt.location)].location != NSNotFound) {
            NSRange close = [html rangeOfString:@"-->" options:0 range:NSMakeRange(lt.location, n - lt.location)];
            i = close.location == NSNotFound ? n : NSMaxRange(close);
            continue;
        }
        NSRange gt = [html rangeOfString:@">" options:0 range:NSMakeRange(lt.location, n - lt.location)];
        if (gt.location == NSNotFound) break;
        NSString *tag = [html substringWithRange:NSMakeRange(lt.location + 1, gt.location - lt.location - 1)];
        i = NSMaxRange(gt);
        BOOL closing = [tag hasPrefix:@"/"];
        NSString *rest = closing ? [tag substringFromIndex:1] : tag;
        NSUInteger nameEnd = 0;
        while (nameEnd < rest.length && [[NSCharacterSet alphanumericCharacterSet] characterIsMember:[rest characterAtIndex:nameEnd]]) nameEnd++;
        NSString *name = [rest substringToIndex:nameEnd].lowercaseString;
        /* What never shows: skipped to its end. */
        if (!closing && [@[ @"script", @"style", @"head", @"title" ] containsObject:name]) {
            NSRange close = [html rangeOfString:[NSString stringWithFormat:@"</%@", name] options:NSCaseInsensitiveSearch range:NSMakeRange(i, n - i)];
            NSRange after = close.location == NSNotFound ? NSMakeRange(NSNotFound, 0) : [html rangeOfString:@">" options:0 range:NSMakeRange(close.location, n - close.location)];
            i = after.location == NSNotFound ? n : NSMaxRange(after);
            continue;
        }
        [self tag:name closing:closing whole:tag];
    }
    [self endRow];
    return self;
}

- (void)text:(NSString *)s {
    if (_caption) return;
    if (_cell) [_cell appendString:s];
    else if (!_depth) [_outside appendString:s];
}

- (void)endCell {
    if (!_cell) return;
    if (!_row) _row = [NSMutableArray array];
    [_row addObject:SNCellText(_cell)];
    for (NSUInteger k = 1; k < MIN(_span, 64); k++) [_row addObject:@""];
    _cell = nil;
}

- (void)endRow {
    [self endCell];
    if (_row.count) [_rows addObject:_row];
    _row = nil;
}

- (void)tag:(NSString *)name closing:(BOOL)closing whole:(NSString *)tag {
    if ([name isEqual:@"table"]) {
        if (!closing) {
            if (!_depth) _tables++;
            _depth++;
        } else if (_depth) {
            _depth--;
            if (!_depth) [self endRow];
        }
        return;
    }
    if ([name isEqual:@"br"]) {
        [self text:@"\n"];
        return;
    }
    if ([name isEqual:@"img"] || [name isEqual:@"svg"] || [name isEqual:@"video"]) {
        if (!_depth) _othersShow = YES;
        return;
    }
    if (_depth != 1) {
        /* A table in a cell: its text the cell's, a line a row. */
        if (closing && ([name isEqual:@"tr"] || [name isEqual:@"p"] || [name isEqual:@"div"] || [name isEqual:@"li"])) [self text:@"\n"];
        else if (!closing && ([name isEqual:@"td"] || [name isEqual:@"th"])) [self text:@" "];
        return;
    }
    if ([name isEqual:@"caption"]) {
        _caption = !closing;
    } else if ([name isEqual:@"tr"]) {
        [self endRow];
        if (!closing) _row = [NSMutableArray array];
    } else if ([name isEqual:@"td"] || [name isEqual:@"th"]) {
        [self endCell];
        if (!closing) {
            _cell = [NSMutableString string];
            _span = MAX(1, (NSUInteger)[SNTagAttribute(tag, @"colspan") integerValue]);
        }
    } else if (closing && ([name isEqual:@"p"] || [name isEqual:@"div"] || [name isEqual:@"li"])) {
        [self text:@"\n"];
    }
}

- (BOOL)othersShow {
    return _othersShow || [_outside stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length > 0;
}

@end

#pragma mark HTML written

static NSString *SNEscapeHTML(NSString *s) {
    NSMutableString *m = [s mutableCopy];
    [m replaceOccurrencesOfString:@"&" withString:@"&amp;" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"<" withString:@"&lt;" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@">" withString:@"&gt;" options:0 range:NSMakeRange(0, m.length)];
    [m replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, m.length)];
    return m;
}

@implementation SNClip

- (instancetype)initWithText:(NSAttributedString *)text parts:(NSDictionary<NSString *, SNClipPart *> *)parts formatted:(BOOL)formatted {
    if (!(self = [super init])) return nil;
    _text = [text copy];
    _parts = [parts copy];
    _formatted = formatted;
    return self;
}

#pragma mark made from

+ (instancetype)clipWithPart:(SNClipPart *)part {
    unichar c = SNObjectCharacter;
    NSAttributedString *text = [[NSAttributedString alloc] initWithString:[NSString stringWithCharacters:&c length:1]
                                                               attributes:@{ SNAttachmentKey: @"1" }];
    return [[self alloc] initWithText:text parts:@{ @"1": part } formatted:NO];
}

+ (instancetype)clipWithTableRows:(NSArray<NSArray<NSString *> *> *)rows {
    TTTable *table = [TTTable sn_tableWithRows:rows];
    return table ? [self clipWithTable:table] : nil;
}

+ (instancetype)clipWithTable:(TTTable *)table {
    SNClipPart *part = [[SNClipPart alloc] init];
    part.kind = SNAttachmentKindTable;
    part.type = SNTableType;
    part.data = table.data;
    return [self clipWithPart:part];
}

+ (instancetype)clipWithImageData:(NSData *)data {
    NSString *type = nil;
    double w = 0, h = 0;
    NSData *image = data.length ? SNImageDataForAttachment(data, &type, &w, &h) : nil;
    if (!image) return nil;
    SNClipPart *part = [[SNClipPart alloc] init];
    part.kind = SNAttachmentKindImage;
    part.type = type;
    part.data = image;
    part.width = w;
    part.height = h;
    return [self clipWithPart:part];
}

+ (instancetype)clipWithArchive:(NSData *)data {
    NSDictionary *p = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL] : nil;
    if (![p isKindOfClass:[NSDictionary class]] || ![p[@"runs"] isKindOfClass:[NSArray class]]) return nil;
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
    for (NSDictionary *run in p[@"runs"]) {
        if (![run isKindOfClass:[NSDictionary class]] || ![run[@"s"] isKindOfClass:[NSString class]]) return nil;
        NSDictionary *a = [run[@"a"] isKindOfClass:[NSDictionary class]] ? run[@"a"] : @{};
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:run[@"s"] attributes:a]];
    }
    NSMutableDictionary *parts = [NSMutableDictionary dictionary];
    NSDictionary *stored = [p[@"parts"] isKindOfClass:[NSDictionary class]] ? p[@"parts"] : @{};
    for (NSString *key in stored) {
        SNClipPart *part = [SNClipPart partWithPropertyList:stored[key]];
        if (part) parts[key] = part;
    }
    return [[self alloc] initWithText:text parts:parts formatted:[p[@"formatted"] boolValue]];
}

/* Only an address: what a browser puts beside an image it copies. */
static BOOL SNIsOnlyAnAddress(NSString *s) {
    NSString *t = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [t rangeOfString:@"://"].location != NSNotFound &&
           [t rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location == NSNotFound;
}

+ (instancetype)clipFromPasteboardContents:(NSDictionary<NSString *, id> *)contents {
    NSData *archive = contents[SNClipContentArchive];
    SNClip *own = [archive isKindOfClass:[NSData class]] ? [self clipWithArchive:archive] : nil;
    if (own) return own;
    NSString *html = [contents[SNClipContentHTML] isKindOfClass:[NSString class]] ? contents[SNClipContentHTML] : nil;
    SNHTMLReading *page = html ? [[SNHTMLReading alloc] initWithHTML:html] : nil;
    if (page.tables == 1 && !page.othersShow && page.rows.count) return [self clipWithTableRows:page.rows];
    NSString *tabbed = contents[SNClipContentTabbed];
    NSArray *rows = [tabbed isKindOfClass:[NSString class]] ? [self tableRowsOfTabbedText:tabbed strict:NO] : nil;
    if (rows) return [self clipWithTableRows:rows];
    NSString *string = [contents[SNClipContentString] isKindOfClass:[NSString class]] ? contents[SNClipContentString] : @"";
    NSData *image = contents[SNClipContentImage];
    if ([image isKindOfClass:[NSData class]] && image.length) {
        BOOL text = [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length && !SNIsOnlyAnAddress(string);
        BOOL pageText = page && !page.tables && [page.outside stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length;
        if (!text && !pageText) {
            SNClip *clip = [self clipWithImageData:image];
            if (clip) return clip;
        }
    }
    rows = SNMarkdownTableRows(string) ?: [self tableRowsOfTabbedText:string strict:YES];
    return rows ? [self clipWithTableRows:rows] : nil;
}

#pragma mark tables in others' text

+ (NSArray<NSArray<NSString *> *> *)tableRowsOfHTML:(NSString *)html {
    SNHTMLReading *page = [[SNHTMLReading alloc] initWithHTML:html];
    return page.tables == 1 && !page.othersShow && page.rows.count ? page.rows : nil;
}

+ (NSArray<NSArray<NSString *> *> *)tableRowsOfTabbedText:(NSString *)text strict:(BOOL)strict {
    NSString *t = [[text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"] stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    if ([t hasSuffix:@"\n"]) t = [t substringToIndex:t.length - 1];
    NSArray<NSString *> *lines = [t componentsSeparatedByString:@"\n"];
    if (!t.length || (strict && lines.count < 2)) return nil;
    NSUInteger columns = 0;
    BOOL allIndented = YES;
    NSMutableArray *rows = [NSMutableArray array];
    for (NSString *line in lines) {
        NSArray *cells = [line componentsSeparatedByString:@"\t"];
        if (cells.count < 2 || (columns && cells.count != columns)) return nil;
        columns = cells.count;
        if (![line hasPrefix:@"\t"]) allIndented = NO;
        NSMutableArray *row = [NSMutableArray array];
        for (NSString *c in cells) [row addObject:[c stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]];
        [rows addObject:row];
    }
    return strict && allIndented ? nil : rows;
}

#pragma mark said as

- (NSData *)archive {
    NSMutableArray *runs = [NSMutableArray array];
    NSUInteger i = 0;
    while (i < _text.length) {
        NSRange run;
        NSDictionary *a = [_text attributesAtIndex:i effectiveRange:&run];
        [runs addObject:@{ @"s": [_text.string substringWithRange:run], @"a": a ?: @{} }];
        i = NSMaxRange(run);
    }
    NSMutableDictionary *parts = [NSMutableDictionary dictionary];
    for (NSString *key in _parts) parts[key] = [_parts[key] propertyList];
    NSDictionary *p = @{ @"version": @1, @"runs": runs, @"parts": parts, @"formatted": @(_formatted) };
    return [NSPropertyListSerialization dataWithPropertyList:p format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL] ?: [NSData data];
}

- (SNClipPart *)partAt:(NSUInteger)index {
    id key = [_text attribute:SNAttachmentKey atIndex:index effectiveRange:NULL];
    return [key isKindOfClass:[NSString class]] ? _parts[key] : nil;
}

/* The one attachment it is, nothing else but white space. */
- (SNClipPart *)onlyPart {
    NSString *s = _text.string;
    NSRange object = [s rangeOfString:[NSString stringWithCharacters:&SNObjectCharacter length:1]];
    if (object.location == NSNotFound) return nil;
    NSString *rest = [s stringByReplacingCharactersInRange:object withString:@""];
    if ([rest stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length) return nil;
    return [self partAt:object.location];
}

- (NSArray<NSArray<NSString *> *> *)onlyTableRows {
    return [self onlyPart].tableRows;
}

- (SNClipPart *)onlyImage {
    SNClipPart *p = [self onlyPart];
    return [p.kind isEqual:SNAttachmentKindImage] ? p : nil;
}

+ (NSString *)tabbedTextOfRows:(NSArray<NSArray<NSString *> *> *)rows {
    NSMutableArray *lines = [NSMutableArray array];
    for (NSArray<NSString *> *row in rows) {
        NSMutableArray *cells = [NSMutableArray array];
        for (NSString *c in row)
            [cells addObject:[[c stringByReplacingOccurrencesOfString:@"\t" withString:@" "] stringByReplacingOccurrencesOfString:@"\n" withString:@" "]];
        [lines addObject:[cells componentsJoinedByString:@"\t"]];
    }
    return [lines componentsJoinedByString:@"\n"];
}

/* What stands for an attachment in plain text. */
- (NSString *)plainTextOfPart:(SNClipPart *)part {
    if ([part.kind isEqual:SNAttachmentKindTable]) return [SNClip tabbedTextOfRows:part.tableRows ?: @[]];
    if ([part.kind isEqual:SNAttachmentKindFile]) return part.name ?: @"";
    return @"";
}

- (NSString *)plainText {
    NSMutableString *out = [NSMutableString string];
    NSString *s = _text.string;
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == SNObjectCharacter) [out appendString:[self plainTextOfPart:[self partAt:i]]];
        else [out appendFormat:@"%C", c];
    }
    return out;
}

- (NSString *)HTMLOfPart:(SNClipPart *)part {
    if ([part.kind isEqual:SNAttachmentKindTable]) {
        NSMutableString *h = [NSMutableString stringWithString:@"<table border=\"1\" cellspacing=\"0\" cellpadding=\"4\">"];
        for (NSArray<NSString *> *row in part.tableRows) {
            [h appendString:@"<tr>"];
            for (NSString *c in row)
                [h appendFormat:@"<td>%@</td>", [SNEscapeHTML(c) stringByReplacingOccurrencesOfString:@"\n" withString:@"<br>"]];
            [h appendString:@"</tr>"];
        }
        [h appendString:@"</table>"];
        return h;
    }
    if ([part.kind isEqual:SNAttachmentKindImage]) {
        double w = part.width, h = part.height;
        if (w > SNClipHTMLImageWidth) {
            h = h * SNClipHTMLImageWidth / w;
            w = SNClipHTMLImageWidth;
        }
        NSString *size = w > 0 && h > 0 ? [NSString stringWithFormat:@" width=\"%.0f\" height=\"%.0f\"", w, h] : @"";
        return [NSString stringWithFormat:@"<img src=\"data:%@;base64,%@\"%@ alt=\"\">", part.type ?: @"image/png",
                                          [part.data base64EncodedStringWithOptions:0], size];
    }
    return SNEscapeHTML(part.name ?: @"");
}

/* A paragraph's characters, formatted. */
- (NSString *)HTMLOfRange:(NSRange)range {
    NSMutableString *h = [NSMutableString string];
    NSString *s = _text.string;
    NSUInteger i = range.location;
    while (i < NSMaxRange(range)) {
        NSRange run;
        NSDictionary *a = [_text attributesAtIndex:i effectiveRange:&run];
        run = NSMakeRange(i, MIN(NSMaxRange(run), NSMaxRange(range)) - i);
        NSMutableString *piece = [NSMutableString string];
        for (NSUInteger k = run.location; k < NSMaxRange(run); k++) {
            unichar c = [s characterAtIndex:k];
            if (c == SNObjectCharacter) [piece appendString:[self HTMLOfPart:[self partAt:k]]];
            else [piece appendString:SNEscapeHTML([NSString stringWithCharacters:&c length:1])];
        }
        NSString *out = piece;
        if ([a[SNStrikeKey] boolValue]) out = [NSString stringWithFormat:@"<s>%@</s>", out];
        if ([a[SNUnderlineKey] boolValue]) out = [NSString stringWithFormat:@"<u>%@</u>", out];
        if ([a[SNItalicKey] boolValue]) out = [NSString stringWithFormat:@"<i>%@</i>", out];
        if ([a[SNBoldKey] boolValue]) out = [NSString stringWithFormat:@"<b>%@</b>", out];
        if ([a[SNLinkKey] isKindOfClass:[NSString class]]) out = [NSString stringWithFormat:@"<a href=\"%@\">%@</a>", SNEscapeHTML(a[SNLinkKey]), out];
        [h appendString:out];
        i = NSMaxRange(run);
    }
    return h;
}

- (NSAttributedString *)attributedStringForOtherApplications {
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    NSString *s = _text.string;
    NSUInteger i = 0;
    while (i < s.length) {
        NSRange run;
        NSMutableDictionary *a = [[_text attributesAtIndex:i effectiveRange:&run] mutableCopy];
        [a removeObjectForKey:SNAttachmentKey];
        NSDictionary *view = SNViewAttributes(a);
        for (NSUInteger k = run.location; k < NSMaxRange(run); k++) {
            unichar c = [s characterAtIndex:k];
            if (c != SNObjectCharacter) {
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithCharacters:&c length:1] attributes:view]];
                continue;
            }
            SNClipPart *part = [self partAt:k];
            NSTextAttachment *shown = nil;
            if ([part.kind isEqual:SNAttachmentKindImage]) {
                double w = part.width > 0 ? part.width : 200, h = part.height > 0 ? part.height : 150;
                if (w > SNClipHTMLImageWidth) {
                    h = h * SNClipHTMLImageWidth / w;
                    w = SNClipHTMLImageWidth;
                }
                shown = SNSystemImageAttachment(part.data, part.type, (SNSize){ w, h });
            } else if ([part.kind isEqual:SNAttachmentKindFile]) {
                NSString *name = part.name ?: @"File";
                shown = SNSystemFileAttachment(part.data, name, SNFileDescription(name, part.data.length), 240);
            }
            if (shown) {
                NSMutableAttributedString *one = [[NSAttributedString attributedStringWithAttachment:shown] mutableCopy];
                [one addAttributes:view range:NSMakeRange(0, one.length)];
                [out appendAttributedString:one];
            } else if (part) {
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:[self plainTextOfPart:part] attributes:view]];
            }
        }
        i = NSMaxRange(run);
    }
    return out;
}

- (NSString *)HTML {
    NSMutableString *h = [NSMutableString stringWithString:@"<meta charset=\"utf-8\">"];
    NSString *s = _text.string;
    NSString *list = nil;   /* the list open: ul, ol */
    BOOL mono = NO;         /* a <pre> open */
    NSUInteger start = 0;
    while (start < s.length) {
        NSRange newline = [s rangeOfString:@"\n" options:0 range:NSMakeRange(start, s.length - start)];
        NSUInteger end = newline.location == NSNotFound ? s.length : newline.location;
        NSRange content = NSMakeRange(start, end - start);
        /* A paragraph's formatting is its newline's (the last character's
           when it has none). */
        NSUInteger says = newline.location != NSNotFound ? newline.location : end - 1;
        NSDictionary *p = [_text attributesAtIndex:says effectiveRange:NULL];
        NSString *listKind = p[SNListKey];
        NSString *wantList = !listKind ? nil : [listKind isEqual:SNListNumber] ? @"ol" : @"ul";
        BOOL wantMono = [p[SNStyleKey] isEqual:SNStyleMono];
        if (mono && !wantMono) [h appendString:@"</pre>"];
        if (list && ![list isEqual:wantList]) [h appendFormat:@"</%@>", list];
        if (wantList && ![list isEqual:wantList]) [h appendFormat:@"<%@>", wantList];
        if (wantMono && !mono) [h appendString:@"<pre>"];
        list = wantList;
        mono = wantMono;
        NSString *inner = [self HTMLOfRange:content];
        if (wantMono) {
            [h appendFormat:@"%@\n", inner];
        } else {
            NSString *style = p[SNStyleKey];
            NSString *tag = wantList ? @"li" : [style isEqual:SNStyleTitle] ? @"h1" : [style isEqual:SNStyleHeading] ? @"h2" : [style isEqual:SNStyleSubheading] ? @"h3" : @"p";
            if ([listKind isEqual:SNListCheck]) inner = [([p[SNCheckedKey] boolValue] ? @"\u2611 " : @"\u2610 ") stringByAppendingString:inner];
            SNClipPart *alone = content.length == 1 && [s characterAtIndex:content.location] == SNObjectCharacter ? [self partAt:content.location] : nil;
            NSString *block = alone && !wantList && [alone.kind isEqual:SNAttachmentKindTable] ? inner
                            : [NSString stringWithFormat:@"<%@>%@</%@>", tag, inner.length ? inner : @"<br>", tag];
            if ([p[SNQuoteKey] boolValue]) block = [NSString stringWithFormat:@"<blockquote>%@</blockquote>", block];
            [h appendString:block];
        }
        if (newline.location == NSNotFound) break;
        start = end + 1;
    }
    if (mono) [h appendString:@"</pre>"];
    if (list) [h appendFormat:@"</%@>", list];
    return h;
}

@end
