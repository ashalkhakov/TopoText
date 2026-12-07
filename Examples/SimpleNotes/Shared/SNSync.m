#import "SNSync.h"
#import "SNModel.h"
#import "SNNotes.h"

@implementation SNSync {
    __weak id<SNSyncParty> _party;
    /* Whom the sync running is with, in its status (nil: the server). */
    NSString *_syncingWith;
    /* A sync asked for while one ran: what changed meanwhile, sent after. */
    BOOL _syncAgain;
    NSTimer *_timer;
}

- (instancetype)initWithEngine:(ODataSyncEngine *)engine party:(id<SNSyncParty>)party {
    if (!(self = [super init])) return nil;
    _engine = engine;
    _party = party;
    return self;
}

- (void)dealloc {
    [_timer invalidate];
}

#pragma mark the server

- (void)setServiceRoot:(NSURL *)serviceRoot {
    if ([serviceRoot isEqual:_serviceRoot]) return;
    for (ODataSyncRemote *r in _engine.remotes) [_engine removeRemote:r];
    _serviceRoot = [serviceRoot copy];
    if (_serviceRoot) {
        ODataSyncRemote *remote = [ODataSyncRemote remoteWithServiceRoot:_serviceRoot];
        if (_transport) remote.transport = _transport;
        if (_configuration) remote.configuration = _configuration;
        [_engine addRemote:remote];
    }
    [_party say:_serviceRoot ? [NSString stringWithFormat:@"Syncs with %@.", _serviceRoot.host] : @"On this device only." synced:NO];
}

- (void)setTransport:(id<ODataTransport>)transport {
    _transport = transport;
    for (ODataSyncRemote *r in _engine.remotes) r.transport = transport;
}

- (void)setConfiguration:(ODataConfiguration *)configuration {
    _configuration = configuration;
    for (ODataSyncRemote *r in _engine.remotes) if (configuration) r.configuration = configuration;
}

/* The timer holds its target: none (0) lets go of it. */
- (void)setSyncInterval:(NSTimeInterval)syncInterval {
    _syncInterval = syncInterval;
    [_timer invalidate];
    _timer = syncInterval > 0 ? [NSTimer scheduledTimerWithTimeInterval:syncInterval target:self selector:@selector(tick:)
                                                               userInfo:nil repeats:YES] : nil;
}

- (void)tick:(NSTimer *)timer {
    [self sync];
}

- (NSUInteger)pendingCount {
    return _engine.pendingChanges.count;
}

- (ODataSyncRemote *)serverRemote {
    return _serviceRoot ? _engine.remotes.firstObject : nil;
}

- (void)syncSoon {
    if (_serviceRoot && _syncInterval > 0) {
        [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(sync) object:nil];
        [self performSelector:@selector(sync) withObject:nil afterDelay:3];
    }
}

#pragma mark running one

/* After one: the party told, then how it went said. */
- (void)finish:(BOOL)ok result:(ODataSyncResult *)result error:(NSError *)error {
    _syncing = NO;
    _syncingWith = nil;
    id<SNSyncParty> party = _party;
    [party syncDidEnd];
    BOOL again = _syncAgain;
    _syncAgain = NO;
    if (!ok) {
        [party say:[NSString stringWithFormat:@"Not synced: %@ Changes wait here.", error.localizedDescription ?: @"no answer."] synced:NO];
        return;
    }
    _lastSync = [NSDate date];
    BOOL moved = result.downloaded || result.removed || result.uploaded;
    /* Nothing came: nothing here to read again. */
    BOOL came = result.downloaded || result.removed || result.conflicts;
    NSUInteger waiting = [self pendingCount];
    NSString *status = [NSString stringWithFormat:@"Synced %@.", SNDateText(_lastSync)];
    if (waiting) status = [status stringByAppendingFormat:@" %lu change%@ waiting.", (unsigned long)waiting, waiting == 1 ? @"" : @"s"];
    if (_engine.issues.count) status = [status stringByAppendingFormat:@" %lu refused.", (unsigned long)_engine.issues.count];
    if (came) [party say:status synced:moved];
    else [party sayOnly:status];
    if (again) [self sync];
    [party syncDidSettle];
}

/* How far the sync is, in its status: "Sending 3,000 of 25,000 changes…".
   Told on the engine's thread; said on the main one, while it runs. */
