// Exercise the same serial queue, folder coordination and ZIP rotation as iOS
// with synthetic files in a fresh local folder. Never touch live save data.
#import "ios_backups.h"
#include "save_paths.h"
#include <cstdio>

#define CHECK(ok) do { if (!(ok)) { NSLog(@"Failed line %d, %@", __LINE__, PCBackupStatus()); return 1; } } while (0)

static void request(NSURL* url, bool disconnect = false) {
  __block BOOL finished = NO;
  PCBackupRequest(url, disconnect, ^{ finished = YES; });
  while (!finished)
    [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
}

int main() {
  @autoreleasepool {
    NSFileManager* fm = NSFileManager.defaultManager;
    NSString* root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    setenv("XDG_DATA_HOME", root.fileSystemRepresentation, 1);
    NSString* saves = [NSString pathWithComponents:@[root, @"gtaiv", @(save_paths::kSavesRel), @(save_paths::kGameProfile.data())]];
    NSString* folder = [root stringByAppendingPathComponent:@"provider"];
    for (NSString* path in @[saves, folder])
      CHECK([fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:nil]);
    NSString* unrelated = [folder stringByAppendingPathComponent:@"other.zip"];
    CHECK([@"keep" writeToFile:unrelated atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    request([NSURL fileURLWithPath:folder isDirectory:YES]);
    CHECK([PCBackupStatus() containsString:@"Waiting"]);
    NSString* slot = [saves stringByAppendingPathComponent:@"SGTA401"];
    NSMutableData* fake = [NSMutableData dataWithLength:0x110];
    memcpy((char*)fake.mutableBytes + 12, "SAVE", 4);
    for (int i = 0; i < 32; ++i) [fake appendBytes:"BLOCK\x09\0\0\0" length:9];
    [fake appendBytes:"\0\0\0\0END" length:8];
    CHECK([fake writeToFile:[saves stringByAppendingPathComponent:@"SGTA402"] atomically:YES]);
    CHECK([fake writeToFile:[saves stringByAppendingPathComponent:@"SGTA401.json"] atomically:YES]);
    for (int i = 0; i < 22; ++i) {
      ((char*)fake.mutableBytes)[0] = i;
      CHECK([fake writeToFile:slot atomically:YES]);
      request(nil);
      CHECK([PCBackupStatus() containsString:@"Verified"]);
    }
    NSArray* before = [fm contentsOfDirectoryAtPath:folder error:nil];
    CHECK(before.count == 21 && [before containsObject:@"other.zip"]);
    request(nil);
    CHECK([[NSSet setWithArray:before] isEqual:[NSSet setWithArray:[fm contentsOfDirectoryAtPath:folder error:nil]]]);
    CHECK([@"incomplete" writeToFile:slot atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    request(nil);
    CHECK([PCBackupStatus() containsString:@"retry"]);
    request(nil, true);
    CHECK(!PCBackupConfigured());
    CHECK([fm contentsOfDirectoryAtPath:folder error:nil].count == 21);
    for (NSString* name in before) {
      if ([name isEqual:@"other.zip"]) continue;
      NSTask* task = [NSTask new];
      task.launchPath = @"/usr/bin/unzip";
      task.arguments = @[@"-tq", [folder stringByAppendingPathComponent:name]];
      [task launch];
      [task waitUntilExit];
      CHECK(task.terminationStatus == 0);
    }
    [fm removeItemAtPath:root error:nil];
  }
}
