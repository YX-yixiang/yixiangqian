#include <signer.h>

#pragma clang assume_nonnull begin

#ifdef __cplusplus
extern "C" {
#endif

int zsign_sign(const char *app_directory,
               const void *cert_data,
               size_t cert_len,
               const void *private_key_data,
               size_t private_key_len,
               const entitlements_data_t *entitlements,
               size_t num_entitlements,
               void (*progress)(const void *, double),
               const void *progressContext,
               char * _Nullable * _Nonnull exception);

void *zsign_analyze(const char *path,
                    size_t *out_len,
                    char * _Nullable * _Nonnull exception);
int yxq_c_inject(const char *machoPath, const char *installName, int weak);
int yxq_c_p12_to_legacy(const char *inPath, const char *outPath, const char *password);
int yxq_c_sign(const char *folder,
               const char *p12, const char *password, const char *prov,
               const char *bundleId, const char *displayName, const char *version,
               const char *minVersion, const char *iconPath,
               const char *removeNames,
               int weakInject, int removePlugins, int removeWatch,
               int removeUISupported, int enableDocs, int removeProvision);

#ifdef __cplusplus
}
#endif

#pragma clang assume_nonnull end
