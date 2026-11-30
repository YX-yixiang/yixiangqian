#ifndef ZSIGN_BRIDGE_H
#define ZSIGN_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

#include <stdio.h>

/// 把 zsign 的日志重定向到文件（iOS 上看不到 stdout）
int yxq_log_to(const char *path);
/// 解压 ipa 到目录
int yxq_unzip(const char *zipPath, const char *destDir);
/// 把含 Payload 的目录压成 ipa
int yxq_zip(const char *baseDir, const char *outIpa, int level);

/// 往一个 Mach-O 注入 dylib / framework 的加载命令（installName 支持 @executable_path/...）
int yxq_inject(const char *machoPath, const char *installName, int weak);

/// 就地签名一个 .app 目录（p12 + mobileprovision 都在本机沙盒里）
/// dylibs: 用 \n 分隔的 dylib 绝对路径，可为 NULL
int yxq_sign(const char *folder,
             const char *p12, const char *password, const char *prov,
             const char *bundleId, const char *displayName, const char *version,
             const char *minVersion, const char *iconPath,
             const char *dylibs, int weakInject,
             int removePlugins, int removeWatch, int removeUISupported,
             int enableDocs, int removeProvision);

#ifdef __cplusplus
}
#endif

#endif
