// What is copied out of a note, or pasted into one: a piece of rich text
// (TopoText's attributes, SNRichText.h) and what its attachment characters
// stand for, carried whole (an image's data, a table's, a file's), apart
// from any note.
//
// It is said as each kind of reader wants it: SimpleNotes' own (the whole
// of it, -archive), HTML (formatting, tables, images inline), plain text
// (a table's rows a line each, its cells apart by tabs), a table's rows (a
// spreadsheet's tab-separated text) when it is one table, an image's data
// when it is one image. And made from what other applications put on a
// pasteboard (+clipFromPasteboardContents:): a table, an image, or nothing
// (left to the text view: rich text, plain text). SNClipboard (one for each
// system) reads and writes a pasteboard; SNTextBinding makes a clip of the
// text, and pastes one into it.

#pragma once
#import <Foundation/Foundation.h>

@class TTTable;

NS_ASSUME_NONNULL_BEGIN

// A pasteboard's contents, as SNClipboard reads them for a clip: each kind
// there (nil: none), by these keys.
FOUNDATION_EXPORT NSString * const SNClipContentArchive;   // NSData: SimpleNotes' own
FOUNDATION_EXPORT NSString * const SNClipContentHTML;      // NSString
FOUNDATION_EXPORT NSString * const SNClipContentTabbed;    // NSString: tab-separated values
FOUNDATION_EXPORT NSString * const SNClipContentString;    // NSString: plain text
FOUNDATION_EXPORT NSString * const SNClipContentImage;     // NSData: an image (PNG, TIFF, JPEG...)

// SimpleNotes' own pasteboard type (a UTI on Apple's systems).
FOUNDATION_EXPORT NSString * const SNClipPasteboardType;   // @"io.github.ashalkhakov.simplenotes.clip"

// What an attachment character stands for.
@interface SNClipPart : NSObject
@property (nonatomic, copy) NSString *kind;            // SNAttachmentKind...
@property (nonatomic, copy, nullable) NSString *type;  // MIME
@property (nonatomic, copy, nullable) NSString *name;  // a file's
@property (nonatomic, copy) NSData *data;
@property (nonatomic) double width, height;            // an image's, in pixels
// A table's rows, as its cells' plain text; nil: not a table.
- (nullable NSArray<NSArray<NSString *> *> *)tableRows;
@end

@interface SNClip : NSObject
// The text: each attachment character's SNAttachmentKey a key of parts.
@property (nonatomic, readonly, copy) NSAttributedString *text;
@property (nonatomic, readonly, copy) NSDictionary<NSString *, SNClipPart *> *parts;
// Formatted as it was in a note (copied from one): pasted so. NO: only its
// attachments are its own, the rest formatted as where it is pasted.
@property (nonatomic, readonly, getter=isFormatted) BOOL formatted;

- (instancetype)initWithText:(NSAttributedString *)text parts:(NSDictionary<NSString *, SNClipPart *> *)parts formatted:(BOOL)formatted NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

#pragma mark Made from

// What -archive wrote; nil: not that.
+ (nullable instancetype)clipWithArchive:(NSData *)data;
// One table, its cells' text formatted as it is (a note's table copied).
+ (instancetype)clipWithTable:(TTTable *)table;
// One table of these rows (each its cells' text); nil: none, or no cells.
+ (nullable instancetype)clipWithTableRows:(NSArray<NSArray<NSString *> *> *)rows;
// One image, made as a note keeps one (SNImageDataForAttachment); nil:
// not an image.
+ (nullable instancetype)clipWithImageData:(NSData *)data;
// What a pasteboard has, taken as SimpleNotes takes it: its own clip; HTML
// that is one table and nothing else (a spreadsheet's, a web page's, a
// note's in another application); tab-separated values; an image, when
// there is no text with it (or only its address); plain text that is one
// GFM table or a grid apart by tabs. nil: none of these, for the text view
// to paste as it does.
+ (nullable instancetype)clipFromPasteboardContents:(NSDictionary<NSString *, id> *)contents;

#pragma mark Said as

// The whole of it, for SimpleNotes (+clipWithArchive:).
- (NSData *)archive;
// The text as HTML: paragraphs, headings, lists, quotes, monospaced lines,
// bold and the rest, links; a table as a table, an image inline (its data
// in the page), a file as its name.
- (NSString *)HTML;
// The text: a table's rows a line each (its cells apart by tabs), a file's
// name, an image nothing.
- (NSString *)plainText;
// As a text view shows it, for rich text (RTF, RTFD): an image and a file
// as attachments with their data, a table's rows as lines of tabbed text.
- (NSAttributedString *)attributedStringForOtherApplications;
// When it is one table and nothing else: its rows; else nil.
- (nullable NSArray<NSArray<NSString *> *> *)onlyTableRows;
// Those rows as tab-separated values (a spreadsheet's).
+ (NSString *)tabbedTextOfRows:(NSArray<NSArray<NSString *> *> *)rows;
// When it is one image and nothing else: it; else nil.
- (nullable SNClipPart *)onlyImage;

#pragma mark Tables in others' text

// A table's rows in HTML that is that table and nothing else that shows
// (no text around it, no second table); nil: not that.
+ (nullable NSArray<NSArray<NSString *> *> *)tableRowsOfHTML:(NSString *)html;
// A grid of tab-separated values: each line a row, the same number of
// tabs in each, at least one. Strict for plain text: two lines or more,
// not every one begun by a tab (as indented code is); not for a
// spreadsheet's own type. nil: not that.
+ (nullable NSArray<NSArray<NSString *> *> *)tableRowsOfTabbedText:(NSString *)text strict:(BOOL)strict;
@end

NS_ASSUME_NONNULL_END