- (void)syncEngine:(ODataSyncEngine *)engine didProgress:(ODataSyncProgress *)progress {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_syncing) return;
        NSString *what = nil;
        switch (progress.phase) {
            case ODataSyncPhaseReceiving:
                if (progress.completed) what = [NSString stringWithFormat:@"Receiving changes: %@ so far…", SNCount(progress.completed)];
                break;
            case ODataSyncPhaseSending:
                if (progress.total) what = [NSString stringWithFormat:@"Sending %@ of %@ changes…", SNCount(progress.completed), SNCount(progress.total)];
                break;
            case ODataSyncPhaseMerging:
                if (progress.total) what = [NSString stringWithFormat:@"Merging %@ of %@ notes' text…", SNCount(progress.completed), SNCount(progress.total)];
                break;
        }
        if (!what) return;
        if (self->_syncingWith) what = [NSString stringWithFormat:@"With %@: %@", self->_syncingWith, what];
        [self->_party sayOnly:what];
    });
}

/* The engine's work off this thread (as it wants), then finished on the
   main one: with the server (remote nil), or one remote. */
- (void)runWithRemote:(ODataSyncRemote *)remote {
    ODataSyncEngine *engine = _engine;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *error = nil;
        BOOL ok = remote ? [engine syncWithRemote:remote error:&error] : [engine syncWithError:&error];
        ODataSyncResult *result = engine.lastResult;
        dispatch_async(dispatch_get_main_queue(), ^{
            [self finish:ok result:result error:error];
        });
    });
}

/* The same, waited for on this thread, its run loop turning meanwhile, for
   what answers on it. Done is said from that thread, not through the main
   queue: this may be running in a block of the main queue's, which drains
   no other until it returns. */
- (BOOL)runWaitingWithRemote:(ODataSyncRemote *)remote error:(NSError **)error {
    __block NSError *failure = nil;
    __block BOOL ok = NO;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    ODataSyncEngine *engine = _engine;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *e = nil;
        ok = remote ? [engine syncWithRemote:remote error:&e] : [engine syncWithError:&e];
        failure = e;
        dispatch_semaphore_signal(done);
    });
    while (dispatch_semaphore_wait(done, DISPATCH_TIME_NOW))
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    [self finish:ok result:_engine.lastResult error:failure];
    if (error) *error = failure;
    return ok;
}

#pragma mark with the server

- (void)sync {
    if (!_serviceRoot) return;
    if (_syncing) {
        _syncAgain = YES;
        return;
    }
    [_party syncWillBegin];
    _syncing = YES;
    _syncingWith = nil;
    [_party sayOnly:@"Syncing…"];
    [self runWithRemote:nil];
}

- (BOOL)syncAndWait:(NSError **)error {
    if (_syncing || !_serviceRoot) return NO;
    [_party syncWillBegin];
    _syncing = YES;
    return [self runWaitingWithRemote:nil error:error];
}

- (void)resendAllNotes {
    if (!_serviceRoot || _syncing) return;
    [_party syncWillBegin];
    [_party sayOnly:@"Getting every note ready to send again…"];
    /* What was refused goes again too (a text a server could not take as
       a delta goes as a whole, after a try). */
    for (ODataSyncIssue *issue in _engine.issues) [_engine retryIssue:issue];
    /* Off the main thread: a note at a time, thousands of them. */
    ODataSyncEngine *engine = _engine;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        NSError *error = nil;
        BOOL ok = [engine exchangeAllMergedAttributesWithError:&error];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) [self->_party say:[NSString stringWithFormat:@"Not sent again: %@", error.localizedDescription ?: @"the notes could not be read."] synced:NO];
            else [self sync];
        });
    });
}

#pragma mark with one remote

- (BOOL)syncWithRemote:(ODataSyncRemote *)remote named:(NSString *)name {
    if (_syncing) return NO;
    [_party syncWillBegin];
    _syncing = YES;
    _syncingWith = [name copy];
    [_party sayOnly:[NSString stringWithFormat:@"Syncing with %@…", name]];
    [self runWithRemote:remote];
    return YES;
}

- (BOOL)syncWithRemote:(ODataSyncRemote *)remote andWait:(NSError **)error {
    if (_syncing) return NO;
    [_party syncWillBegin];
    _syncing = YES;
    return [self runWaitingWithRemote:remote error:error];
}

@end
