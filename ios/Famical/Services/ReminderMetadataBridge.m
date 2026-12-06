#import "ReminderMetadataBridge.h"

#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface FamicalReminderMetadata ()
@property (nonatomic, copy, readwrite) NSArray<NSString *> *assigneeNames;
@property (nonatomic, assign, readwrite) BOOL isAssignedToCurrentUser;
@property (nonatomic, copy, readwrite) NSArray<NSString *> *hashtags;
@end

@implementation FamicalReminderMetadata
- (instancetype)init {
    self = [super init];
    if (self) {
        _assigneeNames = @[];
        _hashtags = @[];
    }
    return self;
}
@end

@interface FamicalReminderMetadataBridge ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, id> *listCache;
@end

static BOOL FMResponds(id object, SEL selector) {
    if (!object || !selector) return NO;
    @try {
        return [object respondsToSelector:selector];
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static id FMValue(id object, NSString *key) {
    if (!FMResponds(object, @selector(valueForKey:))) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static id FMCallObject(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!FMResponds(object, selector)) return nil;
    @try {
        return ((id (*)(id, SEL))objc_msgSend)(object, selector);
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static BOOL FMCallBool(id object, NSString *selectorName, BOOL *available) {
    SEL selector = NSSelectorFromString(selectorName);
    if (available) *available = FMResponds(object, selector);
    if (!FMResponds(object, selector)) return NO;
    @try {
        return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL FMReadBool(id object, NSString *key, NSString *selectorName, BOOL *available) {
    id value = FMValue(object, key);
    if (FMResponds(value, @selector(boolValue))) {
        if (available) *available = YES;
        @try {
            return [value boolValue];
        } @catch (__unused NSException *exception) {
            return NO;
        }
    }
    return FMCallBool(object, selectorName, available);
}

static id FMIvar(id object, const char *name) {
    if (!object || !name) return nil;
    @try {
        for (Class type = object_getClass(object); type; type = class_getSuperclass(type)) {
            Ivar ivar = class_getInstanceVariable(type, name);
            if (ivar) return object_getIvar(object, ivar);
        }
    } @catch (__unused NSException *exception) {
        return nil;
    }
    return nil;
}

static BOOL FMIsInstanceOfNamedClass(id object, NSString *className) {
    if (!object || className.length == 0) return NO;
    @try {
        Class type = NSClassFromString(className);
        return type && FMResponds(object, @selector(isKindOfClass:)) &&
            [object isKindOfClass:type];
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static NSArray *FMObjects(id value) {
    @try {
        if ([value isKindOfClass:[NSArray class]]) return value;
        if ([value isKindOfClass:[NSSet class]]) return [value allObjects];
        if ([value isKindOfClass:[NSOrderedSet class]]) return [value array];
        return value ? @[value] : @[];
    } @catch (__unused NSException *exception) {
        return @[];
    }
}

static NSString *FMString(id value) {
    @try {
        if ([value isKindOfClass:[NSString class]]) {
            NSString *trimmed = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            return trimmed.length ? trimmed : nil;
        }
        return nil;
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static void FMAppendUnique(NSMutableArray<NSString *> *items, NSString *value) {
    NSString *clean = FMString(value);
    if (!clean) return;
    for (NSString *existing in items) {
        if ([existing caseInsensitiveCompare:clean] == NSOrderedSame) return;
    }
    [items addObject:clean];
}

static void FMAppendPropertyString(id object, NSString *key, NSMutableArray<NSString *> *items) {
    FMAppendUnique(items, FMString(FMValue(object, key)));
}

static void FMAppendShareeNames(id sharee, NSMutableArray<NSString *> *names) {
    for (NSString *key in @[@"displayName", @"formattedName", @"shortName", @"firstName",
                            @"lastName", @"nickname", @"address"]) {
        FMAppendPropertyString(sharee, key, names);
    }
    NSString *address = FMString(FMValue(sharee, @"address"));
    if ([address.lowercaseString hasPrefix:@"mailto:"]) {
        NSString *rawAddress = [address substringFromIndex:7];
        FMAppendUnique(names, rawAddress);
        NSString *localPart = [[rawAddress componentsSeparatedByString:@"@"] firstObject];
        FMAppendUnique(names, localPart);
    } else if (address.length) {
        NSString *localPart = [[address componentsSeparatedByString:@"@"] firstObject];
        FMAppendUnique(names, localPart);
    }
}

static NSString *FMIdentifierString(id value) {
    if ([value isKindOfClass:[NSString class]]) return FMString(value);
    NSString *stringRepresentation = FMString(FMCallObject(value, @"stringRepresentation"));
    if (stringRepresentation.length) return stringRepresentation;
    NSString *uuidString = FMString(FMCallObject(value, @"UUIDString"));
    if (uuidString.length) return uuidString;
    id uuid = FMCallObject(value, @"uuid");
    if ([uuid isKindOfClass:[NSString class]]) return FMString(uuid);
    return FMString(FMCallObject(uuid, @"UUIDString"));
}

static NSSet<NSString *> *FMIdentifierVariants(id value) {
    NSMutableSet<NSString *> *variants = [NSMutableSet set];
    NSString *direct = FMString(value);
    if (direct.length) [variants addObject:direct.lowercaseString];
    NSString *representation = FMIdentifierString(value);
    if (representation.length) [variants addObject:representation.lowercaseString];
    id uuid = FMCallObject(value, @"uuid");
    NSString *uuidString = FMString(FMCallObject(uuid, @"UUIDString"));
    if (uuidString.length) [variants addObject:uuidString.lowercaseString];
    NSString *directUUID = FMString(FMCallObject(value, @"UUIDString"));
    if (directUUID.length) [variants addObject:directUUID.lowercaseString];
    return variants;
}

static BOOL FMIdentifiersMatch(id left, id right) {
    if (!left || !right) return NO;
    @try {
        if ([left isEqual:right]) return YES;
    } @catch (__unused NSException *exception) {
    }
    return [FMIdentifierVariants(left) intersectsSet:FMIdentifierVariants(right)];
}

static BOOL FMSetContainsString(NSSet<NSString *> *set, NSString *value) {
    NSString *clean = FMString(value);
    return clean && [set containsObject:clean.lowercaseString];
}

static id FMFetchObject(id store, NSString *selectorName, id objectID) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!store || !objectID || !FMResponds(store, selector)) return nil;
    @try {
        NSError *error = nil;
        return ((id (*)(id, SEL, id, NSError **))objc_msgSend)(store, selector, objectID, &error);
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static void FMCollectHashtags(id reminder, NSMutableArray<NSString *> *hashtags) {
    id value = FMValue(reminder, @"hashtags");
    for (id tag in FMObjects(value)) {
        FMAppendUnique(hashtags, FMString(FMValue(tag, @"name")));
    }
}

@implementation FamicalReminderMetadataBridge

- (instancetype)init {
    self = [super init];
    if (self) _listCache = [NSMutableDictionary dictionary];
    return self;
}

- (FamicalReminderMetadata *)metadataForReminder:(EKReminder *)reminder {
    FamicalReminderMetadata *metadata = [[FamicalReminderMetadata alloc] init];
    if (!reminder) return metadata;

    NSMutableArray<NSString *> *names = [NSMutableArray array];
    NSMutableArray<NSString *> *hashtags = [NSMutableArray array];
    BOOL assignedToCurrentUser = NO;
    id backingObject = nil;
    id remReminder = nil;

    @try {
        for (id participant in FMObjects(FMCallObject(reminder, @"attendees"))) {
            FMAppendUnique(names, FMString(FMCallObject(participant, @"name")));
            if (FMCallBool(participant, @"isCurrentUser", NULL)) assignedToCurrentUser = YES;
        }

        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            @try {
                if (!NSClassFromString(@"REMReminder")) {
                    dlopen("/System/Library/PrivateFrameworks/ReminderKit.framework/ReminderKit", RTLD_LAZY);
                }
            } @catch (__unused NSException *exception) {}
        });

        backingObject = FMCallObject(reminder, @"backingObject");
        remReminder = FMIsInstanceOfNamedClass(backingObject, @"REMReminder")
            ? backingObject : FMIvar(backingObject, "_remObject");
        if (!FMIsInstanceOfNamedClass(remReminder, @"REMReminder")) remReminder = nil;

        if (remReminder) {
            id remStore = FMIvar(remReminder, "_store");
            if (!remStore) remStore = FMCallObject(remReminder, @"store");

            id assignmentContext = FMCallObject(remReminder, @"assignmentContext");
            if (!assignmentContext) assignmentContext = FMValue(remReminder, @"assignmentContext");
            id assignment = FMCallObject(assignmentContext, @"currentAssignment");
            if (!assignment) assignment = FMValue(assignmentContext, @"currentAssignment");

            id reminderObjectID = FMCallObject(remReminder, @"objectID");
            if (!reminderObjectID) reminderObjectID = FMValue(remReminder, @"objectID");
            if (!assignment && remStore && reminderObjectID) {
                id hydratedReminder = FMFetchObject(remStore, @"fetchReminderWithObjectID:error:", reminderObjectID);
                if (hydratedReminder) {
                    remReminder = hydratedReminder;
                    assignmentContext = FMCallObject(remReminder, @"assignmentContext");
                    if (!assignmentContext) assignmentContext = FMValue(remReminder, @"assignmentContext");
                    assignment = FMCallObject(assignmentContext, @"currentAssignment");
                    if (!assignment) assignment = FMValue(assignmentContext, @"currentAssignment");
                }
            }

            if (!assignment && !assignmentContext) {
                id assignments = FMValue(remReminder, @"assignments");
                NSDate *latestDate = nil;
                for (id candidate in FMObjects(assignments)) {
                    id assigneeID = FMCallObject(candidate, @"assigneeID");
                    if (!assigneeID) assigneeID = FMValue(candidate, @"assigneeID");
                    if (!assigneeID) continue;
                    NSDate *assignedDate = FMCallObject(candidate, @"assignedDate");
                    if (![assignedDate isKindOfClass:[NSDate class]]) assignedDate = FMValue(candidate, @"assignedDate");
                    if (!assignment || ([assignedDate isKindOfClass:[NSDate class]] &&
                                        (!latestDate || [assignedDate compare:latestDate] == NSOrderedDescending))) {
                        assignment = candidate;
                        latestDate = [assignedDate isKindOfClass:[NSDate class]] ? assignedDate : nil;
                    }
                }
            }

            id assigneeID = FMCallObject(assignment, @"assigneeID");
            if (!assigneeID) assigneeID = FMValue(assignment, @"assigneeID");
            if (assigneeID) {
                id remList = FMCallObject(remReminder, @"list");
                if (!remList) remList = FMValue(remReminder, @"list");
                if (!remList) {
                    id calendar = FMCallObject(reminder, @"calendar");
                    if (!calendar) calendar = FMValue(reminder, @"calendar");
                    id calendarBacking = FMCallObject(calendar, @"backingObject");
                    remList = FMIvar(calendarBacking, "_remObject");
                }

                id listID = FMCallObject(remReminder, @"listID");
                if (!listID) listID = FMValue(remReminder, @"listID");
                if (!listID) listID = FMCallObject(remList, @"objectID");
                if (!listID) listID = FMValue(remList, @"objectID");
                NSString *cacheKey = FMIdentifierString(listID);
                if (!cacheKey.length && remList) cacheKey = [NSString stringWithFormat:@"%p", remList];
                id cachedList = cacheKey.length ? self.listCache[cacheKey] : nil;
                if (cachedList) remList = cachedList;

                id shareeContext = FMCallObject(remList, @"shareeContext");
                if (!shareeContext) shareeContext = FMValue(remList, @"shareeContext");
                id contextualSharees = FMCallObject(shareeContext, @"sharees");
                if (!contextualSharees) contextualSharees = FMValue(shareeContext, @"sharees");
                id listedSharees = FMValue(remList, @"sharees");
                BOOL hasSharees = FMObjects(contextualSharees).count > 0 || FMObjects(listedSharees).count > 0;
                if (!cachedList && !hasSharees && remStore && listID) {
                    id hydratedList = FMFetchObject(remStore, @"fetchListWithObjectID:error:", listID);
                    if (hydratedList) {
                        remList = hydratedList;
                        if (cacheKey.length) self.listCache[cacheKey] = hydratedList;
                        shareeContext = FMCallObject(remList, @"shareeContext");
                        if (!shareeContext) shareeContext = FMValue(remList, @"shareeContext");
                        contextualSharees = FMCallObject(shareeContext, @"sharees");
                        if (!contextualSharees) contextualSharees = FMValue(shareeContext, @"sharees");
                        listedSharees = FMValue(remList, @"sharees");
                    }
                } else if (cacheKey.length && !cachedList && remList) {
                    self.listCache[cacheKey] = remList;
                }

                NSMutableArray *candidates = [NSMutableArray array];
                [candidates addObjectsFromArray:FMObjects(contextualSharees)];
                id sharedOwner = FMCallObject(shareeContext, @"sharedOwner");
                if (!sharedOwner) sharedOwner = FMValue(shareeContext, @"sharedOwner");
                if (sharedOwner) [candidates addObject:sharedOwner];
                [candidates addObjectsFromArray:FMObjects(listedSharees)];

                NSMutableArray *matchedSharees = [NSMutableArray array];
                for (id sharee in candidates) {
                    id objectID = FMCallObject(sharee, @"objectID");
                    if (!objectID) objectID = FMValue(sharee, @"objectID");
                    id remObjectID = FMIvar(sharee, "_remObjectID");
                    if (!remObjectID) remObjectID = FMValue(sharee, @"remObjectID");
                    if (FMIdentifiersMatch(assigneeID, objectID) || FMIdentifiersMatch(assigneeID, remObjectID)) {
                        [matchedSharees addObject:sharee];
                        FMAppendShareeNames(sharee, names);
                    }
                }

                id sharedOwnerID = FMValue(remList, @"sharedOwnerID");
                if (FMIdentifiersMatch(assigneeID, sharedOwnerID)) {
                    for (NSString *key in @[@"formattedSharedOwnerName", @"sharedOwnerName", @"sharedOwnerAddress"]) {
                        FMAppendPropertyString(remList, key, names);
                    }
                }
                if (FMIdentifiersMatch(assigneeID, FMCallObject(sharedOwner, @"objectID"))) {
                    for (NSString *key in @[@"formattedSharedOwnerName", @"sharedOwnerName", @"sharedOwnerAddress"]) {
                        FMAppendPropertyString(remList, key, names);
                    }
                }

                BOOL ownedByMeAvailable = NO;
                BOOL ownedByMe = FMReadBool(remList, @"isOwnedByMe", @"isOwnedByMe", &ownedByMeAvailable);
                BOOL sharedToMeAvailable = NO;
                BOOL sharedToMe = FMReadBool(remList, @"isSharedToMe", @"isSharedToMe", &sharedToMeAvailable);
                if ((ownedByMe || (sharedToMeAvailable && !sharedToMe)) &&
                    (FMIdentifiersMatch(assigneeID, sharedOwnerID) ||
                     FMIdentifiersMatch(assigneeID, FMCallObject(sharedOwner, @"objectID")))) {
                    assignedToCurrentUser = YES;
                }

                NSString *currentParticipantID = FMString(FMValue(remList, @"currentUserShareParticipantID"));
                NSMutableSet<NSString *> *currentUserIDs = [FMIdentifierVariants(assigneeID) mutableCopy];
                for (id sharee in matchedSharees) {
                    id objectID = FMCallObject(sharee, @"objectID");
                    if (!objectID) objectID = FMValue(sharee, @"objectID");
                    [currentUserIDs unionSet:FMIdentifierVariants(objectID)];
                    id remObjectID = FMIvar(sharee, "_remObjectID");
                    if (!remObjectID) remObjectID = FMValue(sharee, @"remObjectID");
                    [currentUserIDs unionSet:FMIdentifierVariants(remObjectID)];
                    for (NSString *key in @[@"address", @"externalIdentifierForMarkedForDeletionObject"]) {
                        id rawCandidate = FMValue(sharee, key);
                        [currentUserIDs unionSet:FMIdentifierVariants(rawCandidate)];
                        NSString *candidate = FMString(rawCandidate);
                        if (candidate.length) [currentUserIDs addObject:candidate.lowercaseString];
                    }
                }
                if (FMSetContainsString(currentUserIDs, currentParticipantID)) assignedToCurrentUser = YES;

                BOOL isSharedToMe = FMReadBool(remList, @"isSharedToMe", @"isSharedToMe", NULL);
                id nonOwnerSharees = FMCallObject(shareeContext, @"shareesExcludingOwner");
                if (!nonOwnerSharees) nonOwnerSharees = FMValue(shareeContext, @"shareesExcludingOwner");
                NSArray *nonOwners = FMObjects(nonOwnerSharees);
                if (isSharedToMe && nonOwners.count == 1) {
                    id soleSharee = nonOwners.firstObject;
                    id soleID = FMCallObject(soleSharee, @"objectID");
                    if (!soleID) soleID = FMValue(soleSharee, @"objectID");
                    if (FMIdentifiersMatch(assigneeID, soleID)) assignedToCurrentUser = YES;
                }
            }
        }

        FMCollectHashtags(remReminder ?: backingObject, hashtags);
    } @catch (__unused NSException *exception) {
    }

    metadata.assigneeNames = names;
    metadata.isAssignedToCurrentUser = assignedToCurrentUser;
    metadata.hashtags = hashtags;
    return metadata;
}

@end
