#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 尝试用系统安装服务（LSApplicationWorkspace）直接安装本机 IPA。
/// 返回 YES 表示已交给系统安装；NO 时通过 err 带回原因。
/// 整个调用用 @try 包裹，接口不存在或权限不足都不会抛异常闪退。
BOOL YXQSystemInstall(NSString *ipaPath, NSString **err);

#ifdef __cplusplus
}
#endif
