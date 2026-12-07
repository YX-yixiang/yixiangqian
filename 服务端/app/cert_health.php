<?php
/**
 * 证书真实健康检查
 *
 * 之前服务端判断证书状态，只看证书站返回的文字（站点说 normal 就显示正常），
 * Apple 那边已经把证书吊销了，站点还没同步，我们就跟着显示「正常」。
 * 这里改成拿描述文件里的开发者证书，直接问 Apple 的 OCSP 服务器要真实状态，
 * 同时按证书签发时间算年龄，超过 365 天的一律不再对外显示。
 */

/** 内置 Apple WWDR 中间证书（G1-G8），OCSP 请求必须带签发者证书 */
function cert_health_wwdr(): array
{
    static $cache = null;
    if ($cache === null) {
        $f = __DIR__ . '/apple_wwdr.php';
        $cache = is_file($f) ? (array) require $f : [];
    }
    return $cache;
}

/** 从 mobileprovision 里取出 XML plist 并转成 PHP 数组 */
function cert_health_plist(string $mp): array
{
    $s = strpos($mp, '<?xml');
    $e = strpos($mp, '</plist>');
    if ($s === false || $e === false || $e <= $s) {
        return [];
    }
    $xml = substr($mp, $s, $e - $s + 8);
    $old = libxml_use_internal_errors(true);
    $sx = simplexml_load_string($xml, 'SimpleXMLElement', LIBXML_NOCDATA | LIBXML_NONET);
    libxml_clear_errors();
    libxml_use_internal_errors($old);
    if (!$sx) {
        return [];
    }
    $root = $sx->dict ?? $sx->array ?? null;
    return $root ? cert_health_plist_node($root) : [];
}

function cert_health_plist_node(SimpleXMLElement $n)
{
    $tag = $n->getName();
    switch ($tag) {
        case 'dict':
            $out = [];
            $kids = $n->children();
            for ($i = 0; $i < count($kids); $i++) {
                if ($kids[$i]->getName() !== 'key') {
                    continue;
                }
                $k = (string) $kids[$i];
                if ($i + 1 < count($kids)) {
                    $out[$k] = cert_health_plist_node($kids[$i + 1]);
                }
            }
            return $out;
        case 'array':
            $out = [];
            foreach ($n->children() as $c) {
                $out[] = cert_health_plist_node($c);
            }
            return $out;
        case 'data':
            return base64_decode(preg_replace('/\s+/', '', (string) $n), true) ?: '';
        case 'integer':
            return (int) (string) $n;
        case 'real':
            return (float) (string) $n;
        case 'true':
            return true;
        case 'false':
            return false;
        case 'date':
            return strtotime((string) $n) ?: 0;
        default:
            return (string) $n;
    }
}

function cert_health_pem(string $der): string
{
    return "-----BEGIN CERTIFICATE-----\n"
        . chunk_split(base64_encode($der), 64, "\n")
        . "-----END CERTIFICATE-----\n";
}

/** 解析描述文件，拿到叶子证书、签发/到期时间、OCSP 地址与匹配的签发者证书 */
function cert_health_inspect(string $mp): array
{
    $empty = [
        'ok' => false, 'fp' => '', 'leaf_pem' => '', 'issuer_pem' => '', 'ocsp_url' => '',
        'subject' => '', 'issuer' => '', 'serial' => '',
        'issued_ts' => 0, 'expire_ts' => 0, 'age_days' => null, 'days_left' => null,
    ];
    $pl = cert_health_plist($mp);
    if (!$pl) {
        return $empty;
    }
    $devs = $pl['DeveloperCertificates'] ?? [];
    if (!is_array($devs) || !$devs || !is_string($devs[0]) || $devs[0] === '') {
        return $empty;
    }
    $der = $devs[0];
    $pem = cert_health_pem($der);
    $info = @openssl_x509_parse($pem);
    if (!is_array($info)) {
        return $empty;
    }
    $out = $empty;
    $out['ok'] = true;
    $out['fp'] = sha1($der);
    $out['leaf_pem'] = $pem;
    $out['subject'] = (string) ($info['subject']['CN'] ?? '');
    $out['issuer'] = (string) ($info['issuer']['CN'] ?? '');
    $out['serial'] = (string) ($info['serialNumberHex'] ?? ($info['serialNumber'] ?? ''));
    $out['issued_ts'] = (int) ($info['validFrom_time_t'] ?? 0);
    $out['expire_ts'] = (int) ($info['validTo_time_t'] ?? 0);
    if ($out['issued_ts'] > 0) {
        $out['age_days'] = (int) floor((time() - $out['issued_ts']) / 86400);
    }
    if ($out['expire_ts'] > 0) {
        $out['days_left'] = (int) floor(($out['expire_ts'] - time()) / 86400);
    }
    // OCSP 地址取自证书自带的 AIA 扩展
    $aia = (string) ($info['extensions']['authorityInfoAccess'] ?? '');
    if ($aia && preg_match('/OCSP\s*-\s*URI:(\S+)/i', $aia, $m)) {
        $out['ocsp_url'] = trim($m[1]);
    }
    if ($out['ocsp_url'] === '') {
        $out['ocsp_url'] = 'http://ocsp.apple.com/ocsp03-wwdrg301';
    }
    // 按签发者 DN 精确匹配内置中间证书
    $leafIssuer = $info['issuer'] ?? [];
    foreach (cert_health_wwdr() as $name => $candidate) {
        $ci = @openssl_x509_parse($candidate);
        if (is_array($ci) && ($ci['subject'] ?? []) == $leafIssuer) {
            $out['issuer_pem'] = $candidate;
            $out['issuer_key'] = $name;
            break;
        }
    }
    return $out;
}

