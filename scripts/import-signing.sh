#!/bin/bash
# 在 GitHub Actions 的 macOS runner 上导入 p12 与 mobileprovision
set -euo pipefail

KEYCHAIN=build.keychain
PASS=buildpass

echo "==> 创建临时钥匙串"
security create-keychain -p "$PASS" "$KEYCHAIN" || true
security set-keychain-settings -lut 21600 "$KEYCHAIN"
security unlock-keychain -p "$PASS" "$KEYCHAIN"

echo "==> 导入 p12"
echo "$P12_BASE64" | base64 --decode > /tmp/cert.p12
security import /tmp/cert.p12 -k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASS" "$KEYCHAIN" > /dev/null
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
security default-keychain -s "$KEYCHAIN"

echo "==> 安装描述文件"
mkdir -p "$HOME/Library/MobileDevice/Provisioning Profiles"
echo "$PROFILE_BASE64" | base64 --decode > /tmp/profile.mobileprovision
security cms -D -i /tmp/profile.mobileprovision > /tmp/profile.plist

UUID=$(plutil -extract UUID raw /tmp/profile.plist)
NAME=$(plutil -extract Name raw /tmp/profile.plist)
TEAM=$(plutil -extract TeamIdentifier.0 raw /tmp/profile.plist)
cp /tmp/profile.mobileprovision "$HOME/Library/MobileDevice/Provisioning Profiles/$UUID.mobileprovision"

echo "PROFILE_NAME=$NAME" >> "$GITHUB_ENV"
echo "PROFILE_UUID=$UUID" >> "$GITHUB_ENV"

echo "==> 已安装：$NAME"
echo "    UUID: $UUID"
echo "    Team: $TEAM"
echo "==> 证书列表"
security find-identity -v -p codesigning "$KEYCHAIN"
