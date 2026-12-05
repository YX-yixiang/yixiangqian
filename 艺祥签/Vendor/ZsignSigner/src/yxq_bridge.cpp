#include "common.h"
#include "bundle.h"
#include "openssl.h"
#include "macho.h"
#include <openssl/pkcs12.h>
#include <openssl/pem.h>

#include <string>
#include <vector>

using namespace std;

static vector<string> splitLines(const char *text)
{
    vector<string> out;
    if (!text || !*text) return out;
    string s(text);
    size_t pos = 0;
    while (pos < s.size()) {
        size_t nl = s.find('\n', pos);
        string line = s.substr(pos, (nl == string::npos) ? string::npos : nl - pos);
        while (!line.empty() && (line.back() == '\r' || line.back() == ' ' || line.back() == '\t')) {
            line.pop_back();
        }
        if (!line.empty()) out.push_back(line);
        if (nl == string::npos) break;
        pos = nl + 1;
    }
    return out;
}

extern "C" int yxq_c_inject(const char *machoPath, const char *installName, int weak)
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

extern "C" int yxq_c_p12_to_legacy(const char *inPath, const char *outPath, const char *password)
{
    if (!inPath || !outPath || !*inPath || !*outPath) return -1;
    if (!ZFile::IsFileExists(inPath)) return -2;

    BIO *in = BIO_new_file(inPath, "rb");
    if (!in) return -3;
    PKCS12 *p12 = d2i_PKCS12_bio(in, NULL);
    BIO_free(in);
    if (!p12) return -4;

    EVP_PKEY *pkey = NULL;
    X509 *cert = NULL;
    STACK_OF(X509) *ca = NULL;
    int ok = PKCS12_parse(p12, password ? password : "", &pkey, &cert, &ca);
    PKCS12_free(p12);
    if (!ok || !pkey || !cert) {
        if (pkey) EVP_PKEY_free(pkey);
        if (cert) X509_free(cert);
        if (ca) sk_X509_pop_free(ca, X509_free);
        return -5;
    }

    // Apple Security.framework 的 SecPKCS12Import 只认旧版算法：
    // key/cert 都用 PBE-SHA1-3DES，MAC 用 SHA1（mac_iter=1）。
    PKCS12 *legacy = PKCS12_create(password ? password : "", "",
                                   pkey, cert, ca,
                                   NID_pbe_WithSHA1And3_Key_TripleDES_CBC,
                                   NID_pbe_WithSHA1And3_Key_TripleDES_CBC,
                                   2048, 1, 0);
    EVP_PKEY_free(pkey);
    X509_free(cert);
    if (ca) sk_X509_pop_free(ca, X509_free);
    if (!legacy) return -6;

    // OpenSSL 3 的 PKCS12_create 默认会用 SHA-256 MAC；Apple 只认 SHA-1，显式再设一次。
    if (!PKCS12_set_mac(legacy, password ? password : "", -1, NULL, 0, 1, EVP_sha1())) {
        PKCS12_free(legacy);
        return -9;
    }

    BIO *out = BIO_new_file(outPath, "wb");
    if (!out) {
        PKCS12_free(legacy);
        return -7;
    }
    int wrote = i2d_PKCS12_bio(out, legacy);
    BIO_free(out);
    PKCS12_free(legacy);
    return wrote > 0 ? 0 : -8;
}

extern "C" int yxq_c_sign(const char *folder,
                          const char *p12, const char *password, const char *prov,
                          const char *bundleId, const char *displayName, const char *version,
                          const char *minVersion, const char *iconPath,
                          const char *removeNames,
                          int weakInject, int removePlugins, int removeWatch,
                          int removeUISupported, int enableDocs, int removeProvision)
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
    // 第 7 个参数 bSHA256Only 传 false：同时写 SHA1 与 SHA256 两份 CodeDirectory。
    // LC 用同一本证书签出来能装的包实测就是双份（slot 0x0 = SHA1，slot 0x1000 = SHA256），
    // 之前传 true 只留 SHA256 一份，和它能装的包结构不一致。
    if (!zsa.Init(strCert, strPKey, strProv, strEntitle, strPassword, false, false, false)) {
        return -10;
    }

    vector<string> removeNamesList = splitLines(removeNames);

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
                                vector<string>(),
                                removeNamesList,
                                true,
                                weakInject != 0,
                                false,
                                removeProvision != 0);
    return ok ? 0 : -11;
}
