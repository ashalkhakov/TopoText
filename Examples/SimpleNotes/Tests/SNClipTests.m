// A clip (SNClip.h): tables read from other applications' HTML and text,
// what a pasteboard has taken as SimpleNotes takes it, and a clip said as
// HTML, plain text and its own archive.

#import <XCTest/XCTest.h>
/* AppKit before Core Data (SNTextBindingTests.m says why). */
#import "SNRichText.h"
#import "SNClip.h"
#import "SNAttachment.h"
#import "SNMarkdown.h"

@interface SNClipTests : XCTestCase
@end

/* A small image (8 x 6), as a PNG, made as libpng and ImageIO both read. */
static NSData *SNTestPNG(void) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:8 pixelsHigh:6 bitsPerSample:8 samplesPerPixel:4
                                                                      hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
#ifdef GNUSTEP
    return [rep representationUsingType:NSPNGFileType properties:@{}];
#else
    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
#endif
}

@implementation SNClipTests

- (void)setUp {
#if !TARGET_OS_IPHONE
    [NSApplication sharedApplication]; /* GNUstep: images need the backend */
#endif
}

#pragma mark tables in HTML

- (void)testASpreadsheetsHTMLIsATable {
    NSString *html = @"<meta charset='utf-8'><google-sheets-html-origin><style type=\"text/css\">td{border:1px}</style>"
                     @"<table xmlns=\"http://www.w3.org/1999/xhtml\"><colgroup><col width=\"100\"/></colgroup><tbody>"
                     @"<tr style=\"height:21px;\"><td>Name</td><td>Price</td></tr>\n"
                     @"<tr><td>Tea &amp; milk</td><td>3&nbsp;&euro;</td></tr></tbody></table>";
    XCTAssertEqualObjects([SNClip tableRowsOfHTML:html], (@[ @[ @"Name", @"Price" ], @[ @"Tea & milk", @"3 &euro;" ] ]));
}

- (void)testACellsLinesAndSpansAreKept {
    NSString *html = @"<html><head><title>T</title></head><body>\n<table>"
                     @"<caption>Prices</caption><tr><th colspan=\"2\">Both</th><th>C</th></tr>"
                     @"<tr><td><p>one</p><p>two</p></td><td>a<br>b</td><td>  spaced\n   out  </td></tr></table>\n</body></html>";
    XCTAssertEqualObjects([SNClip tableRowsOfHTML:html], (@[ @[ @"Both", @"", @"C" ], @[ @"one\ntwo", @"a\nb", @"spaced out" ] ]));
}

- (void)testHTMLWithMoreThanATableIsNotOne {
    XCTAssertNil([SNClip tableRowsOfHTML:@"<p>Before</p><table><tr><td>a</td></tr></table>"]);
    XCTAssertNil([SNClip tableRowsOfHTML:@"<table><tr><td>a</td></tr></table><table><tr><td>b</td></tr></table>"]);
    XCTAssertNil([SNClip tableRowsOfHTML:@"<img src=\"x.png\"><table><tr><td>a</td></tr></table>"]);
    XCTAssertNil([SNClip tableRowsOfHTML:@"<p>No table</p>"]);
}

- (void)testWindowsClipboardHTMLHeaderIsSkipped {
    NSString *html = @"Version:0.9\r\nStartHTML:00000097\r\nEndHTML:00000200\r\n<html><body><!--StartFragment--><table><tr><td>x</td><td>y</td></tr></table><!--EndFragment--></body></html>";
    XCTAssertEqualObjects([SNClip tableRowsOfHTML:html], (@[ @[ @"x", @"y" ] ]));
}

#pragma mark tables in text

- (void)testTabbedText {
    XCTAssertEqualObjects([SNClip tableRowsOfTabbedText:@"a\tb\r\nc\td\n" strict:YES], (@[ @[ @"a", @"b" ], @[ @"c", @"d" ] ]));
    XCTAssertEqualObjects([SNClip tableRowsOfTabbedText:@"a\tb" strict:NO], (@[ @[ @"a", @"b" ] ]), @"a spreadsheet's one row");
    XCTAssertNil([SNClip tableRowsOfTabbedText:@"a\tb" strict:YES], @"one line of plain text: not a table");
    XCTAssertNil([SNClip tableRowsOfTabbedText:@"a\tb\nc" strict:YES], @"rows apart");
    XCTAssertNil([SNClip tableRowsOfTabbedText:@"\tif (x)\n\t\ty();" strict:YES]);
    XCTAssertNil([SNClip tableRowsOfTabbedText:@"\tone;\n\ttwo;" strict:YES], @"indented code");
    XCTAssertNotNil([SNClip tableRowsOfTabbedText:@"\ta\nb\tc" strict:YES], @"an empty first cell");
}

- (void)testAMarkdownTable {
    XCTAssertEqualObjects(SNMarkdownTableRows(@"| A | B |\n|---|---|\n| 1 | **2** |\n"), (@[ @[ @"A", @"B" ], @[ @"1", @"2" ] ]));
    XCTAssertNil(SNMarkdownTableRows(@"Text\n| A | B |\n|---|---|"));
    XCTAssertNil(SNMarkdownTableRows(@"| A | B |\nno rule"));
}

#pragma mark a pasteboard's contents

