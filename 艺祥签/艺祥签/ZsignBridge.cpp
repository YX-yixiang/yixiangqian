#include "ZsignBridge.h"

#include <string>
#include <vector>
#include <set>
#include <cstdio>
#include <cstring>

#include "common.h"
#include "bundle.h"
#include "openssl.h"
#include "archive.h"
#include "macho.h"

using namespace std;

extern "C" int yxq_unzip(const char *zipPath, const char *destDir)
{
    if (!zipPath || !destDir) return -1;
    ZFile::CreateFolder(destDir);
    return Zip::Extract(zipPath, destDir) ? 0 : -2;
}

extern "C" int yxq_zip(const char *baseDir, const char *outIpa, int level)
{
    if (!baseDir || !outIpa) return -1;
    return Zip::Archive(baseDir, outIpa, (uint32_t) level) ? 0 : -3;
}

extern "C" int yxq_inject(const char *machoPath, const char *installName, int weak)
{
    if (!machoPath || !installName || !*installName) return -1;
    if (!ZFile::IsFileExists(machoPath)) return -2;

    ZMachO macho;
    if (!macho.Init(machoPath)) return -3;
    if (!macho.InjectDylib(weak != 0, installName)) {
        macho.Free();
        return -4;
    }
    macho.Free();
    return 0;
}

extern "C" int yxq_sign(const char *folder,
                        const char *p12, const char *password, const char *prov,
                        const char *bundleId, const char *displayName, const char *version,
                        const char *minVersion, const char *iconPath,
                        const char *dylibs, int weakInject,
                        int removePlugins, int removeWatch, int removeUISupported,
                        int enableDocs, int removeProvision)
{
    if (!folder || !p12 || !prov) return -1;
    if (!ZFile::IsFolder(folder)) return -2;
    if (!ZFile::IsFileExists(p12)) return -3;
    if (!ZFile::IsFileExists(prov)) return -4;

    string strCert = "";
    string strPKey = p12;
    string strProv = prov;
    string strEntitle = "";
    string strPassword = password ? password : "";

    ZSignAsset zsa;
    if (!zsa.Init(strCert, strPKey, strProv, strEntitle, strPassword, false, true, false)) {
        return -10;
    }

    vector<string> inject = splitLines(dylibs);
    for (const string &f : inject) {
        if (!ZFile::IsFileExists(f.c_str())) {
            ZLog::ErrorV(">>> inject file missing: %s\n", f.c_str());
            return -12;
        }
    }
    vector<string> removeNames;

    ZBundle bundle;
    bundle.m_bEnableDocuments = enableDocs != 0;
    bundle.m_bRemoveExtensions = removePlugins != 0;
    bundle.m_bRemoveWatchApp = removeWatch != 0;
    bundle.m_bRemoveUISupportedDevices = removeUISupported != 0;
    bundle.m_bInjectExtensions = false;
    bundle.m_strMinVersion = minVersion ? minVersion : "";
    bundle.m_strIconFile = iconPath ? iconPath : "";

    bool ok = bundle.SignFolder(&zsa,
                                string(folder),
                                string(bundleId ? bundleId : ""),
                                string(version ? version : ""),
                                string(displayName ? displayName : ""),
                                inject,
                                removeNames,
                                true,
                                weakInject != 0,
                                false,
                                removeProvision != 0);
    return ok ? 0 : -11;
}