/** 真正向 Apple OCSP 查询吊销状态 */
function cert_health_ocsp(array $ins): array
{
    if (empty($ins['ok']) || $ins['leaf_pem'] === '' || $ins['issuer_pem'] === '') {
        return ['status' => 'unknown', 'message' => '缺少证书或签发者证书，无法查询', 'revoke_ts' => 0];
    }
    if (!function_exists('shell_exec')) {
        return ['status' => 'unknown', 'message' => '服务器禁用了 shell_exec', 'revoke_ts' => 0];
    }
    $dir = rtrim((string) app_config('storage'), '/') . '/tmp';
    if (!is_dir($dir)) {
        @mkdir($dir, 0755, true);
    }
    $tag = substr($ins['fp'], 0, 16) . '_' . getmypid();
    $leafFile = $dir . '/ocsp_leaf_' . $tag . '.pem';
    $issFile = $dir . '/ocsp_iss_' . $tag . '.pem';
    @file_put_contents($leafFile, $ins['leaf_pem']);
    @file_put_contents($issFile, $ins['issuer_pem']);

    $bin = trim((string) @shell_exec('command -v openssl 2>/dev/null'));
    if ($bin === '') {
        $bin = '/usr/bin/openssl';
    }
    $reqFile = $dir . '/ocsp_req_' . $tag . '.der';
    $respFile = $dir . '/ocsp_resp_' . $tag . '.der';

    // openssl 自带的 HTTP 客户端会被 Apple 直接 403，
    // 所以只用它生成请求 / 解析响应，中间的 POST 交给 curl。
    $gen = (string) @shell_exec('timeout 20 ' . escapeshellarg($bin) . ' ocsp'
        . ' -issuer ' . escapeshellarg($issFile)
        . ' -cert ' . escapeshellarg($leafFile)
        . ' -no_nonce -reqout ' . escapeshellarg($reqFile) . ' 2>&1');
    if (!is_file($reqFile) || filesize($reqFile) < 10) {
        @unlink($leafFile);
        @unlink($issFile);
        return ['status' => 'unknown', 'message' => '生成 OCSP 请求失败：' . trim($gen), 'revoke_ts' => 0];
    }
    @shell_exec('timeout 25 curl -sS --max-time 20 -X POST'
        . ' --data-binary @' . escapeshellarg($reqFile)
        . ' -H ' . escapeshellarg('Content-Type: application/ocsp-request')
        . ' -o ' . escapeshellarg($respFile)
        . ' ' . escapeshellarg($ins['ocsp_url']) . ' 2>&1');
    $raw = '';
    if (is_file($respFile) && filesize($respFile) > 10) {
        $raw = (string) @shell_exec('timeout 20 ' . escapeshellarg($bin) . ' ocsp'
            . ' -respin ' . escapeshellarg($respFile)
            . ' -resp_text -noverify'
            . ' -issuer ' . escapeshellarg($issFile)
            . ' -cert ' . escapeshellarg($leafFile) . ' 2>&1');
    }
    @unlink($leafFile);
    @unlink($issFile);
    @unlink($reqFile);
    @unlink($respFile);

    $revokeTs = 0;
    if (preg_match('/Revocation Time:\s*([A-Za-z]{3}\s+\d+\s+[\d:]+\s+\d{4}\s+GMT)/', $raw, $m)) {
        $revokeTs = strtotime($m[1]) ?: 0;
    }
    if (preg_match('/Cert Status:\s*(good|revoked|unknown)/i', $raw, $m)) {
        $st = strtolower($m[1]);
        $msg = $st === 'revoked' ? 'Apple OCSP 返回已吊销' : ($st === 'good' ? 'Apple OCSP 返回正常' : 'Apple OCSP 返回未知');
        if ($st === 'revoked') {
            if ($revokeTs > 0) {
                $msg .= '（' . date('Y-m-d H:i', $revokeTs) . '）';
            }
            if (preg_match('/Revocation Reason:\s*([^\r\n]+)/i', $raw, $rm)) {
                $msg .= ' 原因 ' . trim($rm[1]);
            }
        }
        return ['status' => $st, 'message' => $msg, 'revoke_ts' => $revokeTs];
    }
    if (preg_match('/:\s*(good|revoked|unknown)\s*$/im', $raw, $m)) {
        $st = strtolower($m[1]);
        return ['status' => $st, 'message' => 'Apple OCSP：' . $st, 'revoke_ts' => $revokeTs];
    }
    $tail = trim(preg_replace('/\s+/', ' ', $raw));
    if (mb_strlen($tail) > 160) {
        $tail = mb_substr($tail, 0, 160);
    }
    return ['status' => 'unknown', 'message' => $tail !== '' ? $tail : 'OCSP 无响应', 'revoke_ts' => 0];
}

