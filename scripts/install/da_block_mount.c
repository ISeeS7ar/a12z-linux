// da_block_mount (macOS): refuse every new DiskArbitration mount on this Mac
// while it runs, except a volume with the name given in ALLOW_VOLNAME.
//
// Purpose: when the iPad's whole NVMe namespace is attached to the Mac as a
// USB disk, macOS would otherwise try to mount the iPadOS volumes. A refused
// mount is never mounted (and so never repaired or written by macOS).
// Note: macOS still runs a read-only "fsck_apfs -q" on them; that is a check
// only and was harmless for the author.
//
// While this runs NO other disk (USB stick, disk image) mounts on this Mac
// either. Stop it with Ctrl-C when done.
//
//   ALLOW_VOLNAME=Linux ./da_block_mount
//
// Every request is logged as "mount request <bsd> (<volume name>) -> DENIED|ok".
//
// Build: clang -framework DiskArbitration -framework CoreFoundation -o da_block_mount da_block_mount.c
#include <DiskArbitration/DiskArbitration.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static DADissenterRef approve(DADiskRef disk, void *ctx) {
    const char *bsd = DADiskGetBSDName(disk);
    CFDictionaryRef d = DADiskCopyDescription(disk);
    int block = 1;
    char vol[256] = "";
    const char *allow = getenv("ALLOW_VOLNAME");
    (void)ctx;
    if (d) {
        CFStringRef n = CFDictionaryGetValue(d, kDADiskDescriptionVolumeNameKey);
        if (n) CFStringGetCString(n, vol, sizeof vol, kCFStringEncodingUTF8);
        CFRelease(d);
    }
    if (allow && *allow && !strcmp(vol, allow)) block = 0;
    printf("mount request %s (%s) -> %s\n", bsd ? bsd : "?", vol, block ? "DENIED" : "ok");
    fflush(stdout);
    return block ? DADissenterCreate(kCFAllocatorDefault, kDAReturnNotPermitted,
                                     CFSTR("da_block_mount: no mounts")) : NULL;
}

int main(void) {
    DASessionRef s = DASessionCreate(kCFAllocatorDefault);
    DARegisterDiskMountApprovalCallback(s, NULL, approve, NULL);
    DASessionScheduleWithRunLoop(s, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    printf("da_block_mount: denying all new mounts%s%s\n",
           getenv("ALLOW_VOLNAME") ? " except volume " : "",
           getenv("ALLOW_VOLNAME") ? getenv("ALLOW_VOLNAME") : "");
    fflush(stdout);
    CFRunLoopRun();
    return 0;
}