- (void)testWhatAPasteboardHasIsTakenSo {
    NSDictionary *table = @{ SNClipContentHTML: @"<table><tr><td>1</td><td>2</td></tr></table>", SNClipContentString: @"1\t2" };
    XCTAssertEqualObjects([SNClip clipFromPasteboardContents:table].onlyTableRows, (@[ @[ @"1", @"2" ] ]));
    NSDictionary *spreadsheet = @{ SNClipContentTabbed: @"x\ty", SNClipContentString: @"x\ty" };
    XCTAssertEqualObjects([SNClip clipFromPasteboardContents:spreadsheet].onlyTableRows, (@[ @[ @"x", @"y" ] ]));
    NSDictionary *markdown = @{ SNClipContentString: @"| a | b |\n| --- | --- |\n| c | d |" };
    XCTAssertEqualObjects([SNClip clipFromPasteboardContents:markdown].onlyTableRows, (@[ @[ @"a", @"b" ], @[ @"c", @"d" ] ]));
    XCTAssertNil([SNClip clipFromPasteboardContents:@{ SNClipContentString: @"Just words" }], @"left to the text view");
    XCTAssertNil([SNClip clipFromPasteboardContents:(@{ SNClipContentHTML: @"<p>Some <b>rich</b> text</p>", SNClipContentString: @"Some rich text" })]);
}

- (void)testAnImageAloneIsAnImage {
    SNClip *image = [SNClip clipFromPasteboardContents:@{ SNClipContentImage: SNTestPNG() }];
    XCTAssertEqualObjects(image.onlyImage.kind, SNAttachmentKindImage);
    XCTAssertEqual(image.onlyImage.width, 8.0);
    /* A browser's Copy Image: its address beside it. */
    SNClip *browser = [SNClip clipFromPasteboardContents:@{ SNClipContentImage: SNTestPNG(), SNClipContentString: @"https://example.com/a.png",
                                                            SNClipContentHTML: @"<img src=\"https://example.com/a.png\">" }];
    XCTAssertNotNil(browser.onlyImage);
    /* A word processor's copy has a picture of the text too: the text it is. */
    XCTAssertNil([SNClip clipFromPasteboardContents:(@{ SNClipContentImage: SNTestPNG(), SNClipContentString: @"A paragraph of text" })]);
}

#pragma mark said as

- (SNClip *)noteClip {
    unichar c = 0xFFFC;
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"Prices\n" attributes:@{ SNStyleKey: SNStyleHeading }]];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"Tea" attributes:@{ SNBoldKey: @YES, SNListKey: SNListBullet }]];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:@{ SNListKey: SNListBullet }]];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithCharacters:&c length:1] attributes:@{ SNAttachmentKey: @"t" }]];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:@{}]];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithCharacters:&c length:1] attributes:@{ SNAttachmentKey: @"i" }]];
    SNClipPart *table = [SNClip clipWithTableRows:@[ @[ @"a<b", @"c" ] ]].parts.allValues.firstObject;
    SNClipPart *image = [SNClip clipWithImageData:SNTestPNG()].parts.allValues.firstObject;
    return [[SNClip alloc] initWithText:text parts:@{ @"t": table, @"i": image } formatted:YES];
}

/* A note's table copied whole (Copy Table): one table, for another note
   and for other applications. */
- (void)testATableCopiedWhole {
    TTTable *table = [TTTable sn_tableWithRows:@[ @[ @"a", @"b" ], @[ @"c", @"d" ] ]];
    SNClip *clip = [SNClip clipWithArchive:[SNClip clipWithTable:table].archive];
    XCTAssertEqualObjects(clip.onlyTableRows, (@[ @[ @"a", @"b" ], @[ @"c", @"d" ] ]));
    XCTAssertEqualObjects([SNClip tabbedTextOfRows:clip.onlyTableRows], @"a\tb\nc\td");
}

- (void)testItsArchiveIsItWhole {
    SNClip *clip = [self noteClip];
    SNClip *back = [SNClip clipWithArchive:clip.archive];
    XCTAssertEqualObjects(back.text, clip.text);
    XCTAssertTrue(back.formatted);
    XCTAssertEqualObjects(back.parts[@"t"].tableRows, (@[ @[ @"a<b", @"c" ] ]));
    XCTAssertEqualObjects(back.parts[@"i"].data, clip.parts[@"i"].data);
    XCTAssertNil([SNClip clipWithArchive:[@"not one" dataUsingEncoding:NSUTF8StringEncoding]]);
}

- (void)testItsHTML {
    NSString *html = [self noteClip].HTML;
    XCTAssertTrue([html containsString:@"<h2>Prices</h2>"], @"%@", html);
    XCTAssertTrue([html containsString:@"<ul><li><b>Tea</b></li></ul>"], @"%@", html);
    XCTAssertTrue([html containsString:@"<table border=\"1\" cellspacing=\"0\" cellpadding=\"4\"><tr><td>a&lt;b</td><td>c</td></tr></table>"], @"%@", html);
    XCTAssertTrue([html containsString:@"<img src=\"data:image/png;base64,"], @"%@", html);
    /* What it wrote, read back: the table. */
    SNClip *table = [SNClip clipWithTableRows:@[ @[ @"x", @"y" ], @[ @"1", @"2" ] ]];
    XCTAssertEqualObjects([SNClip tableRowsOfHTML:table.HTML], (@[ @[ @"x", @"y" ], @[ @"1", @"2" ] ]));
}

- (void)testItsPlainText {
    XCTAssertEqualObjects([self noteClip].plainText, @"Prices\nTea\na<b\tc\n");
    XCTAssertNil([self noteClip].onlyTableRows);
    XCTAssertNil([self noteClip].onlyImage);
}

- (void)testItsRichTextForOtherApplications {
    NSAttributedString *rich = [self noteClip].attributedStringForOtherApplications;
    XCTAssertTrue([rich.string hasPrefix:@"Prices\nTea\na<b\tc\n"], @"%@", rich.string);
    XCTAssertNotNil([rich attribute:NSAttachmentAttributeName atIndex:rich.length - 1 effectiveRange:NULL], @"the image an attachment");
}

@end
