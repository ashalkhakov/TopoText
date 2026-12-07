#import "SNFolder.h"
#import "SNModel.h"

@implementation SNFolder

+ (instancetype)sn_newNamed:(NSString *)name inContext:(NSManagedObjectContext *)context {
    SNFolder *f = [self sn_newOfEntity:SNFolderEntity inContext:context];
    f.name = name;
    return f;
}

@end
