// The PC port's optional second destination. Only local saves are enumerated.
// A provider sees one new, uniquely named ZIP per changed snapshot.
#import "ios_backups.h"
#import <CommonCrypto/CommonDigest.h>
#include "save_file.h"
#include "save_paths.h"
#include <zlib.h>

namespace {
NSString* const kName = @"PCBackupFolder";
NSString* const kMark = @"PCBackupBookmark";
NSString* const kStatus = @"PCBackupStatus";
constexpr NSUInteger kLimit = 20, kMaxBytes = 32 * 1024 * 1024;
NSURL* sessionFolder;  // Only touched on Queue(). Keep the exact URL from Files.

dispatch_queue_t Queue() {
  static dispatch_queue_t queue = dispatch_queue_create("pc.save.backups",
      dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
  return queue;
}

NSData* Digest(NSData* bytes) {
  unsigned char hash[CC_SHA256_DIGEST_LENGTH];
  CC_SHA256(bytes.bytes, CC_LONG(bytes.length), hash);
  return [NSData dataWithBytes:hash length:sizeof hash];
}

NSString* Failure(NSString* operation, NSError* error) {
  if (!error) return operation;
  return [NSString stringWithFormat:@"%@ — %@ (%@ %ld)", operation, error.localizedDescription,
          error.domain, long(error.code)];
}

// A small store-only ZIP. Fixed timestamps make the same set of saves byte
// identical. Names come exclusively from the restricted local list below.
NSData* Archive(NSDictionary<NSString*, NSData*>* files) {
  NSMutableData* zip = [NSMutableData data];
  NSMutableData* directory = [NSMutableData data];
  auto u16 = [](NSMutableData* dest, uint16_t v) {
    v = CFSwapInt16HostToLittle(v);
    [dest appendBytes:&v length:2];
  };
  auto u32 = [](NSMutableData* dest, uint32_t v) {
    v = CFSwapInt32HostToLittle(v);
    [dest appendBytes:&v length:4];
  };
  for (NSString* name in [files.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
    NSData* path = [name dataUsingEncoding:NSASCIIStringEncoding];
    NSData* data = files[name];
    uint32_t offset = uint32_t(zip.length);
    uint32_t crc = crc32(0, (const Bytef*)data.bytes, uInt(data.length));
    for (NSMutableData* dest in @[zip, directory]) {
      bool central = dest == directory;
      u32(dest, central ? 0x02014b50 : 0x04034b50);
      if (central) u16(dest, 20);
      u16(dest, 20); u16(dest, 0); u16(dest, 0);
      u16(dest, 0); u16(dest, 33);  // 1980-01-01
      u32(dest, crc); u32(dest, uint32_t(data.length)); u32(dest, uint32_t(data.length));
      u16(dest, uint16_t(path.length)); u16(dest, 0);
      if (central) {
        u16(dest, 0); u16(dest, 0); u16(dest, 0); u32(dest, 0); u32(dest, offset);
      }
      [dest appendData:path];
    }
    [zip appendData:data];
  }
  uint32_t offset = uint32_t(zip.length);
  [zip appendData:directory];
  u32(zip, 0x06054b50); u32(zip, 0);
  u16(zip, uint16_t(files.count)); u16(zip, uint16_t(files.count));
  u32(zip, uint32_t(directory.length)); u32(zip, offset); u16(zip, 0);
  return zip;
}

NSData* Snapshot(NSString** status) {
  const char* home = getenv("XDG_DATA_HOME");
  if (!home || !*home) { *status = @"PC save location unavailable"; return nil; }
  NSString* path = [NSString pathWithComponents:@[@(home), @"gtaiv", @(save_paths::kSavesRel),
      @(save_paths::kGameProfile.data())]];
  NSFileManager* fm = NSFileManager.defaultManager;
  NSError* error = nil;
  NSArray* names = [fm contentsOfDirectoryAtPath:path error:&error];
  if (!names && error.code != NSFileReadNoSuchFileError) {
    *status = Failure(@"Read PC save folder", error);
    return nil;
  }
  NSMutableDictionary* files = [NSMutableDictionary dictionary];
  NSUInteger total = 0;
  bool found = false;
  for (NSString* name in names) {
    bool slot = [name hasPrefix:@"SGTA4"] && name.length == 7 &&
        [name rangeOfString:@"^SGTA4[0-9]{2}$" options:NSRegularExpressionSearch].location == 0;
    if (!slot && ![name isEqualToString:@"ControlMap.dat"]) continue;
    NSString* file = [path stringByAppendingPathComponent:name];
    NSDictionary* attrs = [fm attributesOfItemAtPath:file error:&error];
    if (![attrs.fileType isEqual:NSFileTypeRegular] || !attrs.fileSize || attrs.fileSize > kMaxBytes - total) {
      *status = Failure(@"Check PC save size and type", error);
      return nil;
    }
    NSData* data = [NSData dataWithContentsOfFile:file options:NSDataReadingUncached error:&error];
    NSDictionary* after = [fm attributesOfItemAtPath:file error:nil];
    if (data.length != attrs.fileSize || ![attrs.fileModificationDate isEqual:after.fileModificationDate] ||
        (slot && !save_file::DataEnd((const uint8_t*)data.bytes, uint32_t(data.length)))) {
      *status = Failure(@"Read complete PC save, will retry", error);
      return nil;
    }
    files[name] = data;
    total += data.length;
    found |= slot;
  }
  if (!found) { *status = @"Waiting for a PC save"; return nil; }
  return Archive(files);
}

bool Remember(NSURL* folder) {
  NSData* mark = [folder bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
                 includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
  if (mark) [NSUserDefaults.standardUserDefaults setObject:mark forKey:kMark];
  return mark != nil;
}

// History is scoped to the selected folder. Never enumerate a provider or
// delete an unrecognized file, even if someone reuses an old backup name.
NSString* Upload(NSURL* folder, NSData* zip, bool manual, bool* verified) {
  NSUserDefaults* d = NSUserDefaults.standardUserDefaults;
  NSString* key = [@"PCBackupHistory:" stringByAppendingString:folder.absoluteString];
  NSMutableArray* history = [[d arrayForKey:key] mutableCopy] ?: [NSMutableArray array];
  NSData* digest = Digest(zip);
  bool changed = ![history.lastObject[@"digest"] isEqual:digest];
  if (!changed && !manual && history.count <= kLimit) return nil;
  __block NSError* error = nil;
  __block NSString* failure = nil;
  NSError* coordination = nil;
  NSFileCoordinator* coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
  [coordinator coordinateWritingItemAtURL:folder options:NSFileCoordinatorWritingForMerging
      error:&coordination byAccessor:^(NSURL* root) {
    bool write = changed;
    if (!changed && manual) {
      NSURL* last = [root URLByAppendingPathComponent:history.lastObject[@"name"]];
      write = ![[NSData dataWithContentsOfURL:last] isEqual:zip];
    }
    if (write) {
      NSString* name = [NSString stringWithFormat:@"Liberty-PC-%.0f-%@.zip",
          NSDate.date.timeIntervalSince1970, NSUUID.UUID.UUIDString];
      NSURL* target = [root URLByAppendingPathComponent:name isDirectory:NO];
      if (![zip writeToURL:target options:NSDataWritingWithoutOverwriting error:&error]) {
        failure = Failure(@"Write backup ZIP", error);
        return;
      }
      NSData* copy = [NSData dataWithContentsOfURL:target options:NSDataReadingUncached error:&error];
      if (![zip isEqual:copy]) { failure = Failure(@"Verify backup ZIP", error); return; }
      [history addObject:@{@"name":name, @"digest":digest}];
      [d setObject:history forKey:key];
    }
    *verified = true;
    while (history.count > kLimit) {
      NSDictionary* old = history.firstObject;
      NSString* name = old[@"name"];
      if (![name hasPrefix:@"Liberty-PC-"] || ![name isEqual:name.lastPathComponent]) break;
      NSURL* target = [root URLByAppendingPathComponent:name isDirectory:NO];
      NSData* previous = [NSData dataWithContentsOfURL:target options:NSDataReadingUncached error:&error];
      if (!previous && !([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFileReadNoSuchFileError)) {
        failure = Failure(@"Backup saved, check older ZIP", error);
        return;
      }
      if (previous && [Digest(previous) isEqual:old[@"digest"]] &&
          ![NSFileManager.defaultManager removeItemAtURL:target error:&error]) {
        failure = Failure(@"Backup saved, remove older ZIP", error);
        return;
      }
      [history removeObjectAtIndex:0];
      [d setObject:history forKey:key];
    }
  }];
  if (coordination) return Failure(@"Coordinate backup folder", coordination);
  return failure ?: [NSString stringWithFormat:@"Verified %@ · %lu snapshots",
    [NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle],
    (unsigned long)history.count];
}

void Run(NSURL* picked, bool manual) {
  NSUserDefaults* d = NSUserDefaults.standardUserDefaults;
  if (picked) {
    sessionFolder = picked;
    [d removeObjectForKey:kMark];
    [d setObject:picked.lastPathComponent forKey:kName];
  }
  if (!PCBackupConfigured()) return;
  BOOL stale = NO;
  NSData* mark = [d dataForKey:kMark];
  NSError* error = nil;
  if (!sessionFolder && mark)
    sessionFolder = [NSURL URLByResolvingBookmarkData:mark options:NSURLBookmarkResolutionWithoutUI
      relativeToURL:nil bookmarkDataIsStale:&stale error:&error];
  if (!sessionFolder) {
    [d setObject:Failure(@"Reconnect folder", error) forKey:kStatus];
    return;
  }
  BOOL scoped = [sessionFolder startAccessingSecurityScopedResource];
  @try {
    if (stale) [d removeObjectForKey:kMark];
    bool persistent = (!stale && mark != nil) || Remember(sessionFolder);
    NSString* status = nil;
    NSData* zip = Snapshot(&status);
    bool verified = false;
    if (zip) status = Upload(sessionFolder, zip, manual, &verified);
    if (!persistent && verified) persistent = Remember(sessionFolder);
    if (status) [d setObject:status forKey:kStatus];
  } @finally {
    if (scoped) [sessionFolder stopAccessingSecurityScopedResource];
  }
}
}  // namespace

bool PCBackupConfigured() { return [NSUserDefaults.standardUserDefaults stringForKey:kName] != nil; }

NSString* PCBackupStatus() {
  NSUserDefaults* d = NSUserDefaults.standardUserDefaults;
  if (!PCBackupConfigured()) return @"Optional second copy in Files";
  return [NSString stringWithFormat:@"%@ · %@%@", [d stringForKey:kName], [d stringForKey:kStatus] ?: @"",
      [d dataForKey:kMark] ? @"" : @" · Session only. Reconnect after reopening."];
}

void PCBackupRequest(NSURL* folder, bool disconnect, void (^completion)(void)) {
  dispatch_async(Queue(), ^{
    @autoreleasepool {
      if (disconnect) {
        sessionFolder = nil;
        NSUserDefaults* d = NSUserDefaults.standardUserDefaults;
        for (NSString* key in @[kName, kMark, kStatus]) [d removeObjectForKey:key];
      } else {
        Run(folder, true);
      }
      if (completion) dispatch_async(dispatch_get_main_queue(), completion);
    }
  });
}

void PCBackupStart() {
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    static dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, Queue());
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC, 2 * NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer, ^{ @autoreleasepool { Run(nil, false); } });
    dispatch_resume(timer);
    [NSNotificationCenter.defaultCenter addObserverForName:@"UIApplicationDidEnterBackgroundNotification"
        object:nil queue:nil usingBlock:^(NSNotification*) {
      dispatch_async(Queue(), ^{ @autoreleasepool { Run(nil, false); } });
    }];
  });
}
