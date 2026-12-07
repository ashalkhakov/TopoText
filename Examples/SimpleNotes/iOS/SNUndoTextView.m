#import "SNUndoTextView.h"
#import "SNRichText.h"
#import "SNClipboard.h"
#import <objc/runtime.h>

@implementation SNUndoManager

- (void)registerUndoWithTarget:(id)target selector:(SEL)selector object:(id)object {
    if ([target isKindOfClass:[SNTextBinding class]]) [super registerUndoWithTarget:target selector:selector object:object];
}

- (void)registerUndoWithTarget:(id)target handler:(void (^)(id))handler {
    if ([target isKindOfClass:[SNTextBinding class]]) [super registerUndoWithTarget:target handler:handler];
}

- (id)prepareWithInvocationTarget:(id)target {
    return [target isKindOfClass:[SNTextBinding class]] ? [super prepareWithInvocationTarget:target] : nil;
}

@end

@implementation SNUndoTextView {
    SNUndoManager *_undo;
}

- (NSUndoManager *)undoManager {
    if (_followsSuperview && self.superview) return self.superview.undoManager;
    if (!_undo) _undo = [[SNUndoManager alloc] init];
    return _undo;
}

#pragma mark copy and paste

- (id<SNClipping>)clipping {
    id delegate = self.delegate;
    return [delegate conformsToProtocol:@protocol(SNClipping)] ? delegate : nil;
}

- (BOOL)copyClip {
    SNClip *clip = [[self clipping] clipOfSelectionInTextView:self];
    if (!clip) return NO;
    [SNClipboard writeClip:clip];
    return YES;
}

- (void)copy:(id)sender {
    if (![self copyClip]) [super copy:sender];
}

- (void)cut:(id)sender {
    if (self.editable && [self copyClip]) [self deleteBackward];
    else [super cut:sender];
}

- (void)paste:(id)sender {
    id<SNClipping> clipping = [self clipping];
    SNClip *clip = self.editable && clipping ? [SNClipboard readClip] : nil;
    if (clip && [clipping textView:self pasteClip:clip]) return;
    [super paste:sender];
}

/* An image alone on the pasteboard: UITextView would not offer Paste. */
- (BOOL)canPerformAction:(SEL)action withSender:(id)sender {
    if (sel_isEqual(action, @selector(paste:)) && self.editable && [self clipping] && [SNClipboard mayHaveClip]) return YES;
    return [super canPerformAction:action withSender:sender];
}

@end
