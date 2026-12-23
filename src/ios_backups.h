#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>

bool PCBackupConfigured();
NSString* PCBackupStatus();
void PCBackupRequest(NSURL* folder, bool disconnect, void (^completion)(void));
#endif
void PCBackupStart();
