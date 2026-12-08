<?php
/**
 * 证书接口对接
 *
 * 支持配置多个外部证书站，通过 UDID 查询设备是否已有证书。
 * 所有外部接口均为后台配置，App 不保存任何接口密钥。
 */

function cert_api_driver(): string
{
    $c = app_config('db');
    return (($c['driver'] ?? 'mysql') === 'sqlite') ? 'sqlite' : 'mysql';
}

function cert_api_ensure_table(): void
{
    static $done = false;
    if ($done) {
        return;
    }
    $done = true;

    if (cert_api_driver() === 'sqlite') {
        DB::run('CREATE TABLE IF NOT EXISTS `cert_api_endpoints` (
            `id` INTEGER PRIMARY KEY AUTOINCREMENT,
            `name` TEXT NOT NULL,
            `url` TEXT NOT NULL,
            `method` TEXT NOT NULL DEFAULT \'GET\',
            `auth_type` TEXT NOT NULL DEFAULT \'none\',
            `auth_key` TEXT DEFAULT NULL,
            `auth_value` TEXT DEFAULT NULL,
            `udid_param` TEXT NOT NULL DEFAULT \'udid\',
            `content_type` TEXT NOT NULL DEFAULT \'json\',
            `headers_json` TEXT DEFAULT NULL,
            `params_json` TEXT DEFAULT NULL,
            `body_template` TEXT DEFAULT NULL,
            `has_cert_path` TEXT NOT NULL DEFAULT \'data.has_cert\',
            `message_path` TEXT DEFAULT NULL,
            `success_values` TEXT DEFAULT NULL,
            `verify_ssl` INTEGER NOT NULL DEFAULT 1,
            `timeout_ms` INTEGER NOT NULL DEFAULT 4000,
            `status` INTEGER NOT NULL DEFAULT 1,
            `sort` INTEGER NOT NULL DEFAULT 0,
            `note` TEXT DEFAULT NULL,
            `created_at` TEXT NOT NULL,
            `updated_at` TEXT DEFAULT NULL
        )');
        return;
    }

    DB::run('CREATE TABLE IF NOT EXISTS `cert_api_endpoints` (
        `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
        `name` VARCHAR(64) NOT NULL,
        `url` VARCHAR(500) NOT NULL,
        `method` VARCHAR(8) NOT NULL DEFAULT \'GET\',
        `auth_type` VARCHAR(16) NOT NULL DEFAULT \'none\',
        `auth_key` VARCHAR(64) DEFAULT NULL,
        `auth_value` VARCHAR(255) DEFAULT NULL,
        `udid_param` VARCHAR(64) NOT NULL DEFAULT \'udid\',
        `content_type` VARCHAR(16) NOT NULL DEFAULT \'json\',
        `headers_json` TEXT,
        `params_json` TEXT,
        `body_template` TEXT,
        `has_cert_path` VARCHAR(128) NOT NULL DEFAULT \'data.has_cert\',
        `message_path` VARCHAR(128) DEFAULT NULL,
        `success_values` TEXT,
        `verify_ssl` TINYINT NOT NULL DEFAULT 1,
        `timeout_ms` INT NOT NULL DEFAULT 4000,
        `status` TINYINT NOT NULL DEFAULT 1,
        `sort` INT NOT NULL DEFAULT 0,
        `note` VARCHAR(255) DEFAULT NULL,
        `created_at` DATETIME NOT NULL,
        `updated_at` DATETIME DEFAULT NULL,
        PRIMARY KEY (`id`),
        KEY `idx_status` (`status`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4');
}

function cert_api_rows(bool $enabledOnly = false): array
{
    cert_api_ensure_table();
    $where = $enabledOnly ? ' WHERE `status`=1' : '';
    return DB::all('SELECT * FROM `cert_api_endpoints`' . $where . ' ORDER BY `sort` DESC, `id` ASC');
}

function cert_api_row(int $id): ?array
{
    cert_api_ensure_table();
    return DB::one('SELECT * FROM `cert_api_endpoints` WHERE `id`=?', [$id]);
}

function cert_api_enabled_count(): int
{
    cert_api_ensure_table();
    return (int) DB::val('SELECT COUNT(*) FROM `cert_api_endpoints` WHERE `status`=1');
}

function cert_api_json_array(?string $raw): array
{
    $raw = trim((string) $raw);
    if ($raw === '') {
        return [];
    }
    $data = json_decode($raw, true);
    return is_array($data) ? $data : [];
}

function cert_api_path_value($data, ?string $path)
{
    $path = trim((string) $path);
    if ($path === '') {
        return null;
    }
    $node = $data;
    foreach (explode('.', $path) as $seg) {
        $seg = trim($seg);
        if ($seg === '') {
            continue;
        }
        if (is_array($node) && array_key_exists($seg, $node)) {
            $node = $node[$seg];
        } elseif (is_array($node) && ctype_digit($seg) && array_key_exists((int) $seg, $node)) {
            $node = $node[(int) $seg];
        } else {
            return null;
        }
    }
    return $node;
}

function cert_api_bool_value($value, ?string $successRaw): ?bool
{
    if (is_bool($value)) {
        return $value;
    }
    if (is_int($value) || is_float($value)) {
        return ((float) $value) != 0;
    }
    if (is_array($value)) {
        return !empty($value);
    }
    if ($value === null) {
        return null;
    }
    $text = strtolower(trim((string) $value));
    if ($text === '') {
        return false;
    }
    // 证书数量、状态码等数字字符串：非 0 视为有证书
    if (is_numeric($text)) {
        return ((float) $text) != 0;
    }
    $yes = ['1', 'true', 'yes', 'ok', 'success', 'authorized', 'unlocked', '是', '有', '已授权', '已解锁', '有证书'];
    $no  = ['0', 'false', 'no', 'none', 'locked', '否', '无', '未授权', '未解锁', '无证书'];
    $custom = array_filter(array_map(function ($x) {
        return strtolower(trim((string) $x));
    }, preg_split('/[,，\n]+/u', (string) $successRaw)));
    if ($custom) {
        $yes = array_values(array_unique(array_merge($yes, $custom)));
    }
    if (in_array($text, $yes, true)) {
        return true;
    }
    if (in_array($text, $no, true)) {
        return false;
    }
    return null;
}

function cert_api_endpoint_text(array $ep): string
{
    return trim((string) ($ep['name'] ?? '')) ?: ('接口 #' . (int) ($ep['id'] ?? 0));
}

/** 把站点返回的 base64（可能带换行 / dataURL 前缀）还原成二进制 */
function cert_api_decode_blob(string $s): string
{
    $s = trim($s);
    if ($s === '') {
        return '';
    }
    if (stripos($s, 'base64,') !== false) {
        $s = substr($s, stripos($s, 'base64,') + 7);
    }
    $bin = base64_decode($s, true);
    if ($bin === false) {
        $bin = base64_decode(preg_replace('/\s+/', '', $s), true);
    }
    return is_string($bin) ? $bin : '';
}

/**
 * 登录态接口：用账号密码登录，保存并复用 Cookie。
 *
 * 配置约定：
 * - auth_type = login
 * - auth_key  = 登录页完整地址
 * - auth_value = JSON，如 {"account":"xxx","password":"xxx"}
 *
 * 可选 JSON 字段：login_url、account_field、password_field、token_field、extra
 */
function cert_api_login_cookie(array $ep): ?string
{
    static $memo = [];
    static $failed = [];

    $id = (int) ($ep['id'] ?? 0);
    $credRaw = (string) ($ep['auth_value'] ?? '');
    $cred = json_decode($credRaw, true);
    if (!is_array($cred)) {
        return null;
    }

    $loginUrl = trim((string) ($cred['login_url'] ?? ($ep['auth_key'] ?? '')));
    if ($loginUrl === '' || !preg_match('#^https?://#i', $loginUrl)) {
        $base = parse_url((string) ($ep['url'] ?? ''));
        if (!empty($base['scheme']) && !empty($base['host'])) {
            $port = isset($base['port']) ? ':' . (int) $base['port'] : '';
            $loginUrl = $base['scheme'] . '://' . $base['host'] . $port . '/index/user/login.html';
        }
    }
    if ($loginUrl === '' || !preg_match('#^https?://#i', $loginUrl)) {
        return null;
    }

    $account = trim((string) ($cred['account'] ?? ''));
    $password = (string) ($cred['password'] ?? '');
    if ($account === '' || $password === '') {
        return null;
    }

    $memoKey = $id . ':' . md5($loginUrl . "\n" . $account . "\n" . $password);
    if (isset($failed[$memoKey]) && $failed[$memoKey] > time() - 60) {
        return null;
    }
    if (!empty($memo[$memoKey]) && is_file($memo[$memoKey])) {
        return $memo[$memoKey];
    }

    $dir = rtrim((string) app_config('storage'), '/\\') . '/tmp/certapi_cookies';
    if (!is_dir($dir) && !@mkdir($dir, 0700, true) && !is_dir($dir)) {
        return null;
    }
    $file = $dir . '/ep' . $id . '_' . substr(md5($loginUrl . $account), 0, 12) . '.cookie';

    // 10 分钟内直接复用 Cookie，避免每次查 UDID 都登录
    if (is_file($file) && filesize($file) > 0 && filemtime($file) > time() - 600) {
        $memo[$memoKey] = $file;
        return $file;
    }

    $tmp = $dir . '/login_' . $id . '_' . getmypid() . '_' . substr(md5((string) microtime(true)), 0, 8) . '.tmp';
    @file_put_contents($tmp, "# Netscape HTTP Cookie File\n");

    $ch = curl_init();
    $timeout = max(1000, min(15000, (int) ($ep['timeout_ms'] ?? 6000)));
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_FOLLOWLOCATION => true,
        CURLOPT_MAXREDIRS      => 5,
        CURLOPT_CONNECTTIMEOUT_MS => min(5000, $timeout),
        CURLOPT_TIMEOUT_MS     => $timeout,
        CURLOPT_SSL_VERIFYPEER => (int) ($ep['verify_ssl'] ?? 1) === 1,
        CURLOPT_SSL_VERIFYHOST => (int) ($ep['verify_ssl'] ?? 1) === 1 ? 2 : 0,
        CURLOPT_USERAGENT      => 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36',
        CURLOPT_COOKIEJAR      => $tmp,
        CURLOPT_COOKIEFILE     => $tmp,
    ]);

    curl_setopt($ch, CURLOPT_URL, $loginUrl);
    $page = curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
    if ($code < 200 || $code >= 400 || !is_string($page)) {
        curl_close($ch);
        @unlink($tmp);
        $failed[$memoKey] = time();
        return null;
    }

    $tokenField = trim((string) ($cred['token_field'] ?? '__token__')) ?: '__token__';
    $token = '';
    $quoted = preg_quote($tokenField, '/');
    if (preg_match('/name=["\']' . $quoted . '["\']\s+value=["\']([^"\']+)["\']/i', $page, $m)) {
        $token = $m[1];
    } elseif (preg_match('/value=["\']([^"\']+)["\']\s+name=["\']' . $quoted . '["\']/i', $page, $m)) {
        $token = $m[1];
    }

    $accountField = trim((string) ($cred['account_field'] ?? 'account')) ?: 'account';
    $passwordField = trim((string) ($cred['password_field'] ?? 'password')) ?: 'password';
    $post = [
        $accountField  => $account,
        $passwordField => $password,
        'keeplogin'    => '1',
        'url'          => '',
    ];
    if ($token !== '') {
        $post[$tokenField] = $token;
    }
    if (!empty($cred['extra']) && is_array($cred['extra'])) {
        foreach ($cred['extra'] as $k => $v) {
            if (is_scalar($v)) {
                $post[(string) $k] = (string) $v;
            }
        }
    }

    curl_setopt($ch, CURLOPT_URL, $loginUrl);
    curl_setopt($ch, CURLOPT_POST, true);
    curl_setopt($ch, CURLOPT_POSTFIELDS, http_build_query($post));
    curl_setopt($ch, CURLOPT_HTTPHEADER, ['Content-Type: application/x-www-form-urlencoded']);
    $after = curl_exec($ch);
    $code2 = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    $ok = ($code2 >= 200 && $code2 < 400 && is_string($after)
        && strpos($after, 'login-form') === false
        && strpos($after, '账号或密码错误') === false
        && strpos($after, '密码错误') === false);
    if (!$ok || !is_file($tmp) || filesize($tmp) < 20) {
        @unlink($tmp);
        $failed[$memoKey] = time();
        return null;
    }

    @chmod($tmp, 0600);
    if (!@rename($tmp, $file)) {
        @unlink($tmp);
        $failed[$memoKey] = time();
        return null;
    }
    @chmod($file, 0600);
    $memo[$memoKey] = $file;
    return $file;
}

/**
 * 创建单个接口的 curl handle
 */
function cert_api_prepare(array $ep, string $udid)
{
    $url = trim((string) ($ep['url'] ?? ''));
    $udid = strtoupper(trim($udid));
    $method = strtoupper((string) ($ep['method'] ?? 'GET')) === 'POST' ? 'POST' : 'GET';
    $param = trim((string) ($ep['udid_param'] ?? 'udid')) ?: 'udid';
    $headers = cert_api_json_array($ep['headers_json'] ?? '');
    $params  = cert_api_json_array($ep['params_json'] ?? '');
    $queryAuth = [];
    $bodyRaw = trim((string) ($ep['body_template'] ?? ''));

    // 地址里的 {udid} / {UDID} 占位符
    $hasPlaceholder = strpos($url, '{udid}') !== false || strpos($url, '{UDID}') !== false;
    $url = str_replace(['{udid}', '{UDID}'], rawurlencode($udid), $url);

    // 鉴权：Bearer / Header / Query
    $authType = (string) ($ep['auth_type'] ?? 'none');
    $authKey  = trim((string) ($ep['auth_key'] ?? ''));
    $authVal  = (string) ($ep['auth_value'] ?? '');
    if ($authType === 'bearer' && $authVal !== '') {
        $headers['Authorization'] = 'Bearer ' . $authVal;
    } elseif ($authType === 'header' && $authVal !== '') {
        $headers[$authKey !== '' ? $authKey : 'X-Token'] = $authVal;
    } elseif ($authType === 'query' && $authVal !== '') {
        $queryAuth[$authKey !== '' ? $authKey : 'token'] = $authVal;
    } elseif ($authType === 'body' && $authVal !== '') {
        // 请求体里的 token（如 POST JSON {"token":"...","udid":"..."}）
        if ($method === 'POST') {
            $params[$authKey !== '' ? $authKey : 'token'] = $authVal;
        } else {
            $queryAuth[$authKey !== '' ? $authKey : 'token'] = $authVal;
        }
    }

    // 占位符替换：Headers / 参数 / 原始 Body
    foreach ($headers as $k => $v) {
        $headers[$k] = str_replace(['{udid}', '{UDID}'], $udid, (string) $v);
    }
    foreach ($params as $k => $v) {
        $params[$k] = str_replace(['{udid}', '{UDID}'], $udid, (string) $v);
    }
    foreach ($queryAuth as $k => $v) {
        $queryAuth[$k] = str_replace(['{udid}', '{UDID}'], $udid, (string) $v);
    }

    // GET 的参数放 URL；POST 的业务参数放请求体，鉴权 query 参数始终放 URL
    $query = $method === 'GET' ? $params : [];
    $query = array_merge($query, $queryAuth);
    if (!$hasPlaceholder && $method === 'GET') {
        $query[$param] = $udid;
    }
    if ($query) {
        $sep = strpos($url, '?') === false ? '?' : '&';
        $url .= $sep . http_build_query($query);
    }

    $ch = curl_init($url);
    $timeout = max(500, min(15000, (int) ($ep['timeout_ms'] ?? 4000)));
    curl_setopt($ch, CURLOPT_RETURNTRANSFER, true);
    curl_setopt($ch, CURLOPT_CONNECTTIMEOUT_MS, min(5000, $timeout));
    curl_setopt($ch, CURLOPT_TIMEOUT_MS, $timeout);
    curl_setopt($ch, CURLOPT_FOLLOWLOCATION, true);
    curl_setopt($ch, CURLOPT_MAXREDIRS, 3);
    curl_setopt($ch, CURLOPT_SSL_VERIFYPEER, (int) ($ep['verify_ssl'] ?? 1) === 1);
    curl_setopt($ch, CURLOPT_SSL_VERIFYHOST, (int) ($ep['verify_ssl'] ?? 1) === 1 ? 2 : 0);
    curl_setopt($ch, CURLOPT_USERAGENT, 'YiXiangSign-CertBridge/1.0');

    if ($method === 'POST') {
        $contentType = strtolower((string) ($ep['content_type'] ?? 'json')) === 'form'
            ? 'application/x-www-form-urlencoded'
            : 'application/json';
        $headers['Content-Type'] = $contentType;
        if ($bodyRaw !== '') {
            $body = str_replace(['{udid}', '{UDID}'], $udid, $bodyRaw);
        } elseif ($contentType === 'application/json') {
            if (!isset($params[$param])) {
                $params[$param] = $udid;
            }
            $body = json_encode($params, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        } else {
            if (!isset($params[$param])) {
                $params[$param] = $udid;
            }
            $body = http_build_query($params);
        }
        curl_setopt($ch, CURLOPT_POST, true);
        curl_setopt($ch, CURLOPT_POSTFIELDS, $body);
    }

    $headerLines = [];
    foreach ($headers as $k => $v) {
        if (trim((string) $k) !== '') {
            $headerLines[] = trim((string) $k) . ': ' . trim((string) $v);
        }
    }
    if ($headerLines) {
        curl_setopt($ch, CURLOPT_HTTPHEADER, $headerLines);
    }
    return $ch;
}

/**
 * 解码并解释某个接口的响应
 */
function cert_api_interpret(array $ep, string $body): array
{
    $json = json_decode($body, true);
    if (!is_array($json)) {
        $text = trim($body);
        if ($text !== '' && stripos($text, '<') !== false) {
            $plain = trim(preg_replace('/\s+/u', ' ', strip_tags($text)));
            if (preg_match('/请登录|登录后再操作|login/i', $plain)) {
                return [
                    'has_cert' => null,
                    'message'  => '站点返回登录页：token 可能无效或已过期',
                    'raw'      => mb_substr($plain, 0, 300),
                ];
            }
            $text = $plain;
        }
        $has = cert_api_bool_value($text, $ep['success_values'] ?? '');
        return [
            'has_cert' => $has,
            'message'  => $has === true ? '返回文本命中' : mb_substr($text, 0, 200),
            'raw'      => mb_substr($text, 0, 800),
        ];
    }

    $path = trim((string) ($ep['has_cert_path'] ?? ''));
    $value = cert_api_path_value($json, $path);
    if ($value === null && $path === '') {
        foreach (['data.has_cert', 'data.hasCert', 'data.authorized', 'data.is_authorized',
                  'has_cert', 'hasCert', 'authorized', 'is_authorized', 'status'] as $p) {
            $value = cert_api_path_value($json, $p);
            if ($value !== null) {
                $path = $p;
                break;
            }
        }
    }
    $has = cert_api_bool_value($value, $ep['success_values'] ?? '');

    // 兼容各种证书站返回：能直接看到证书载荷（p12/mobileprovision）就是有证书
    if ($has === null) {
        if (cert_api_payload_has_cert($json)) {
            $has = true;
        } else {
            $codeVal = cert_api_path_value($json, 'code');
            if ($codeVal !== null && is_numeric($codeVal)) {
                $codeNum = (float) $codeVal;
                $dataVal = cert_api_path_value($json, 'data');
                if ($codeNum === 0.0 || $codeNum === 1002.0) {
                    $has = false;
                } elseif ($codeNum === 1.0) {
                    $certId = cert_api_payload_cert_id($json);
                    $has = !empty($dataVal) || $certId !== '';
                }
            } else {
                // 没有 code 字段时，能拿到证书编号也视为有证书
                $certId = cert_api_payload_cert_id($json);
                if ($certId !== '') {
                    $has = true;
                }
            }
        }
    }

    $msgPath = trim((string) ($ep['message_path'] ?? ''));
    $msg = $msgPath !== '' ? cert_api_path_value($json, $msgPath) : null;
    if ($msg === null) {
        foreach (['msg', 'message', 'data.msg', 'data.message'] as $p) {
            $msg = cert_api_path_value($json, $p);
            if ($msg !== null) {
                break;
            }
        }
    }
    if (is_array($msg) || is_object($msg)) {
        $msg = json_encode($msg, JSON_UNESCAPED_UNICODE);
    }

    // 鉴权/参数类错误不能当成“没有证书”，否则会误导判断
    if ($has === false && $msg !== null
        && preg_match('/token|密钥|未登录|鉴权|权限|unauthor|forbidden|invalid|错误|不正确|缺少/i', (string) $msg)) {
        $has = null;
    }
    // 站点直接把请求打到登录页：基本是密钥无效 / 页面接口被拦
    if ($msg !== null && preg_match('/请登录|登录后再操作|login/i', (string) $msg)) {
        $has = null;
        $msg = '站点返回登录页：token 可能无效或已过期';
    }

    return [
        'has_cert' => $has,
        'message'  => $msg !== null ? (string) $msg : ($has === true ? '检测到证书' : ($has === false ? '未检测到证书' : '响应字段无法识别')),
        'raw'      => mb_substr($body, 0, 800),
    ];
}

function cert_api_run_handle($ch, array $ep, float $started = 0.0): array
{
    if ($started <= 0) {
        $started = microtime(true);
    }
    $body = curl_multi_getcontent($ch);
    $errno = curl_errno($ch);
    $error = curl_error($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
    $latency = (int) round((microtime(true) - $started) * 1000);
    $base = [
        'id'         => (int) ($ep['id'] ?? 0),
        'name'       => cert_api_endpoint_text($ep),
        'ok'         => false,
        'has_cert'   => null,
        'http_code'  => $code,
        'latency_ms' => $latency,
        'message'    => '',
        'raw'        => '',
    ];
    if ($errno) {
        $base['message'] = '请求失败：' . $error;
        return $base;
    }
    if ($code < 200 || $code >= 300) {
        $base['message'] = $code === 0 ? '请求超时或站点无响应（可在接口里调大超时）' : ('HTTP ' . $code);
        $base['raw'] = mb_substr((string) $body, 0, 800);
        return $base;
    }
    $parsed = cert_api_interpret($ep, (string) $body);
    $base['ok'] = true;
    $base['has_cert'] = $parsed['has_cert'];
    $base['message'] = $parsed['message'];
    $base['raw'] = $parsed['raw'];
    // 顺带解析证书编号、到期时间与站点返回的状态文本，供「证书状态检测」使用
    $meta = cert_api_payload_meta(json_decode((string) $body, true));
    $base['cert_id'] = $meta['cert_id'];
    $base['expire_ts'] = $meta['expire_ts'];
    $base['expire_at'] = $meta['expire_at'];
    $base['days_left'] = $meta['days_left'];
    $base['state_text'] = $meta['state_text'];
    $base['cert_name'] = $meta['cert_name'] ?? '';
    $base['expire_from'] = $meta['expire_from'] ?? '';
    // 证书指纹：同一条证书可能被多个站点返回，前台按指纹去重
    $fp = '';
    $decoded = json_decode((string) $body, true);
    if (is_array($decoded)) {
        foreach (['mobileprovision', 'mobileprovision_base64', 'mp'] as $mpKey) {
            $mp = cert_api_find_recursive($decoded, [$mpKey]);
            if (is_string($mp) && strlen($mp) > 500) {
                $fp = substr(md5($mp), 0, 12);
                break;
            }
        }
    }
    $base['cert_fp'] = $fp;
    return $base;
}

/**
 * 并行查询所有启用接口
 * @return array<int, array> endpoint result list
 */
function cert_api_check_all(string $udid, ?array $endpoints = null): array
{
    $udid = strtoupper(trim($udid));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        return [];
    }
    if ($endpoints === null) {
        cert_api_ensure_table();
        $eps = cert_api_rows(true);
    } else {
        $eps = $endpoints;
    }
    if (!$eps) {
        return [];
    }
    if (!function_exists('curl_multi_init')) {
        // curl 扩展缺失时不做请求，避免接口页面直接报致命错误
        $out = [];
        foreach ($eps as $ep) {
            $out[] = [
                'id' => (int) $ep['id'], 'name' => cert_api_endpoint_text($ep),
                'ok' => false, 'has_cert' => null, 'http_code' => 0,
                'latency_ms' => 0, 'message' => '服务器缺少 curl 扩展，无法请求外部接口', 'raw' => '',
            ];
        }
        return $out;
    }

    $mh = curl_multi_init();
    $handles = [];
    foreach ($eps as $ep) {
        $ch = cert_api_prepare($ep, $udid);
        curl_multi_add_handle($mh, $ch);
        $handles[(int) $ep['id']] = ['ch' => $ch, 'ep' => $ep, 'started' => microtime(true)];
    }
    do {
        $status = curl_multi_exec($mh, $running);
        if ($running) {
            curl_multi_select($mh, 1.0);
        }
    } while ($running && $status === CURLM_OK);

    $out = [];
    foreach ($handles as $id => $item) {
        $out[] = cert_api_run_handle($item['ch'], $item['ep'], $item['started']);
        curl_multi_remove_handle($mh, $item['ch']);
        curl_close($item['ch']);
    }
    curl_multi_close($mh);
    return $out;
}

/**
 * 批量查询多个 UDID：所有接口并行，返回 [udid => 结果列表]
 */
function cert_api_check_many(array $udids): array
{
    $clean = [];
    foreach ($udids as $u) {
        $u = strtoupper(trim((string) $u));
        if ($u !== '' && preg_match('/^[0-9A-F-]{8,64}$/', $u)) {
            $clean[$u] = true;
        }
    }
    $udids = array_keys($clean);
    if (!$udids) {
        return [];
    }
    $eps = cert_api_rows(true);
    if (!$eps) {
        return array_fill_keys($udids, []);
    }
    if (!function_exists('curl_multi_init')) {
        return array_fill_keys($udids, []);
    }

    $mh = curl_multi_init();
    $handles = [];
    foreach ($udids as $udid) {
        foreach ($eps as $ep) {
            $ch = cert_api_prepare($ep, $udid);
            curl_multi_add_handle($mh, $ch);
            $handles[] = ['udid' => $udid, 'ch' => $ch, 'ep' => $ep, 'started' => microtime(true)];
        }
    }
    do {
        $status = curl_multi_exec($mh, $running);
        if ($running) {
            curl_multi_select($mh, 1.0);
        }
    } while ($running && $status === CURLM_OK);

    $map = [];
    foreach ($handles as $item) {
        $map[$item['udid']][] = cert_api_run_handle($item['ch'], $item['ep'], $item['started']);
        curl_multi_remove_handle($mh, $item['ch']);
        curl_close($item['ch']);
    }
    curl_multi_close($mh);
    foreach ($udids as $udid) {
        if (!isset($map[$udid])) {
            $map[$udid] = [];
        }
    }
    return $map;
}

/**
 * 按站点域名找到已配置的证书站接口（仅取启用记录）
 */
function cert_api_find_endpoint(string $host): ?array
{
    cert_api_ensure_table();
    $rows = cert_api_rows(true);
    foreach ($rows as $row) {
        $urlHost = strtolower((string) parse_url((string) ($row['url'] ?? ''), PHP_URL_HOST));
        if ($urlHost === strtolower($host)) {
            return $row;
        }
    }
    return null;
}

/**
 * 证书站通用 JSON 请求（内存中完成，不落盘）
 */
function cert_api_json_request(string $url, ?array $payload, string $token, int $timeoutMs = 8000): array
{
    $ch = curl_init($url);
    $headers = ['Accept: application/json'];
    if ($token !== '') {
        $headers[] = 'Authorization: Bearer ' . $token;
    }
    $body = null;
    if ($payload !== null) {
        $body = json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
        $headers[] = 'Content-Type: application/json';
    }
    curl_setopt_array($ch, [
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_CONNECTTIMEOUT_MS => min(5000, $timeoutMs),
        CURLOPT_TIMEOUT_MS => $timeoutMs,
        CURLOPT_FOLLOWLOCATION => true,
        CURLOPT_MAXREDIRS => 3,
        CURLOPT_SSL_VERIFYPEER => true,
        CURLOPT_SSL_VERIFYHOST => 2,
        CURLOPT_HTTPHEADER => $headers,
        CURLOPT_USERAGENT => 'YiXiangSign-CertBridge/1.0',
    ]);
    if ($payload !== null) {
        curl_setopt($ch, CURLOPT_POST, true);
        curl_setopt($ch, CURLOPT_POSTFIELDS, $body);
    }
    $raw = curl_exec($ch);
    $errno = curl_errno($ch);
    $error = curl_error($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);
    if ($errno) {
        return ['ok' => false, 'message' => '请求失败：' . $error, 'http_code' => $code];
    }
    if ($code < 200 || $code >= 300) {
        return ['ok' => false, 'message' => 'HTTP ' . $code, 'http_code' => $code, 'raw' => mb_substr((string) $raw, 0, 300)];
    }
    return ['ok' => true, 'http_code' => $code, 'raw' => (string) $raw];
}

/**
 * 按 UDID 从速云签/华阳签拉取证书。
 * 走证书站公开接口 `/api/v1/public/device/search`，只需要「证书站地址 + 对接 Token」，
 * 不再依赖登录后的短期 access token，也不会消耗下载次数。
 * 证书内容只在内存中返回 base64，不写数据库、不落盘、不保存 p12/mobileprovision。
 *
 * @return array{ok:bool,message?:string,p12?:string,mp?:string,password?:string,kid?:string,name?:string,status?:string,size?:int}
 */
function cert_api_fetch_cert_zip(string $udid, string $host = 'cert.suyunc.com'): array
{
    $udid = strtoupper(trim($udid));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        return ['ok' => false, 'message' => 'UDID 格式不对'];
    }
    $ep = cert_api_find_endpoint($host);
    if (!$ep) {
        return ['ok' => false, 'message' => '证书站未配置：' . $host];
    }
    $token = trim((string) ($ep['auth_value'] ?? ''));
    if ($token === '') {
        return ['ok' => false, 'message' => '证书站 Token 为空'];
    }

    // 华阳签的公开接口在 api.ihyys.cn，速云签在自身域名；两站都不再走登录态。
    $publicBase = [
        'cert.suyunc.com' => 'https://cert.suyunc.com',
        'cer.ihyys.cn'    => 'https://api.ihyys.cn',
    ][$host] ?? ('https://' . $host);
    $endpointUrl = trim((string) ($ep['url'] ?? ''));
    if (strpos($endpointUrl, '/api/v1/public/device/search') !== false) {
        $url = $endpointUrl;
    } else {
        $url = rtrim($publicBase, '/') . '/api/v1/public/device/search';
    }

    $payload = ['udid' => $udid, 'token' => $token, 'status' => 'normal'];
    $resp = cert_api_json_request($url, $payload, '');
    if (!$resp['ok']) {
        return ['ok' => false, 'message' => '证书查询失败：' . $resp['message']];
    }
    $json = json_decode($resp['raw'], true);
    if (!is_array($json) || (int) ($json['code'] ?? -1) !== 0) {
        return ['ok' => false, 'message' => (string) ($json['message'] ?? '证书站返回异常')];
    }
    $devices = $json['data']['devices'] ?? [];
    if (!is_array($devices) || count($devices) === 0) {
        return ['ok' => false, 'message' => '证书站没有这台设备的证书记录'];
    }

    $data = null;
    foreach ($devices as $item) {
        if (is_array($item) && !empty($item['p12']) && !empty($item['mobileprovision'])) {
            $data = $item;
            if (($item['status'] ?? '') === 'normal') break;
        }
    }
    if (!$data) {
        return ['ok' => false, 'message' => '证书站返回的证书内容为空'];
    }

    $p12 = (string) $data['p12'];
    $mp  = (string) $data['mobileprovision'];
    $pwd = trim((string) ($data['p12_password'] ?? '1'));
    if ($pwd === '') $pwd = '1';

    return [
        'ok'       => true,
        'p12'      => $p12,
        'mp'       => $mp,
        'password' => $pwd,
        'kid'      => (string) ($data['device_id'] ?? ($data['id'] ?? '')),
        'name'     => (string) ($data['name'] ?? ''),
        'status'   => (string) ($data['status'] ?? 'normal'),
        'expire'   => (int) ($data['warranty_expiration_time'] ?? 0),
        'size'     => strlen(base64_decode($p12)) + strlen(base64_decode($mp)),
    ];
}

/**
 * 递归找出所有「同时带 p12 与 mobileprovision」的证书节点
 */
function cert_api_collect_payload_nodes($data, array &$nodes, int $depth = 0): void
{
    if (!is_array($data) || $depth > 8) {
        return;
    }
    $hasP12 = false;
    $hasMp = false;
    foreach ($data as $k => $v) {
        if (!is_string($k) || !is_scalar($v)) {
            continue;
        }
        $nk = strtolower($k);
        if ($nk === 'p12' || $nk === 'p12_base64') {
            $hasP12 = true;
        } elseif ($nk === 'mobileprovision' || $nk === 'mobileprovision_base64' || $nk === 'mp') {
            $hasMp = true;
        }
    }
    if ($hasP12 && $hasMp) {
        $nodes[] = $data;
        // 不能就此收手：有的站点把多本证书嵌在同一个节点下面，继续往下找，重复的靠描述文件指纹去重
    }
    foreach ($data as $v) {
        if (is_array($v)) {
            cert_api_collect_payload_nodes($v, $nodes, $depth + 1);
        }
    }
}

/**
 * 按 UDID 把所有证书站里能拿到的证书（p12 + mobileprovision）全部收集出来。
 * 有的设备在多个站点都有证书，这里一本都不漏；只在内存里返回 base64，不落盘。
 */
function cert_api_collect_certs(string $udid, bool $forceHealth = false, bool $includeHidden = false): array
{
    $udid = strtoupper(trim($udid));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        return [];
    }
    cert_api_ensure_table();
    $out = [];
    foreach (cert_api_rows(true) as $ep) {
        $ch = cert_api_prepare($ep, $udid);
        if (!$ch) {
            continue;
        }
        $body = curl_exec($ch);
        $code = (int) curl_getinfo($ch, CURLINFO_HTTP_CODE);
        curl_close($ch);
        if ($code < 200 || $code >= 300 || !is_string($body) || $body === '') {
            continue;
        }
        $json = json_decode($body, true);
        if (!is_array($json)) {
            continue;
        }
        $nodes = [];
        cert_api_collect_payload_nodes($json, $nodes);
        foreach ($nodes as $node) {
            $p12 = (string) ($node['p12'] ?? ($node['p12_base64'] ?? ''));
            $mp = (string) ($node['mobileprovision'] ?? ($node['mobileprovision_base64'] ?? ($node['mp'] ?? '')));
            if ($p12 === '' || $mp === '') {
                continue;
            }
            $pwd = trim((string) ($node['p12_password'] ?? ''));
            if ($pwd === '') {
                $pwd = '1';
            }
            $meta = cert_api_payload_meta($node);
            $state = cert_api_state_of(true, $meta, '');

            // 站点说「正常」不算数：直接问 Apple OCSP 拿真实吊销状态，
            // 并按证书签发时间算年龄，超过 365 天 / 已过期的一律不再显示。
            $mpBin = cert_api_decode_blob($mp);
            $health = $mpBin !== '' ? cert_health_check($mpBin, 21600, $forceHealth) : ['ok' => false];
            if (!empty($health['ok']) && !$includeHidden && !cert_health_visible($health)) {
                continue;
            }
            if (!empty($health['ok']) && in_array($health['state'], ['revoked', 'expired', 'expiring', 'too_old', 'valid'], true)) {
                $state = ['status' => $health['state'], 'label' => $health['label']];
            }

            $name = trim((string) ($node['name'] ?? ($node['pname'] ?? ($node['cert_name'] ?? ''))));
            if ($name === '') {
                $name = cert_api_endpoint_text($ep);
            }
            $expireAt = $meta['expire_at'];
            $daysLeft = $meta['expire_ts'] !== null
                ? (int) floor(($meta['expire_ts'] - time()) / 86400)
                : null;
            if (!empty($health['ok']) && !empty($health['expire_at'])) {
                $expireAt = $health['expire_at'];
                $daysLeft = $health['days_left'];
            }
            $out[] = [
                'id'          => (string) ($node['device_id'] ?? ($node['id'] ?? '')),
                'source'      => cert_api_endpoint_text($ep),
                'source_id'   => (int) ($ep['id'] ?? 0),
                'name'        => $name,
                'p12'         => $p12,
                'mobileprovision' => $mp,
                'password'    => $pwd,
                'state'       => $state['status'],
                'state_label' => $state['label'],
                'expire_at'   => $expireAt,
                'days_left'   => $daysLeft,
                'issued_at'   => (string) ($health['issued_at'] ?? ''),
                'age_days'    => $health['age_days'] ?? null,
                'ocsp_status' => (string) ($health['ocsp_status'] ?? ''),
                'checked_at'  => (string) ($health['checked_at'] ?? ''),
                'size'        => strlen((string) base64_decode($p12, true)) + strlen($mpBin),
            ];
        }
    }
    // 去重只认描述文件内容本身。
    // 以前还额外按「name|expire_at」去重：同一台设备的两本证书只要名字和到期时间一样，
    // 第二本就被当成重复丢掉（用户 UDID 实际有 2 本，App 只拉到 1 本）。
    $seen = [];
    $uniq = [];
    foreach ($out as $c) {
        $fp = md5((string) $c['mobileprovision']);
        if (isset($seen[$fp])) {
            continue;
        }
        $seen[$fp] = true;
        $uniq[] = $c;
    }
    return $uniq;
}

function cert_api_result_summary(array $source): array
{
    return [
        'id'         => (int) ($source['id'] ?? 0),
        'name'       => (string) ($source['name'] ?? ''),
        'ok'         => (bool) ($source['ok'] ?? false),
        'has_cert'   => $source['has_cert'] ?? null,
        'http_code'  => (int) ($source['http_code'] ?? 0),
        'latency_ms' => (int) ($source['latency_ms'] ?? 0),
        'message'    => (string) ($source['message'] ?? ''),
    ];
}

/**
 * 综合本地证书 + 多接口结果
 */
function cert_check_with_apis(string $udid, bool $includeLocal = true): array
{
    $udid = strtoupper(trim($udid));
    $local = $includeLocal
        ? cert_check_by_udid($udid)
        : ['udid' => $udid, 'has_cert' => false, 'cert_count' => 0, 'cert_names' => []];
    $sources = cert_api_check_all($udid);
    $hitCount = 0;
    foreach ($sources as $s) {
        if (($s['has_cert'] ?? null) === true) {
            $hitCount++;
        }
    }
    return [
        'udid'       => $udid,
        'has_cert'   => (bool) ($local['has_cert'] || $hitCount > 0),
        'cert_count' => (int) $local['cert_count'] + $hitCount,
        'cert_names' => $local['cert_names'],
        'local'      => [
            'has_cert'   => (bool) $local['has_cert'],
            'cert_count' => (int) $local['cert_count'],
        ],
        'api_total'  => count($sources),
        'api_hit'    => $hitCount,
        'sources'    => array_map('cert_api_result_summary', $sources),
    ];
}

function cert_api_is_bare_domain(string $url): bool
{
    $p = parse_url(trim($url));
    if (!$p || empty($p['scheme']) || empty($p['host'])) {
        return false;
    }
    $path = trim((string) ($p['path'] ?? ''));
    return ($path === '' || $path === '/') && !isset($p['query']);
}

/** 后台编辑时把已识别的标准接口地址缩回域名，方便下次只改域名 */
function cert_api_short_url(string $url): string
{
    $p = parse_url(trim($url));
    if (!$p || empty($p['scheme']) || empty($p['host'])) {
        return $url;
    }
    $known = [
        '/api/v1/frontend/devicelist/list',
        '/api/v1/frontend/tool/checkCert',
        '/api/v1/tool/checkCert',
        '/api/tool/checkCert',
        '/api/v1/checkCert',
        '/api/checkCert',
        '/api/v1/partner/cert/check',
        '/api/v1/cert/check',
        '/api/cert/check',
        '/cert/check',
        '/api/check',
    ];
    $path = rtrim((string) ($p['path'] ?? ''), '/');
    if (!in_array($path, $known, true)) {
        return $url;
    }
    return $p['scheme'] . '://' . $p['host'] . (!empty($p['port']) ? ':' . $p['port'] : '') . '/';
}

function cert_api_same_origin(string $a, string $b): bool
{
    $pa = parse_url(trim($a));
    $pb = parse_url(trim($b));
    if (!$pa || !$pb || empty($pa['host']) || empty($pb['host'])) {
        return false;
    }
    $schemeA = strtolower((string) ($pa['scheme'] ?? 'https'));
    $schemeB = strtolower((string) ($pb['scheme'] ?? 'https'));
    return $schemeA === $schemeB
        && strtolower($pa['host']) === strtolower($pb['host'])
        && (int) ($pa['port'] ?? 0) === (int) ($pb['port'] ?? 0);
}

function cert_api_probe(string $url, string $method, string $param, string $udid, string $token = '', string $tokenHeader = 'Authorization', string $contentType = 'json'): array
{
    $method = strtoupper($method) === 'POST' ? 'POST' : 'GET';
    $ch = curl_init();
    $headers = ['Accept: application/json'];
    if ($token !== '') {
        $headers[] = $tokenHeader !== '' ? ($tokenHeader . ': ' . $token) : ('Authorization: ' . $token);
    }
    if ($method === 'GET') {
        $query = [];
        if (($pos = strpos($url, '?')) !== false) {
            parse_str(substr($url, $pos + 1), $query);
            $url = substr($url, 0, $pos);
        }
        $query[$param] = $udid;
        if ($token !== '') {
            $query['token'] = $token;
        }
        curl_setopt($ch, CURLOPT_URL, $url . '?' . http_build_query($query));
    } else {
        curl_setopt($ch, CURLOPT_URL, $url);
        curl_setopt($ch, CURLOPT_POST, true);
        $payload = [$param => $udid];
        if ($token !== '') {
            $payload['token'] = $token;
        }
        if (strtolower($contentType) === 'form') {
            $headers[] = 'Content-Type: application/x-www-form-urlencoded';
            curl_setopt($ch, CURLOPT_POSTFIELDS, http_build_query($payload));
        } else {
            $headers[] = 'Content-Type: application/json';
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($payload, JSON_UNESCAPED_UNICODE));
        }
    }
    curl_setopt($ch, CURLOPT_RETURNTRANSFER, true);
    curl_setopt($ch, CURLOPT_FOLLOWLOCATION, true);
    curl_setopt($ch, CURLOPT_MAXREDIRS, 2);
    curl_setopt($ch, CURLOPT_CONNECTTIMEOUT_MS, 1500);
    curl_setopt($ch, CURLOPT_TIMEOUT_MS, 3000);
    curl_setopt($ch, CURLOPT_SSL_VERIFYPEER, true);
    curl_setopt($ch, CURLOPT_SSL_VERIFYHOST, 2);
    curl_setopt($ch, CURLOPT_USERAGENT, 'YiXiangSign-CertBridge/1.0');
    curl_setopt($ch, CURLOPT_HTTPHEADER, $headers);
    $body = (string) curl_exec($ch);
    $code = (int) curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
    $type = (string) curl_getinfo($ch, CURLINFO_CONTENT_TYPE);
    curl_close($ch);
    return ['code' => $code, 'body' => $body, 'type' => $type];
}

function cert_api_probe_is_api(array $r): bool
{
    $body = ltrim((string) ($r['body'] ?? ''));
    if ($body === '' || !in_array($body[0], ['{', '['], true)) {
        return false;
    }
    $code = (int) ($r['code'] ?? 0);
    return $code !== 404 && $code !== 405 && $code < 500;
}

function cert_api_probe_looks_cert(array $r): bool
{
    $body = strtolower((string) ($r['body'] ?? ''));
    return strpos($body, 'cert') !== false
        || strpos($body, 'udid') !== false
        || strpos($body, 'device') !== false
        || strpos($body, 'p12') !== false
        || strpos($body, 'mobileprovision') !== false;
}

/**
 * 在响应里递归找证书载荷：出现 p12 / mobileprovision / 证书编号，说明这个 UDID 有证书
 */
function cert_api_payload_has_cert($data): bool
{
    if (!is_array($data)) {
        return false;
    }
    foreach (['p12', 'mobileprovision', 'p12_url', 'mp_url', 'mobileprovision_url'] as $key) {
        if (!empty($data[$key]) && is_string($data[$key])) {
            return true;
        }
    }
    foreach (['certificate', 'cert', 'certs', 'data', 'info', 'row', 'list'] as $key) {
        if (isset($data[$key]) && is_array($data[$key]) && cert_api_payload_has_cert($data[$key])) {
            return true;
        }
    }
    foreach ($data as $item) {
        if (is_array($item) && cert_api_payload_has_cert($item)) {
            return true;
        }
    }
    return false;
}

/**
 * 在响应里找证书编号
 */
function cert_api_payload_cert_id($data): string
{
    if (!is_array($data)) {
        return '';
    }
    foreach (['zsid', 'cert_id', 'certid', 'certificate_id', 'certificateId', 'p12id', 'kid', 'id'] as $key) {
        if (!empty($data[$key]) && is_scalar($data[$key])) {
            return (string) $data[$key];
        }
    }
    foreach (['certificate', 'cert', 'data', 'info', 'row'] as $key) {
        if (isset($data[$key]) && is_array($data[$key])) {
            $found = cert_api_payload_cert_id($data[$key]);
            if ($found !== '') {
                return $found;
            }
        }
    }
    return '';
}

/**
 * 只填域名时探测常见证书查询接口；返回 [url, method, content_type, auth_type|null, auth_key|null]
 */
function cert_api_discover(string $base, string $param, string $token = ''): array
{
    if (!function_exists('curl_init')) {
        throw new RuntimeException('服务器未启用 cURL，无法自动识别');
    }
    $p = parse_url($base);
    if (empty($p['host'])) {
        throw new RuntimeException('查询地址不是合法域名');
    }
    $scheme = strtolower((string) ($p['scheme'] ?? 'https')) === 'http' ? 'http' : 'https';
    $origin = $scheme . '://' . $p['host'] . (!empty($p['port']) ? ':' . $p['port'] : '');
    $probeUdid = '00008140-0018385E0C7B001C';
    $deadline = microtime(true) + 12;

    // 根地址本身如果是 JSON 接口，直接保留
    $root = cert_api_probe($origin . '/', 'GET', $param, $probeUdid);
    if (cert_api_probe_is_api($root)) {
        return [$origin . '/', 'GET', 'json', null, null];
    }

    $candidates = [
        '/public_service/query_cer',
        '/api/Getcertificate',
        '/api/getcertificate',
        '/api/Getcertificate/udid',
        '/api/open/certificate/' . rawurlencode($probeUdid),
        '/api/open/certificate',
        '/api/v1/frontend/devicelist/list',
        '/api/v1/frontend/tool/checkCert',
        '/api/v1/tool/checkCert',
        '/api/tool/checkCert',
        '/api/v1/checkCert',
        '/api/checkCert',
        '/api/checkcert',
        '/api/v1/partner/cert/check',
        '/api/v1/cert/check',
        '/api/cert/check',
        '/cert/check',
        '/api/check',
        '/api/v1/device/check',
        '/api/device/check',
        '/api/v1/device/udid',
        '/api/device/udid',
        '/api/v1/device/info',
        '/api/device/info',
        '/api/v1/udid/check',
        '/api/udid/check',
        '/api/v1/device/list',
        '/api/device/list',
        '/api/v1/cert/list',
        '/api/cert/list',
        '/api/getcert',
        '/api/certificate',
        '/api/v1/certificate',
        '/api/udidapi',
        '/api/v1/tool/udid',
        '/api/tool/udid',
    ];

    // 首页是 HTML 时，把它引用的 /api/... 路径也当成候选
    if (stripos((string) ($root['type'] ?? ''), 'html') !== false) {
        $html = (string) ($root['body'] ?? '');
        if (preg_match_all('#["\'](/api/[A-Za-z0-9_\-/\.]{2,100})["\']#', $html, $m)) {
            foreach (array_slice(array_values(array_unique($m[1])), 0, 24) as $path) {
                if (!in_array($path, $candidates, true)) {
                    $candidates[] = $path;
                }
            }
        }
    }

    $fallback = null;
    $tried = 0;
    // 先全部试 GET，再对前 20 个试 POST（证书站两种都有；POST 先表单再 JSON，云趣系只认表单）
    foreach ([['GET', 0, 'json'], ['POST', 20, 'form'], ['POST', 20, 'json']] as $round) {
        $method = $round[0];
        $limit = (int) $round[1];
        $enc = (string) $round[2];
        $n = 0;
        foreach ($candidates as $path) {
            if (microtime(true) > $deadline) {
                break 2;
            }
            if ($limit > 0 && $n >= $limit) {
                break;
            }
            $n++;
            // Dump 站用 x-dumpapp-token 头鉴权
            $isDump = strpos($path, '/api/open/certificate') !== false;
            $header = $isDump ? 'x-dumpapp-token' : 'Authorization';
            if ($isDump && $method === 'POST') {
                continue;
            }
            $r = cert_api_probe($origin . $path, $method, $param, $probeUdid, $token, $header, $enc);
            $tried++;
            if (!cert_api_probe_is_api($r)) {
                continue;
            }
            $json = json_decode((string) $r['body'], true);
            $hasPayload = is_array($json) && cert_api_payload_has_cert($json);
            if ($hasPayload || cert_api_probe_looks_cert($r)) {
                if ($isDump) {
                    return [$origin . '/api/open/certificate/{udid}', 'GET', 'json', 'header', 'x-dumpapp-token'];
                }
                return [$origin . $path, $method, $enc, $token !== '' ? 'body' : null, $token !== '' ? 'token' : null];
            }
            if ($fallback === null) {
                $fallback = $isDump
                    ? [$origin . '/api/open/certificate/{udid}', 'GET', 'json', 'header', 'x-dumpapp-token']
                    : [$origin . $path, $method, $enc, null, null];
            }
        }
    }
    if ($fallback !== null) {
        return $fallback;
    }
    throw new RuntimeException('没有自动识别到接口（已探测 ' . $tried . ' 个路径）。可以先用「接口类型」手动指定（通用签名站 / Dump 站 / 自定义），或直接填完整查询地址保存，再用下方 UDID 检测验证。');
}

/**
 * 读取后台表单，校验后返回 [字段数组, 错误信息]
 */
function cert_api_form_input(): array
{
    $name = trim((string) ($_POST['name'] ?? ''));
    $url  = trim((string) ($_POST['url'] ?? ''));
    if ($name === '') {
        return [null, '请填写接口名称'];
    }
    if ($url === '' || !preg_match('#^https?://#i', $url)) {
        return [null, '查询地址必须是以 http:// 或 https:// 开头的完整地址'];
    }
    $method = strtoupper(trim((string) ($_POST['method'] ?? 'GET')));
    if (!in_array($method, ['GET', 'POST'], true)) {
        $method = 'GET';
    }
    $contentType = strtolower(trim((string) ($_POST['content_type'] ?? 'json'))) === 'form' ? 'form' : 'json';
    $udidParam = mb_substr(trim((string) ($_POST['udid_param'] ?? 'udid')) ?: 'udid', 0, 64);
    $authValue = trim((string) ($_POST['auth_value'] ?? ''));
    $autoAuthType = null;
    $warning = null;
    $preset = trim((string) ($_POST['preset'] ?? 'auto'));
    $bare = cert_api_is_bare_domain($url);

    // 手动指定站点类型：按模板拼地址，不探测，永远不会“识别不到”
    if ($bare && in_array($preset, ['v3', 'hiuc', 'dump', 'neicexia'], true)) {
        $parts = parse_url($url);
        $scheme = strtolower((string) ($parts['scheme'] ?? 'https')) === 'http' ? 'http' : 'https';
        $origin = $scheme . '://' . $parts['host'] . (!empty($parts['port']) ? ':' . $parts['port'] : '');
        if ($preset === 'v3') {
            $url = $origin . '/api/Getcertificate';
            $method = 'POST';
            $contentType = 'form';
            $autoAuthType = 'body';
            $_POST['auth_key'] = 'token';
            $_POST['udid_param'] = 'udid';
        } elseif ($preset === 'hiuc') {
            $url = $origin . '/api/getcertificate';
            $method = 'POST';
            $contentType = 'form';
            $autoAuthType = 'body';
            $_POST['auth_key'] = 'token';
            $_POST['udid_param'] = 'udid';
        } elseif ($preset === 'neicexia') {
            $url = $origin . '/public_service/query_cer';
            $method = 'POST';
            $contentType = 'form';
            $autoAuthType = 'body';
            $_POST['auth_key'] = 'token';
            $_POST['udid_param'] = 'udid';
            $_POST['has_cert_path'] = 'Data.udid_batch_no';
        } else {
            $url = $origin . '/api/open/certificate/{udid}';
            $method = 'GET';
            $contentType = 'json';
            $autoAuthType = 'header';
            $_POST['auth_key'] = 'x-dumpapp-token';
        }
    } elseif ($preset === 'auto' && $bare) {
        $editId = (int) ($_POST['id'] ?? 0);
        $old = $editId > 0 ? cert_api_row($editId) : null;
        if ($old && cert_api_same_origin($url, (string) ($old['url'] ?? ''))) {
            // 编辑已有接口时只换域名，沿用原来已验证的路径和请求方式
            $url = (string) $old['url'];
            $method = strtoupper((string) ($old['method'] ?? 'GET')) === 'POST' ? 'POST' : 'GET';
            $contentType = strtolower((string) ($old['content_type'] ?? 'json')) === 'form' ? 'form' : 'json';
        } else {
            try {
                $found = cert_api_discover($url, $udidParam, $authValue);
                $url = (string) $found[0];
                $method = (string) $found[1];
                $contentType = (string) $found[2];
                $autoAuthType = $found[3] ?? null;
                if (!empty($found[4])) {
                    $_POST['auth_key'] = (string) $found[4];
                }
            } catch (Throwable $e) {
                // 识别失败不再阻断保存：按用户填的地址原样入库，再去用 UDID 检测验证
                $warning = $e->getMessage();
            }
        }
    }
    // 云趣（hiuc）风格：POST /api/getcertificate，body 里 token + udid，data 是证书对象
    if (strpos($url, '/api/getcertificate') !== false || strpos($url, '/api/Getcertificate') !== false) {
        if ($autoAuthType === null && $authValue !== '') {
            $autoAuthType = 'body';
        }
        $postedPath = trim((string) ($_POST['has_cert_path'] ?? ''));
        if ($postedPath === '' || $postedPath === 'data.devices' || $postedPath === 'data.has_cert') {
            $_POST['has_cert_path'] = 'data';
        }
    }
    $authType = trim((string) ($_POST['auth_type'] ?? 'none'));
    if ($autoAuthType !== null && in_array($authType, ['', 'none'], true)) {
        $authType = $autoAuthType;
        $postedKey = trim((string) ($_POST['auth_key'] ?? ''));
        if ($postedKey === '' || strcasecmp($postedKey, 'Authorization') === 0) {
            $_POST['auth_key'] = $autoAuthType === 'header' ? 'x-dumpapp-token' : 'token';
        }
    }
    if (!in_array($authType, ['none', 'bearer', 'header', 'query', 'body'], true)) {
        $authType = 'none';
    }
    $authKey = trim((string) ($_POST['auth_key'] ?? ''));
    $headers = trim((string) ($_POST['headers_json'] ?? ''));
    if ($headers !== '') {
        $decoded = json_decode($headers, true);
        if (!is_array($decoded)) {
            return [null, '额外 Headers 不是合法的 JSON 对象'];
        }
    }
    $params = trim((string) ($_POST['params_json'] ?? ''));
    if ($params !== '') {
        $decoded = json_decode($params, true);
        if (!is_array($decoded)) {
            return [null, '额外参数不是合法的 JSON 对象'];
        }
    }
    $timeout = (int) ($_POST['timeout_ms'] ?? 4000);
    $timeout = max(500, min(15000, $timeout));

    return [[
        'name'           => mb_substr($name, 0, 64),
        'url'            => mb_substr($url, 0, 500),
        'method'         => $method,
        'auth_type'      => $authType,
        'auth_key'       => mb_substr($authKey, 0, 64),
        'auth_value'     => mb_substr($authValue, 0, 255),
        'udid_param'     => $udidParam,
        'content_type'   => $contentType,
        'headers_json'   => $headers !== '' ? $headers : null,
        'params_json'    => $params !== '' ? $params : null,
        'body_template'  => trim((string) ($_POST['body_template'] ?? '')) ?: null,
        'has_cert_path'  => mb_substr(trim((string) ($_POST['has_cert_path'] ?? '')), 0, 128),
        'message_path'   => mb_substr(trim((string) ($_POST['message_path'] ?? '')), 0, 128) ?: null,
        'success_values' => trim((string) ($_POST['success_values'] ?? '')) ?: null,
        'verify_ssl'     => !empty($_POST['verify_ssl']) ? 1 : 0,
        'timeout_ms'     => $timeout,
        'status'         => !empty($_POST['status']) ? 1 : 0,
        'sort'           => (int) ($_POST['sort'] ?? 0),
        'note'           => mb_substr(trim((string) ($_POST['note'] ?? '')), 0, 255) ?: null,
    ], null, $warning];
}


/* ===================== 证书状态检测（过期 / 封禁 / 注销） ===================== */

/**
 * 递归按候选键名取值，兼容各证书站五花八门的字段命名。
 */
function cert_api_find_recursive($data, array $keys, int $depth = 0)
{
    if ($depth > 6) {
        return null;
    }
    if (!is_array($data)) {
        return null;
    }
    $norm = function (string $s): string {
        return str_replace(['_', '-', ' '], '', strtolower($s));
    };
    $wanted = array_map($norm, $keys);
    foreach ($data as $k => $v) {
        if (is_array($v)) {
            continue;
        }
        if (in_array($norm((string) $k), $wanted, true) && $v !== null && $v !== '') {
            return $v;
        }
    }
    foreach ($data as $v) {
        if (is_array($v)) {
            $r = cert_api_find_recursive($v, $keys, $depth + 1);
            if ($r !== null) {
                return $r;
            }
        }
    }
    return null;
}

/** 把各种写法的到期时间统一成时间戳 */
function cert_api_parse_time($value): ?int
{
    if ($value === null || $value === '' || is_array($value)) {
        return null;
    }
    if (is_numeric($value)) {
        $n = (float) $value;
        // 秒 / 毫秒
        if ($n > 100000000000) {
            $n = $n / 1000;
        }
        if ($n > 1000000000) {
            return (int) $n;
        }
        return null;
    }
    $raw = trim((string) $value);
    if ($raw === '') {
        return null;
    }
    $raw = str_replace(['年', '月'], '-', str_replace('日', '', $raw));
    $raw = str_replace('/', '-', $raw);
    foreach (['Y-m-d H:i:s', 'Y-m-d H:i', 'Y-m-d', 'Y.m.d', 'd-m-Y'] as $fmt) {
        $dt = DateTime::createFromFormat($fmt, $raw);
        if ($dt instanceof DateTime) {
            return $dt->getTimestamp();
        }
    }
    $ts = strtotime($raw);
    return $ts ?: null;
}

/**
 * 从证书站返回里提取证书编号、到期时间和原始状态文本。
 */
function cert_api_payload_meta($data): array
{
    $certId = '';
    if (is_array($data)) {
        $id = cert_api_find_recursive($data, ['zsid', 'cert_id', 'certid', 'certificate_id', 'certificateid', 'p12id', 'kid', 'udid_batch_no', 'cer_batch_no']);
        if ($id === null) {
            $id = cert_api_payload_cert_id($data);
        }
        if (is_scalar($id)) {
            $certId = trim((string) $id);
        }
    }

    // 按优先级逐个字段名找：不同证书站把到期时间放在完全不同的键上
    // 速云签 data.devices[].expire_time、云趣/心语签 data.warranty_time，都不能靠一次模糊匹配撞运气
    $expireKeys = [
        'expire_time', 'expiretime', 'expire_at', 'expireat', 'expires_time', 'expires_at', 'expires',
        'expiration_time', 'expirationtime', 'expiration', 'expiration_date', 'expire_date',
        'end_time', 'endtime', 'end_date', 'enddate', 'valid_to', 'validto', 'valid_until',
        'not_after', 'notafter', 'deadline', 'expiry', 'expiry_date', 'expire',
        'warranty_time', 'warranty_expiration_time',
        '到期时间', '过期时间', '有效期至', '到期日期',
    ];
    $expireTs = null;
    $expireFrom = '';
    foreach ($expireKeys as $k) {
        $v = cert_api_find_recursive($data, [$k]);
        $ts = cert_api_parse_time($v);
        if ($ts !== null) {
            $expireTs = $ts;
            $expireFrom = $k;
            break;
        }
    }
    // 站点把到期时间写在提示文字里（例如「有效期至 2027-08-16」），从文本里再兜一层
    if ($expireTs === null && is_array($data)) {
        $flat = json_encode($data, JSON_UNESCAPED_UNICODE);
        if (is_string($flat)
            && preg_match('/(?:有效期|到期|失效|expire[a-z_]*)[^0-9]{0,12}(20\d{2}[-\/.年]\d{1,2}[-\/.月]\d{1,2}(?:\s+\d{1,2}:\d{2}(?::\d{2})?)?)/iu', $flat, $m)) {
            $expireTs = cert_api_parse_time($m[1]);
            $expireFrom = 'text';
        }
    }

    $daysLeft = cert_api_find_recursive($data, ['remain_days', 'remaindays', 'surplus_days', 'left_days', 'days_left', 'days', 'day', 'surplus']);
    $daysLeft = is_numeric($daysLeft) ? (int) $daysLeft : null;

    $stateRaw = cert_api_find_recursive($data, [
        'cert_status', 'certstatus', 'status_text', 'state', 'status', 'is_revoked', 'revoked',
        'is_banned', 'banned', 'ban', 'is_disabled', 'disabled', 'is_valid', 'valid',
    ]);
    $stateText = is_scalar($stateRaw) ? trim((string) $stateRaw) : '';

    $nameRaw = cert_api_find_recursive($data, ['cert_name', 'pname', 'name', 'cn', 'common_name']);
    $certName = is_scalar($nameRaw) ? trim((string) $nameRaw) : '';
    if (mb_strlen($certName) > 80) {
        $certName = mb_substr($certName, 0, 80);
    }

    return [
        'cert_id'     => $certId,
        'cert_name'   => $certName,
        'expire_ts'   => $expireTs,
        'expire_at'   => $expireTs ? date('Y-m-d H:i:s', $expireTs) : '',
        'days_left'   => $daysLeft,
        'state_text'  => $stateText,
        'expire_from' => $expireFrom,
    ];
}

/** 把「是否有证书 + 到期时间 + 状态文本」归成一个可读状态 */
function cert_api_state_of(bool $hasCert, array $meta, string $message = ''): array
{
    $blob = strtolower($meta['state_text'] . ' ' . $message);
    $revokedWords = ['revoke', 'revoked', 'banned', 'ban', 'blocked', 'suspend', 'invalid', 'disabled',
                     '注销', '封禁', '封停', '拉黑', '撤销', '吊销', '失效'];
    foreach ($revokedWords as $w) {
        if ($blob !== '' && mb_strpos($blob, $w) !== false) {
            return ['status' => 'revoked', 'label' => '已注销 / 封禁'];
        }
    }

    if (!$hasCert) {
        return ['status' => 'none', 'label' => '无证书'];
    }

    $now = time();
    $ts = $meta['expire_ts'];
    $days = $meta['days_left'];
    if ($ts !== null) {
        $days = (int) floor(($ts - $now) / 86400);
    }
    if ($days !== null && $days < 0) {
        return ['status' => 'expired', 'label' => '已过期'];
    }
    if ($days !== null && $days <= 7) {
        return ['status' => 'expiring', 'label' => '即将过期'];
    }
    if ($days === null && $ts === null) {
        return ['status' => 'valid', 'label' => '正常（站点未返回到期时间）'];
    }
    return ['status' => 'valid', 'label' => '正常'];
}

/**
 * 证书状态检测：并行查询指定接口（不指定则查全部启用接口），
 * 返回每个站点的证书编号、到期时间、剩余天数与状态（正常 / 即将过期 / 已过期 / 已注销封禁）。
 */
/**
 * 本地证书库逐本真实体检（不问任何证书站）：
 * 从 certs 表拿描述文件 → 提取开发者证书 → Apple OCSP，并判断该设备是否在名单里。
 */
function cert_api_local_health(string $udid): array
{
    $out = [];
    try {
        $rows = DB::all('SELECT `id`,`name`,`prov_path`,`status` FROM `certs` ORDER BY `id` ASC');
    } catch (Throwable $e) {
        return $out;
    }
    foreach ($rows as $r) {
        $path = (string) ($r['prov_path'] ?? '');
        if ($path === '') continue;
        $abs = $path[0] === '/' ? $path : (BASE_PATH . '/' . ltrim($path, '/'));
        if (!is_file($abs)) continue;
        $prov = Provision::parse($abs);
        $deviceOK = $prov['raw_ok'] ? Provision::allowsUdid($prov, $udid) : null;
        if ($deviceOK === false) continue; // 这本本来就装不到该设备，不占列表
        $h = cert_health_check((string) file_get_contents($abs), 21600, false);
        $label = (string) $h['label'];
        if (!empty($h['revoked'])) $label = '已被 Apple 吊销 / 封禁';
        $out[] = [
            'id'          => 0,
            'name'        => '本地证书 · ' . (string) $r['name'],
            'cert_name'   => (string) ($h['subject'] ?? ''),
            'has_cert'    => true,
            'cert_id'     => (string) ($r['id'] ?? ''),
            'expire_at'   => (string) ($h['expire_at'] ?? ''),
            'days_left'   => $h['days_left'] ?? null,
            'state'       => (string) $h['state'],
            'state_label' => $label . ($h['age_days'] !== null ? '（已签发 ' . (int) $h['age_days'] . ' 天）' : ''),
            'message'     => 'Apple OCSP：' . (string) ($h['ocsp_status'] ?: 'unknown')
                . ($deviceOK === true ? ' · 设备在名单内' : ''),
            'http_code'   => 200,
        ];
    }
    return $out;
}

function cert_api_status_check(string $udid, int $endpointId = 0): array
{
    $udid = strtoupper(trim($udid));
    cert_api_ensure_table();
    $eps = cert_api_rows(true);
    if ($endpointId > 0) {
        $eps = array_values(array_filter($eps, function ($e) use ($endpointId) {
            return (int) $e['id'] === $endpointId;
        }));
    }
    $sources = cert_api_check_all($udid, $eps);
    $list = [];
    if ($endpointId === 0) {
        $local = cert_check_by_udid($udid);
        $list[] = [
            'id'          => 0,
            'name'        => '艺祥签本地证书库',
            'has_cert'    => (bool) $local['has_cert'],
            'cert_id'     => '',
            'expire_at'   => '',
            'days_left'   => null,
            'state'       => $local['has_cert'] ? 'valid' : 'none',
            'state_label' => $local['has_cert'] ? '本地库有该设备签名记录' : '本地库无签名记录',
            'message'     => $local['has_cert'] ? ('匹配 ' . (int) $local['cert_count'] . ' 个证书') : '本地证书库没有该设备',
            'http_code'   => 0,
        ];
        // 本地证书库也逐本问 Apple OCSP，不再只看「有没有签名记录」
        foreach (cert_api_local_health($udid) as $c) {
            $list[] = $c;
        }
    }
    foreach ($sources as $s) {
        $meta = [
            'cert_id'    => (string) ($s['cert_id'] ?? ''),
            'expire_ts'  => isset($s['expire_ts']) ? $s['expire_ts'] : null,
            'expire_at'  => (string) ($s['expire_at'] ?? ''),
            'days_left'  => isset($s['days_left']) ? $s['days_left'] : null,
            'state_text' => (string) ($s['state_text'] ?? ''),
        ];
        $has = ($s['has_cert'] ?? null) === true;
        $msg = (string) ($s['message'] ?? '');
        if (stripos($msg, '<') !== false) {
            $msg = preg_replace('/<(style|script)\b[^>]*>.*?<\/\1>/is', ' ', $msg);
            $msg = trim(preg_replace('/\s+/u', ' ', strip_tags((string) $msg)));
        }
        if (mb_strlen($msg) > 120) {
            $msg = mb_substr($msg, 0, 120) . '…';
        }
        if ($meta['days_left'] === null && $meta['expire_ts'] !== null) {
            $meta['days_left'] = (int) floor(($meta['expire_ts'] - time()) / 86400);
        }
        $state = cert_api_state_of($has, $meta, $msg);
        if (!$has && mb_strpos($msg, '掉签') !== false) {
            $state = ['status' => 'none', 'label' => '无证书（站点提示不存在或已掉签）'];
        }
        if (($s['has_cert'] ?? null) === null) {
            $state = ['status' => 'unknown', 'label' => '未识别（token 或站点异常）'];
        }
        $list[] = [
            'id'          => (int) ($s['id'] ?? 0),
            'name'        => (string) ($s['name'] ?? ''),
            'has_cert'    => $has,
            'cert_id'     => $meta['cert_id'],
            'expire_at'   => $meta['expire_at'],
            'days_left'   => $meta['days_left'],
            'state'       => $state['status'],
            'state_label' => $state['label'],
            'message'     => $msg,
            'http_code'   => (int) ($s['http_code'] ?? 0),
        ];
    }
    // 站点文字之外，再把每本证书拿去问 Apple OCSP，逐本列出真实状态
    foreach (cert_api_collect_certs($udid, true, true) as $c) {
        $list[] = [
            'id'          => 0,
            'name'        => '真实检测 · ' . (string) $c['name'],
            'cert_name'   => (string) $c['source'],
            'has_cert'    => true,
            'cert_id'     => (string) $c['id'],
            'expire_at'   => (string) $c['expire_at'],
            'days_left'   => $c['days_left'],
            'state'       => (string) $c['state'],
            'state_label' => (string) $c['state_label']
                . ($c['age_days'] !== null ? '（已签发 ' . (int) $c['age_days'] . ' 天）' : ''),
            'message'     => 'Apple OCSP：' . (string) ($c['ocsp_status'] ?: 'unknown'),
            'http_code'   => 200,
        ];
    }
    return [
        'udid'    => $udid,
        'list'    => $list,
        'total'   => count($list),
        'checked' => now(),
    ];
}

/** 前台公开查询：回答「有几本证书、每本到期时间与状态」，不暴露渠道名称 */
function cert_api_public_lookup(string $udid): array
{
    $udid = strtoupper(trim($udid));
    $certs = [];
    $count = 0;
    $expired = 0;
    $bestTs = 0;

    // 以真实证书为准：状态来自 Apple OCSP，签发超 365 天 / 已过期的不再显示
    foreach (cert_api_collect_certs($udid, false, true) as $c) {
        $h = ['ok' => true, 'too_old' => ($c['state'] === 'too_old'), 'expired' => ($c['state'] === 'expired')];
        if (!cert_health_visible($h)) {
            continue;
        }
        $ts = $c['expire_at'] ? (strtotime((string) $c['expire_at']) ?: 0) : 0;
        $days = $c['days_left'] === null ? null : (int) $c['days_left'];
        if ($c['state'] === 'revoked') {
            $expired++;
            $certs[] = [
                'state'       => 'revoked',
                'state_label' => '已吊销',
                'expire_at'   => $ts ? date('Y-m-d', $ts) : '',
                'days_left'   => $days,
            ];
            continue;
        }
        $count++;
        if ($ts > 0 && ($bestTs === 0 || $ts < $bestTs)) {
            $bestTs = $ts;
        }
        $certs[] = [
            'state'       => $c['state'] === 'expiring' ? 'expiring' : 'valid',
            'state_label' => $c['state'] === 'expiring' ? '即将到期' : '正常',
            'expire_at'   => $ts ? date('Y-m-d', $ts) : '',
            'days_left'   => $days,
        ];
    }

    // 站点都拿不到完整证书时，退回原来的「有没有 + 到期时间」摘要
    if (!$certs) {
        $local = cert_check_by_udid($udid);
        $seenFp = [];
        $push = function (?int $ts, string $blob, string $fp = '') use (&$certs, &$count, &$expired, &$bestTs, &$seenFp) {
            if ($fp !== '' && isset($seenFp[$fp])) {
                return;
            }
            if ($fp !== '') {
                $seenFp[$fp] = true;
            }
            $bad = ($ts !== null && $ts > 0 && $ts < time())
                || preg_match('/过期|失效|注销|封禁|吊销|撤销|revoked|expired|invalid/i', $blob);
            $days = $ts !== null && $ts > 0 ? (int) floor(($ts - time()) / 86400) : null;
            if ($bad) {
                $expired++;
                $certs[] = [
                    'state'       => 'expired',
                    'state_label' => '已失效',
                    'expire_at'   => $ts ? date('Y-m-d', $ts) : '',
                    'days_left'   => $days,
                ];
                return;
            }
            $count++;
            if ($ts !== null && $ts > 0 && ($bestTs === 0 || $ts < $bestTs)) {
                $bestTs = $ts;
            }
            $state = ($days !== null && $days <= 7) ? 'expiring' : 'valid';
            $certs[] = [
                'state'       => $state,
                'state_label' => $state === 'expiring' ? '即将到期' : '正常',
                'expire_at'   => $ts ? date('Y-m-d', $ts) : '',
                'days_left'   => $days,
            ];
        };
        if (!empty($local['has_cert'])) {
            $push(null, '');
        }
        foreach (cert_api_check_all($udid) as $s) {
            if (($s['has_cert'] ?? null) !== true) {
                continue;
            }
            $ts = isset($s['expire_ts']) ? (int) $s['expire_ts'] : 0;
            $blob = (string) ($s['state_text'] ?? '') . ' ' . (string) ($s['message'] ?? '');
            $push($ts > 0 ? $ts : null, $blob, (string) ($s['cert_fp'] ?? ''));
        }
    }

    // 到期时间从近到远排，快到期 / 已失效的排在前面
    usort($certs, function ($a, $b) {
        $da = $a['days_left'] === null ? 99999 : (int) $a['days_left'];
        $db = $b['days_left'] === null ? 99999 : (int) $b['days_left'];
        return $da <=> $db;
    });

    $base = [
        'count'     => $count,
        'expired'   => $expired,
        'total'     => count($certs),
        'expire_at' => $bestTs > 0 ? date('Y-m-d', $bestTs) : '',
        'days_left' => $bestTs > 0 ? (int) floor(($bestTs - time()) / 86400) : null,
        'certs'     => $certs,
    ];
    if ($count > 0) {
        return ['status' => 'has'] + $base;
    }
    if ($expired > 0) {
        return ['status' => 'expired'] + $base;
    }
    return ['status' => 'none'] + $base;
}

/** POST /api/sign/cert-lookup  {udid} */
function cert_api_public_endpoint(): void
{
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store');
    header('Access-Control-Allow-Origin: *');
    $raw = file_get_contents('php://input');
    $in = json_decode((string) $raw, true);
    if (!is_array($in)) {
        $in = $_POST;
    }
    $udid = strtoupper(trim((string) ($in['udid'] ?? ($_GET['udid'] ?? ''))));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        http_response_code(400);
        echo json_encode(['error' => 'bad_request'], JSON_UNESCAPED_UNICODE);
        return;
    }
    try {
        echo json_encode(cert_api_public_lookup($udid), JSON_UNESCAPED_UNICODE);
    } catch (Throwable $e) {
        http_response_code(503);
        echo json_encode(['error' => 'unavailable'], JSON_UNESCAPED_UNICODE);
    }
}
