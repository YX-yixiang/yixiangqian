<?php
/**
 * 艺祥签 · 本机安装清单（itms manifest）
 *
 * 只吐一段几百字节的 XML，告诉系统「去哪个地址取安装包」。
 * 安装包本身始终在本机回环（http://127.0.0.1:端口/app.ipa），不上传、不落服务器、服务端不存包。
 *
 * 用法：/plist.php?k=YXQ&u=<ipa 的 url>&b=<bundle id>&v=<版本>&n=<名称>
 */
declare(strict_types=1);

$k = (string) ($_GET['k'] ?? '');
if ($k !== 'yxq-lh-2026-12') {
    http_response_code(403);
    header('Content-Type: text/plain; charset=utf-8');
    echo 'forbidden';
    exit;
}

$u = (string) ($_GET['u'] ?? '');
if (!preg_match('#^https?://#i', $u)) {
    http_response_code(400);
    header('Content-Type: text/plain; charset=utf-8');
    echo 'bad url';
    exit;
}

$b = (string) ($_GET['b'] ?? 'com.yxqsign.signed');
$v = (string) ($_GET['v'] ?? '1.0');
$n = (string) ($_GET['n'] ?? 'App');

$e = static function (string $s): string {
    return htmlspecialchars($s, ENT_XML1 | ENT_QUOTES, 'UTF-8');
};

$xml = '<?xml version="1.0" encoding="UTF-8"?>' . "\n"
    . '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' . "\n"
    . '<plist version="1.0"><dict><key>items</key><array><dict>'
    . '<key>assets</key><array><dict><key>kind</key><string>software-package</string>'
    . '<key>url</key><string>' . $e($u) . '</string></dict></array>'
    . '<key>metadata</key><dict>'
    . '<key>bundle-identifier</key><string>' . $e($b) . '</string>'
    . '<key>bundle-version</key><string>' . $e($v) . '</string>'
    . '<key>kind</key><string>software</string>'
    . '<key>title</key><string>' . $e($n) . '</string>'
    . '</dict></dict></array></dict></plist>';

header('Content-Type: application/xml; charset=utf-8');
header('Cache-Control: no-store');
echo $xml;
