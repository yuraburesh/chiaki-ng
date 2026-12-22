#import <AVFoundation/AVFoundation.h>
#import "macMicPermission.h"

static void mediaPermission(AVMediaType type, MacMicPermissionCb cb, void *user) {

    switch ([AVCaptureDevice authorizationStatusForMediaType:type])
    {
        case AVAuthorizationStatusAuthorized:
            cb(AUTHORIZED, user);
            break;
        case AVAuthorizationStatusNotDetermined:
            // The system asks the user once and remembers the answer.
            [AVCaptureDevice requestAccessForMediaType:type completionHandler:^(BOOL granted) {
                cb(granted ? AUTHORIZED : DENIED, user);
            }];
            break;
        case AVAuthorizationStatusDenied:
            // The user has previously denied access.
            cb(DENIED, user);
            break;
        case AVAuthorizationStatusRestricted:
            // The user can't grant access due to restrictions.
            cb(RESTRICTED, user);
            break;
    }
}

void macMicPermission(MacMicPermissionCb cb, void *user) {
    mediaPermission(AVMediaTypeAudio, cb, user);
}

void macCameraPermission(MacMicPermissionCb cb, void *user) {
    mediaPermission(AVMediaTypeVideo, cb, user);
}
