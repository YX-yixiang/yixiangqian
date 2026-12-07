<?php
/**
 * 证书状态定时自检（宝塔计划任务）
 *   php bin/cert_watch.php
 *
 * 做三件事：
 * 1. 本地证书库逐本向 Apple OCSP 重新查一次真实状态，吊销 / 过期 / 签发超 365 天的自动停用；
 * 2. 已知设备 UDID 重新拉取证书列表，刷新健康缓存，超龄和过期的不再对外显示；
 * 3. 结果写进 cert_health 表，后台和 App 看到的都是最近一次真实检测结果。
 */
if (PHP_SAPI !== 'cli') {
    exit('CLI only');
}
require dirname(__DIR__) . '/app/bootstrap.php';

$lockFile = app_config('storage') . '/logs/cert_watch.lock';
$fp = fopen($lockFile, 'c');
if (!$fp || !flock($fp, LOCK_EX | LOCK_NB)) {
    echo '[' . date('Y-m-d H:i:s') . "] 已有一轮自检在跑，本次退出\n";
    exit(0);
}

echo '[' . date('Y-m-d H:i:s') . "] 证书自检开始\n";
$t0 = microtime(true);
$report = cert_health_refresh_all(true);
$cost = round(microtime(true) - $t0, 1);
echo '[' . date('Y-m-d H:i:s') . '] 完成：本地 ' . count($report['local']) . ' 本，设备 '
    . count($report['udid']) . ' 台，自动停用 ' . $report['disabled'] . " 本，耗时 {$cost}s\n";

flock($fp, LOCK_UN);