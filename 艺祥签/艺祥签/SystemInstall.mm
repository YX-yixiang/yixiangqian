#import "SystemInstall.h"
#import <objc/message.h>

static NSString *YXQErrorText(NSError *e)
{
    if (e == nil) return @"返回失败但没有错误对象";
    NSMutableString *s = [NSMutableString stringWithFormat:@"%@(%ld) %@", e.domain, (long)e.code, e.localizedDescription ?: @""];
    id underlying = e.userInfo[NSUnderlyingErrorKey];
    if ([underlying isKindOfClass:[NSError class]]) {
        NSError *u = underlying;
        [s appendFormat:@" ← %@(%ld) %@", u.domain, (long)u.code, u.localizedDescription ?: @""];
    }
    return s;
}

/// 单次尝试：把 path 交给系统安装服务
static BOOL YXQTryInstall(NSString *path, NSString *packageType, NSString **reasonOut)
{
    if (path.length == 0) return NO;
    Class cls = NSClassFromString(@"LSApplicationWorkspace");
    if (cls == Nil) {
        if (reasonOut) *reasonOut = @"本机没有 LSApplicationWorkspace";
        return NO;
    }
    id workspace = ((id (*)(id, SEL))objc_msgSend)(cls, sel_registerName("defaultWorkspace"));
    if (workspace == nil) {
        if (reasonOut) *reasonOut = @"defaultWorkspace 返回空";
        return NO;
    }

    NSURL *url = [NSURL fileURLWithPath:path];
    NSMutableDictionary *options = [NSMutableDictionary dictionary];
    if (packageType.length) options[@"PackageType"] = packageType;
    options[@"ApplicationType"] = @"User";
    options[@"IsUserInitiated"] = @YES;

    SEL three = sel_registerName("installApplication:withOptions:error:");
    SEL two   = sel_registerName("installApplication:withOptions:");
    NSError *e = nil;

    if ([workspace respondsToSelector:three]) {
        BOOL ok = ((BOOL (*)(id, SEL, id, id, NSError **))objc_msgSend)(workspace, three, url, options, &e);
        if (!ok && reasonOut) *reasonOut = YXQErrorText(e);
        return ok;
    }
    if ([workspace respondsToSelector:two]) {
        BOOL ok = ((BOOL (*)(id, SEL, id, id))objc_msgSend)(workspace, two, url, options);
        if (!ok && reasonOut) *reasonOut = @"两参版本返回失败（无错误对象）";
        return ok;
    }
    if (reasonOut) *reasonOut = @"installApplication 选择器不可用";
    return NO;
}

BOOL YXQSystemInstall(NSString *ipaPath, NSString *appPath, NSString **err)
{
    if (ipaPath.length == 0 && appPath.length == 0) {
        if (err) *err = @"安装包路径为空";
        return NO;
    }

    NSMutableArray<NSString *> *notes = [NSMutableArray array];
    BOOL ok = NO;

    @try {
        // 1) 先按 ipa 交（PackageType=Developer）
        NSString *r1 = nil;
        ok = YXQTryInstall(ipaPath, @"Developer", &r1);
        if (!ok && r1) [notes addObject:[NSString stringWithFormat:@"ipa: %@", r1]];

        // 2) 再按解压出来的 .app 目录交（轻松签的 installByPath:isAppDir: 就是这条路）
        if (!ok && appPath.length > 0) {
            NSString *r2 = nil;
            ok = YXQTryInstall(appPath, nil, &r2);
            if (!ok && r2) [notes addObject:[NSString stringWithFormat:@"app: %@", r2]];
        }
    } @catch (NSException *ex) {
        ok = NO;
        [notes addObject:[NSString stringWithFormat:@"异常 %@: %@", ex.name, ex.reason ?: @""]];
    }

    if (!ok && err) {
        *err = notes.count ? [notes componentsJoinedByString:@"；"] : @"未知原因";
    }
    return ok;
}
