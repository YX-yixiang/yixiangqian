<?php
/**
 * 引导文件：加载配置、数据库、工具函数
 */

define('BASE_PATH', dirname(__DIR__));

$GLOBALS['__config'] = require BASE_PATH . '/config/config.php';

function app_config(string $key = '', $default = null)
{
    $c = $GLOBALS['__config'];
    if ($key === '') {
        return $c;
    }
    if (array_key_exists($key, $c)) {
        return $c[$key];
    }
    // 支持 a.b 形式
    $node = $c;
    foreach (explode('.', $key) as $seg) {
        if (!is_array($node) || !array_key_exists($seg, $node)) {
            return $default;
        }
        $node = $node[$seg];
    }
    return $node;
}

date_default_timezone_set(app_config('timezone', 'Asia/Shanghai'));

// mbstring 缺失时的兜底（宝塔 PHP 一般已启用 mbstring）
if (!function_exists('mb_internal_encoding')) {
    function mb_internal_encoding($encoding = null)
    {
        return true;
    }
}
if (!function_exists('mb_substr')) {
    function mb_substr($s, $start, $length = null, $encoding = null)
    {
        return $length === null ? substr((string) $s, $start) : substr((string) $s, $start, $length);
    }
}
if (!function_exists('mb_convert_encoding')) {
    function mb_convert_encoding($s, $to, $from = null)
    {
        return $s;
    }
}
if (function_exists('mb_internal_encoding')) {
    mb_internal_encoding('UTF-8');
}

if (app_config('debug')) {
    ini_set('display_errors', '1');
    error_reporting(E_ALL);
} else {
    ini_set('display_errors', '0');
    error_reporting(E_ALL & ~E_NOTICE & ~E_DEPRECATED & ~E_WARNING);
}

require BASE_PATH . '/app/helpers.php';
require BASE_PATH . '/app/db.php';
require BASE_PATH . '/app/bplist.php';
require BASE_PATH . '/app/ipa.php';
require BASE_PATH . '/app/provision.php';
require BASE_PATH . '/app/zsign.php';
require BASE_PATH . '/app/plistgen.php';
require BASE_PATH . '/app/appstore.php';
require BASE_PATH . '/app/ct189_login.php';
require BASE_PATH . '/app/cert_health.php';
require BASE_PATH . '/app/cert_api.php';
require BASE_PATH . '/app/mail.php';
require BASE_PATH . '/app/api.php';
require BASE_PATH . '/app/blacklist.php';
require BASE_PATH . '/app/admin.php';
require BASE_PATH . '/app/admin_views.php';

// 存储目录
foreach (['certs', 'uploads', 'signed', 'tmp', 'logs', 'icons'] as $d) {
    $p = app_config('storage') . '/' . $d;
    if (!is_dir($p)) {
        @mkdir($p, 0755, true);
    }
}
