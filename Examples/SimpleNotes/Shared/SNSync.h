// A store's syncs, run: with the server (now and then, a little after a
// change, when asked), or with one remote alone (a peer); the store got
// ready first and told after; how far it is, and how it went, said. A
// coordinator: it asks the sync engine to sync and its party (SNNotes) to
// make ready and to take what came, and decides nothing of the notes.
// SNNotes' sync methods pass to it.

#pragma once
#import <Foundation/Foundation.h>
#import <ODataSync/ODataSync.h>

NS_ASSUME_NONNULL_BEGIN

// What a sync asks of the store it syncs (SNNotes).
@protocol SNSyncParty <NSObject>
// Before it: what is open written, what waits saved.
- (void)syncWillBegin;
// After it, before its status is said: what is shown read again, the open
// editors merged, what waited saved.
- (void)syncDidEnd;
// After its status is said, no other sync running: what others saved on
// the store meanwhile shown.
- (void)syncDidSettle;
// The status said: the views to read again (synced), or not.
- (void)say:(NSString *)status synced:(BOOL)synced;
// The status alone (how far a sync is): nothing to read again.
- (void)sayOnly:(NSString *)status;
@end

@interface SNSync : NSObject <ODataSyncDelegate>
- (instancetype)initWithEngine:(ODataSyncEngine *)engine party:(id<SNSyncParty>)party NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property (nonatomic, readonly) ODataSyncEngine *engine;
// SNNotes.h says what each is.
@property (nonatomic, copy, nullable) NSURL *serviceRoot;
@property (nonatomic, strong, nullable) id<ODataTransport> transport;
@property (nonatomic, strong, nullable) ODataConfiguration *configuration;
@property (nonatomic) NSTimeInterval syncInterval;
@property (nonatomic, readonly, getter=isSyncing) BOOL syncing;
@property (nonatomic, readonly, nullable) NSDate *lastSync;
@property (nonatomic, readonly, nullable) ODataSyncRemote *serverRemote;
- (NSUInteger)pendingCount;
- (void)sync;
// A little after a change (a few seconds), when it syncs now and then.
- (void)syncSoon;
- (BOOL)syncAndWait:(NSError **)error;
- (void)resendAllNotes;
- (BOOL)syncWithRemote:(ODataSyncRemote *)remote named:(NSString *)name;
- (BOOL)syncWithRemote:(ODataSyncRemote *)remote andWait:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