function cert_health_ensure_table(): void
{
    static $done = false;
    if ($done) {
        return;
    }
    $done = true;
    DB::run("CREATE TABLE IF NOT EXISTS `cert_health` (
        `fp` CHAR(40) NOT NULL COMMENT '叶子证书 SHA1',
        `subject` VARCHAR(160) DEFAULT NULL,
        `issuer` VARCHAR(160) DEFAULT NULL,
        `serial` VARCHAR(64) DEFAULT NULL,
        `issued_at` DATETIME DEFAULT NULL,
        `expire_at` DATETIME DEFAULT NULL,
        `age_days` INT DEFAULT NULL,
        `days_left` INT DEFAULT NULL,
        `ocsp_status` VARCHAR(16) NOT NULL DEFAULT 'unknown',
        `ocsp_message` VARCHAR(255) DEFAULT NULL,
        `revoke_at` DATETIME DEFAULT NULL,
        `checked_at` DATETIME NOT NULL,
        PRIMARY KEY (`fp`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
}

/**
 * 查一本证书的真实状态（带缓存）。
 * $ttl 秒内复用上次结果；$force=true 立刻重查。
 */
function cert_health_check(string $mp, int $ttl = 21600, bool $force = false): array
{
    $ins = cert_health_inspect($mp);
    if (empty($ins['ok'])) {
        return ['ok' => false, 'state' => 'unknown', 'label' => '无法解析证书', 'age_days' => null,
                'days_left' => null, 'expire_at' => '', 'issued_at' => '', 'too_old' => false,
                'expired' => false, 'revoked' => false, 'message' => '描述文件里没有开发者证书'];
    }
    cert_health_ensure_table();
    $row = DB::one('SELECT * FROM `cert_health` WHERE `fp`=?', [$ins['fp']]);
    $fresh = $row && (time() - strtotime((string) $row['checked_at'])) < $ttl;
    if (!$row || !$fresh || $force) {
        $ocsp = cert_health_ocsp($ins);
        $data = [
            'fp' => $ins['fp'],
            'subject' => mb_substr($ins['subject'], 0, 150),
            'issuer' => mb_substr($ins['issuer'], 0, 150),
            'serial' => $ins['serial'],
            'issued_at' => $ins['issued_ts'] ? date('Y-m-d H:i:s', $ins['issued_ts']) : null,
            'expire_at' => $ins['expire_ts'] ? date('Y-m-d H:i:s', $ins['expire_ts']) : null,
            'age_days' => $ins['age_days'],
            'days_left' => $ins['days_left'],
            'ocsp_status' => $ocsp['status'],
            'ocsp_message' => mb_substr((string) $ocsp['message'], 0, 240),
            'revoke_at' => !empty($ocsp['revoke_ts']) ? date('Y-m-d H:i:s', $ocsp['revoke_ts']) : null,
            'checked_at' => date('Y-m-d H:i:s'),
        ];
        if ($row) {
            DB::update('cert_health', $data, '`fp`=?', [$ins['fp']]);
        } else {
            DB::insert('cert_health', $data);
        }
        $row = $data;
    }

    $status = (string) ($row['ocsp_status'] ?? 'unknown');
    $age = $ins['age_days'];
    $left = $ins['days_left'];
    $tooOld = ($age !== null && $age > 365);
    $expired = ($left !== null && $left < 0);
    $revoked = ($status === 'revoked');

    if ($revoked) {
        $state = 'revoked';
        $label = '已吊销（Apple OCSP）';
    } elseif ($expired) {
        $state = 'expired';
        $label = '已过期';
    } elseif ($tooOld) {
        $state = 'too_old';
        $label = '签发已超 365 天';
    } elseif ($left !== null && $left <= 7) {
        $state = 'expiring';
        $label = '即将过期';
    } elseif ($status === 'good') {
        $state = 'valid';
        $label = '正常';
    } else {
        $state = 'unknown';
        $label = '未确认（OCSP 未返回结果）';
    }

    return [
        'ok' => true,
        'fp' => $ins['fp'],
        'state' => $state,
        'label' => $label,
        'age_days' => $age,
        'days_left' => $left,
        'issued_at' => $ins['issued_ts'] ? date('Y-m-d H:i:s', $ins['issued_ts']) : '',
        'expire_at' => $ins['expire_ts'] ? date('Y-m-d H:i:s', $ins['expire_ts']) : '',
        'too_old' => $tooOld,
        'expired' => $expired,
        'revoked' => $revoked,
        'ocsp_status' => $status,
        'message' => (string) ($row['ocsp_message'] ?? ''),
        'subject' => $ins['subject'],
        'checked_at' => (string) ($row['checked_at'] ?? ''),
    ];
}

/** 超过 365 天 / 已过期 的证书不再对外显示 */
function cert_health_visible(array $h): bool
{
    if (empty($h['ok'])) {
        return true; // 解析不出来时不误杀，交给原有逻辑
    }
    return empty($h['too_old']) && empty($h['expired']);
}

/**
 * 后台定时自检：
 * 1) 本地证书库里每本证书重新问一次 Apple OCSP，吊销/过期/超龄的自动停用；
 * 2) 已知设备 UDID 重新拉取一遍，刷新缓存。
 */
function cert_health_refresh_all(bool $verbose = false): array
{
    cert_health_ensure_table();
    $report = ['local' => [], 'udid' => [], 'disabled' => 0];

    $rows = DB::all('SELECT `id`,`name`,`prov_path`,`status` FROM `certs` ORDER BY `id` ASC');
    foreach ($rows as $r) {
        $path = (string) ($r['prov_path'] ?? '');
        if ($path === '') {
            continue;
        }
        $abs = $path[0] === '/' ? $path : (BASE_PATH . '/' . ltrim($path, '/'));
        if (!is_file($abs)) {
            continue;
        }
        $h = cert_health_check((string) file_get_contents($abs), 0, true);
        $report['local'][] = ['id' => (int) $r['id'], 'name' => (string) $r['name'], 'state' => $h['state'], 'label' => $h['label']];
        if (!empty($h['revoked']) || !empty($h['expired']) || !empty($h['too_old'])) {
            if ((int) $r['status'] === 1) {
                DB::update('certs', ['status' => 0, 'note' => mb_substr('自动停用：' . $h['label'], 0, 240)], '`id`=?', [(int) $r['id']]);
                $report['disabled']++;
            }
        }
        if ($verbose) {
            echo '本地证书 #' . $r['id'] . ' ' . $r['name'] . ' → ' . $h['label'] . "\n";
        }
    }

    $udids = [];
    foreach (DB::all("SELECT DISTINCT `udid` FROM `users` WHERE `udid` IS NOT NULL AND `udid`<>''") as $u) {
        $udids[strtoupper(trim((string) $u['udid']))] = true;
    }
    foreach (array_keys($udids) as $udid) {
        if (!preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
            continue;
        }
        $list = cert_api_collect_certs($udid, true);
        $report['udid'][] = ['udid' => $udid, 'count' => count($list)];
        if ($verbose) {
            echo '设备 ' . $udid . ' → 可用 ' . count($list) . " 本\n";
        }
    }
    return $report;
}