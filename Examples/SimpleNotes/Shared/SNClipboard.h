// The system's pasteboard, for a note's copy and paste: a clip (SNClip.h)
// written in every kind other applications read, and read from what they
// write. One implementation for each system, which the build picks:
// AppKit/SNClipboard.m (macOS, GNUstep), iOS/SNClipboard.m (UIKit).
//
// A note's text view (SNTextView, SNUndoTextView) asks its delegate, an
// SNClipping, for the clip of its selection when it copies or cuts, and
// hands it the clip the pasteboard has when it pastes; what neither takes
// the view copies and pastes as it does.

#pragma once
#import <Foundation/Foundation.h>

@class SNClip;

NS_ASSUME_NONNULL_BEGIN

@interface SNClipboard : NSObject
// On the general pasteboard: SimpleNotes' own, HTML, RTF (AppKit), plain
// text; a table's tab-separated values when it is one table, an image's
// data when it is one image.
+ (void)writeClip:(SNClip *)clip;
// What the general pasteboard has, as SimpleNotes takes it (+[SNClip
// clipFromPasteboardContents:]); nil: nothing of that, for the view.
+ (nullable SNClip *)readClip;
// Whether it may have one (without reading it: iOS asks the user first).
+ (BOOL)mayHaveClip;
@end

// A note's text view's delegate, for copying and pasting a note's way.
@protocol SNClipping <NSObject>
// The selection's clip; nil: the view's own copy.
- (nullable SNClip *)clipOfSelectionInTextView:(id)textView;
// The clip pasted in place of the selection; NO: not taken (the view
// pastes as it does).
- (BOOL)textView:(id)textView pasteClip:(SNClip *)clip;
@end

NS_ASSUME_NONNULL_END
