#import "SystemInstall.h"
#import <objc/message.h>

BOOL YXQSystemInstall(NSString *ipaPath, NSString **err)
{
    if (ipaPath.length == 0) {
        if (err) *err = @"安装包路径为空";
        return NO;
    }
    BOOL ok = NO;
    NSString *reason = nil;

    @try {
        Class cls = NSClassFromString(@"LSApplicationWorkspace");
        if (cls == Nil) {
            reason = @"本机没有系统安装服务";
        } else {
            id workspace = ((id (*)(id, SEL))objc_msgSend)(cls, sel_registerName("defaultWorkspace"));
            if (workspace == nil) {
                reason = @"取不到系统安装服务";
            } else {
                NSURL *url = [NSURL fileURLWithPath:ipaPath];
                NSDictionary *options = @{ @"PackageType": @"Developer" };
                SEL three = sel_registerName("installApplication:withOptions:error:");
                SEL two   = sel_registerName("installApplication:withOptions:");
                NSError *e = nil;

                if ([workspace respondsToSelector:three]) {
                    ok = ((BOOL (*)(id, SEL, id, id, NSError **))objc_msgSend)(workspace, three, url, options, &e);
                    if (!ok) {
                        reason = e.localizedDescription ?: @"系统安装接口返回失败";
                    }
                } else if ([workspace respondsToSelector:two]) {
                    ok = ((BOOL (*)(id, SEL, id, id))objc_msgSend)(workspace, two, url, options);
                    if (!ok) {
                        reason = @"系统安装接口返回失败";
                    }
                } else {
                    reason = @"系统安装接口不可用";
                }
            }
        }
    } @catch (NSException *ex) {
        ok = NO;
        reason = [NSString stringWithFormat:@"系统安装异常：%@", ex.reason ?: ex.name];
    }

    if (!ok && err) {
        *err = reason ?: @"未知原因";
    }
    return ok;
}
