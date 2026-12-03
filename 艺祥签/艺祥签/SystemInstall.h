#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 尝试用系统安装服务（LSApplicationWorkspace）直接安装本机 IPA / 已解压的 .app。
/// ipaPath 传签好的 ipa，appPath 传解压出来的 Payload/xxx.app（可为 nil）。
/// 返回 YES 表示已交给系统安装；NO 时通过 err 带回两次尝试的错误详情。
/// 全程 @try 包裹，接口不存在或权限不足都不会抛异常闪退。
BOOL YXQSystemInstall(NSString *ipaPath, NSString *appPath, NSString **err);

#ifdef __cplusplus
}
#endif
