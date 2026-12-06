#import <EventKit/EventKit.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface FamicalReminderMetadata : NSObject
@property (nonatomic, copy, readonly) NSArray<NSString *> *assigneeNames;
@property (nonatomic, assign, readonly) BOOL isAssignedToCurrentUser;
@property (nonatomic, copy, readonly) NSArray<NSString *> *hashtags;
@end

@interface FamicalReminderMetadataBridge : NSObject
- (FamicalReminderMetadata *)metadataForReminder:(EKReminder *)reminder NS_SWIFT_NAME(metadata(for:));
@end

NS_ASSUME_NONNULL_END
