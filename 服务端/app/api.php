<?php
/**
 * 客户端 API 路由（前缀 /api/v1）
 */
function api_dispatch(string $path, string $method): void
{
    $path = '/' . trim($path, '/');
    $path = preg_replace('#^/api/v1#', '', $path) ?: '/';
    $method = strtoupper($method);

    $route = $method . ' ' . $path;

    switch ($route) {
        case 'GET /config':
            api_config();
            break;
        case 'POST /device/register':
            api_device_register();
            break;
        case 'GET /device/me':
            api_device_me();
            break;
        case 'POST /account/register':
            api_account_register();
            break;
        case 'POST /mail/send-code':
            api_mail_send_code();
            break;
        case 'POST /cert/inspect':
            api_cert_inspect();
            break;
        case 'GET /mail/status':
            ok(['enabled' => mail_ready()]);
            break;
        case 'POST /account/login':
            api_account_login();
            break;
        case 'GET /account/me':
            api_account_me();
            break;
        case 'POST /account/update':
            api_account_update();
            break;
        case 'GET /device/udid':
            api_device_udid();
            break;
        case 'POST /device/udid':
            api_device_udid_save();
            break;
        case 'GET /device/lookup':
            api_device_lookup();
            break;
        case 'GET /cert/list':
            api_cert_list();
            break;
        case 'GET /cert/check':
            api_cert_check();
            break;
        case 'GET /cert/fetch':
            api_cert_fetch();
            break;
        case 'GET /cert/pull':
            api_cert_pull();
            break;
        case 'POST /p12/password':
            api_p12_password();
            break;
        case 'GET /app/list':
            api_app_list();
            break;
        case 'GET /app/detail':
            api_app_detail();
            break;
        case 'GET /source/list':
            api_source_list();
            break;
        case 'GET /source/default':
            api_source_default();
            break;
        case 'GET /plugins':
            api_plugins();
            break;
        case 'GET /plugins/file':
            api_plugin_file();
            break;
        case 'POST /plugins/unpack':
            api_plugin_unpack();
            break;
        case 'GET /plugins/runtime':
            api_plugin_runtime();
            break;
        case 'POST /appstore/unlock':
            api_appstore_unlock();
            break;
        case 'POST /sign/upload':
            api_sign_upload();
            break;
        case 'POST /plugin/extract':
            api_plugin_extract();
            break;
        case 'POST /sign/create':
            api_sign_create();
            break;
        case 'GET /sign/status':
            api_sign_status();
            break;
        case 'GET /sign/list':
            api_sign_list();
            break;
        case 'POST /sign/delete':
            api_sign_delete();
            break;
        case 'GET /notice/list':
            api_notice_list();
            break;        case 'GET /version/check':
            api_version_check();
            break;
        case 'GET /shop/list':
            api_shop_list();
            break;
        case 'GET /shop/orders':
            api_shop_orders();
            break;
        case 'POST /shop/order':
            api_shop_order();
            break;
        case 'POST /shop/order/cancel':
            api_shop_cancel();
            break;
        case 'POST /p12/sign-mobileconfig':
            api_p12_sign_mobileconfig();
            break;
        case 'POST /log':
            api_log();
            break;
        case 'POST /appledev/verify':
            require_once BASE_PATH . '/app/appledev.php';
            api_appledev_verify();
            break;
        case 'POST /appledev/devices':
            require_once BASE_PATH . '/app/appledev.php';
            api_appledev_devices();
            break;
        case 'POST /appledev/certs':
            require_once BASE_PATH . '/app/appledev.php';
            api_appledev_certs();
            break;
        case 'POST /appledev/bundle':
            require_once BASE_PATH . '/app/appledev.php';
            api_appledev_bundle();
            break;
        case 'POST /appledev/profile':
            require_once BASE_PATH . '/app/appledev.php';
            api_appledev_profile();
            break;
        default:
            fail('接口不存在：' . $route, 404);
    }
}

/* ===================== 基础 ===================== */

function api_config(): void
{
    $notice = DB::one('SELECT id,title,content,type,created_at FROM `notices` WHERE `status`=1 ORDER BY `sort` DESC, `id` DESC LIMIT 1');
    $ver    = DB::one('SELECT `version`,`build`,`note`,`url`,`force` FROM `versions` WHERE `platform`=\'ios\' ORDER BY `id` DESC LIMIT 1');

    ok([
        'app_name'      => setting('site_name', '艺祥签'),
        'site_url'      => site_url(),
        'api_base'      => rtrim((string) setting('client_api_base', site_url()), '/'),
        'about'         => setting('about_text', ''),
        'allow_source'  => (int) setting('allow_source', 1),
        'upload_limit_mb' => (int) setting('upload_limit_mb', app_config('upload_limit_mb', 600)),
        'zsign_ready'   => Zsign::available(),
        'notice'        => $notice ?: null,
        'version'       => $ver ?: null,
        'support'       => setting('support_contact', ''),
        'social_qq'     => setting('social_qq', ''),
        'social_tg'     => setting('social_tg', ''),
        'social_wechat' => setting('social_wechat', ''),
        // 公众号：名称 + 二维码图片，App「关注公众号」弹窗里展示并支持「去关注」
        'wechat_mp_name' => setting('wechat_mp_name', ''),
        'wechat_mp_qr'   => setting('wechat_mp_qr', ''),
        'social_reward' => setting('social_reward', ''),
        // 工具页「在线签名」跳转地址，后台「系统设置」可改
        'online_sign_url' => setting('online_sign_url', ''),
    ]);
}

/**
 * 按设备标识找已有用户。
 *
 * 以前只查 device_key 一列：App 重装后 IDFV 变了，登录时只更新了 idfv 没同步 device_key，
 * 下次注册按新的 device_key 查不到旧账号，就凭空多建一个用户。
 * 这里 device_key / idfv / udid 三列一起找，并且优先认「已经注册过账号」的那一行。
 */
function api_user_match_device(string $key, string $idfv, string $udid): ?array
{
    $ids = array_values(array_unique(array_filter([$key, $idfv, $udid], fn($v) => $v !== '')));
    if (!$ids) {
        return null;
    }
    $ph = implode(',', array_fill(0, count($ids), '?'));
    $rows = DB::all(
        "SELECT * FROM `users` WHERE `device_key` IN ($ph) OR `idfv` IN ($ph) OR `udid` IN ($ph)",
        array_merge($ids, $ids, $ids)
    );
    if (!$rows) {
        return null;
    }
    usort($rows, function ($a, $b) {
        $ua = empty($a['username']) ? 1 : 0;
        $ub = empty($b['username']) ? 1 : 0;
        if ($ua !== $ub) {
            return $ua <=> $ub;   // 有账号名的优先
        }
        return (int) $a['id'] <=> (int) $b['id']; // 其次认最早那条
    });
    return $rows[0];
}

/** device_key 唯一键是否空闲；被别的行占着时不强改，避免写入失败 */
function api_user_key_free(int $id, string $key): bool
{
    if ($key === '') {
        return false;
    }
    $taken = DB::one('SELECT `id` FROM `users` WHERE `device_key`=? AND `id`<>? LIMIT 1', [$key, $id]);
    return !$taken;
}

function api_device_register(): void
{
    $idfv    = trim((string) req('idfv', ''));
    $udid    = strtoupper(trim((string) req('udid', '')));
    $model   = (string) req('model', '');
    $system  = (string) req('system', '');
    $serial  = strtoupper(trim((string) req('serial', '')));
    $product = (string) req('product', '');
    $nick    = (string) req('name', '');

    $key = $udid ?: $idfv;
    if ($key === '') {
        fail('缺少设备标识');
    }

    $user = api_user_match_device($key, $idfv, $udid);
    // 只拿 UDID 来注册（例如外部拿 UDID 查证书）不允许在后台生成设备记录：
    // 没有 IDFV 说明不是 App 本机发起的注册，直接拒绝，避免后台多出「未注册」的 UDID。
    if (!$user && $idfv === '') {
        fail('缺少设备标识（IDFV），请从 App 内进入', 403);
    }
    if (!$user) {
        $now = now();
        $id = DB::insert('users', [
            'device_key'      => $key,
            'udid'            => $udid ?: null,
            'idfv'            => $idfv ?: null,
            'model'           => $model,
            'system'          => $system,
            'serial'          => $serial ?: null,
            'product'         => $product ?: null,
            'nickname'        => $nick ?: ('艺祥用户' . substr((string) random_int(1000, 9999), 0, 4)),
            'token'           => str_random(40),
            'status'          => 1,
            'ip'              => client_ip(),
            'created_at'      => $now,
            'last_at'         => $now,
        ]);
    } else {
        $id = (int) $user['id'];
        if (!$user['token']) {
            DB::update('users', ['token' => str_random(40)], 'id=?', [$id]);
        }
        $patch = ['last_at' => now(), 'ip' => client_ip()];
        if ($udid)  $patch['udid']  = $udid;
        if ($idfv)  $patch['idfv']  = $idfv;
        if ($model) $patch['model'] = $model;
        if ($system) $patch['system'] = $system;
        if ($serial) $patch['serial'] = $serial;
        if ($product) $patch['product'] = $product;
        if ((string) $user['device_key'] !== $key && api_user_key_free($id, $key)) {
            $patch['device_key'] = $key;
        }
        DB::update('users', $patch, 'id=?', [$id]);
    }

    $user = DB::one('SELECT * FROM `users` WHERE `id`=?', [$id]);
    ok([
        'token' => $user['token'],
        'user'  => [
            'id'       => (int) $user['id'],
            'nickname' => $user['nickname'],
            'udid'     => $user['udid'],
            'device'   => trim(($user['model'] ?: '') . ' ' . ($user['system'] ?: '')),
            'created_at' => $user['created_at'],
        ] + user_public_payload($user),
    ]);
}

function api_device_me(): void
{
    $user = auth_user();
    $certCount = (int) DB::val('SELECT COUNT(*) FROM `certs` WHERE `status`=1');
    $taskCount = (int) DB::val('SELECT COUNT(*) FROM `tasks` WHERE `user_id`=? AND `status`=\'success\'', [$user['id']]);
    ok([
        'id'       => (int) $user['id'],
        'nickname' => $user['nickname'],
        'udid'     => $user['udid'],
        'device'   => trim(($user['model'] ?: '') . ' ' . ($user['system'] ?: '')),
        'cert_count' => $certCount,
        'signed_count' => $taskCount,
    ] + user_public_payload($user));
}

function api_account_me(): void
{
    $user = auth_user();
    ok([
        'id'       => (int) $user['id'],
        'nickname' => $user['nickname'],
        'udid'     => $user['udid'],
        'device'   => trim(($user['model'] ?: '') . ' ' . ($user['system'] ?: '')),
        'created_at' => $user['created_at'],
    ] + user_public_payload($user));
}

/**
 * POST /cert/inspect —— 单本证书的真实体检，完全不问证书站。
 * App 把本地 .mobileprovision 原文（base64）传上来，服务端只做两件事：
 *   1) 从描述文件里取出开发者证书；
 *   2) 直接拿这本证书去问 Apple 官方 OCSP（ocsp.apple.com），得到 good / revoked。
 * 再叠加描述文件本身的到期、设备名单、权限，判断能不能用。
 * 注意：这里只做「查询」，签名 / 安装 / 取 UDID 依旧全部在设备本机完成。
 */
function api_cert_inspect(): void
{
    @set_time_limit(90);
    $b64 = (string) req('provision', '');
    if ($b64 === '') fail('缺少描述文件内容');
    $raw = base64_decode(preg_replace('/\s+/', '', $b64) ?? '', true);
    if ($raw === false || strlen($raw) < 64) fail('描述文件内容无法解码');
    if (strlen($raw) > 4 * 1024 * 1024) fail('描述文件过大');

    $tmp = sys_get_temp_dir() . '/yxq_ins_' . bin2hex(random_bytes(6)) . '.mobileprovision';
    file_put_contents($tmp, $raw);
    try {
        $force = (int) req('force', 0) === 1;
        $h = cert_health_check($raw, $force ? 0 : 21600, $force);
        $prov = Provision::parse($tmp);
    } finally {
        @unlink($tmp);
    }

    $udid = strtoupper(trim((string) req('udid', '')));
    $deviceOK = null;
    if ($udid !== '' && $prov['raw_ok']) {
        $deviceOK = Provision::allowsUdid($prov, $udid);
    }
    $provExpired = false;
    $provLeft = null;
    if (!empty($prov['expire_at'])) {
        $provLeft = (int) floor((strtotime((string) $prov['expire_at']) - time()) / 86400);
        $provExpired = $provLeft < 0;
    }

    // 综合结论：吊销 / 封禁 > 过期 > 设备不在名单 > 超龄 > 正常
    $state = (string) ($h['state'] ?? 'unknown');
    $label = (string) ($h['label'] ?? '未确认');
    $detail = [];
    if (!empty($h['revoked'])) {
        $state = 'revoked';
        $label = '已被 Apple 吊销 / 封禁';
        $detail[] = '这本证书已被 Apple 撤销，装上去会闪退或提示无法验证，必须换证书。';
    } elseif ($provExpired) {
        $state = 'expired';
        $label = '描述文件已过期';
        $detail[] = '描述文件本身已过期，即使证书没吊销也装不上。';
    } elseif (!empty($h['expired'])) {
        $state = 'expired';
        $label = '证书已过期';
    } elseif ($deviceOK === false) {
        $state = 'no_device';
        $label = '设备不在名单';
        $detail[] = '证书本身正常，但这本描述文件的设备名单里没有当前设备，装不上。';
    } elseif (!empty($h['too_old'])) {
        $state = 'too_old';
        $label = '签发已超 365 天';
    }

    ok([
        'state'        => $state,
        'label'        => $label,
        'detail'       => implode(' ', $detail),
        'revoked'      => (bool) ($h['revoked'] ?? false),
        'expired'      => (bool) ($h['expired'] ?? false) || $provExpired,
        'too_old'      => (bool) ($h['too_old'] ?? false),
        'ocsp_status'  => (string) ($h['ocsp_status'] ?? 'unknown'),
        'ocsp_message' => (string) ($h['message'] ?? ''),
        'subject'      => (string) ($h['subject'] ?? ''),
        'serial'       => (string) ($h['fp'] ?? ''),
        'issued_at'    => (string) ($h['issued_at'] ?? ''),
        'expire_at'    => (string) ($h['expire_at'] ?? ''),
        'age_days'     => $h['age_days'] ?? null,
        'days_left'    => $h['days_left'] ?? null,
        'checked_at'   => (string) ($h['checked_at'] ?? now()),
        'profile'      => [
            'name'        => (string) $prov['name'],
            'uuid'        => (string) $prov['uuid'],
            'team_id'     => (string) $prov['team_id'],
            'app_id'      => (string) $prov['app_id'],
            'expire_at'   => (string) ($prov['expire_at'] ?? ''),
            'days_left'   => $provLeft,
            'device_count'=> count($prov['devices']),
            'all_devices' => (bool) $prov['all_devices'],
            'device_ok'   => $deviceOK,
        ],
        'source'       => 'apple_ocsp',
    ], $label);
}

/** POST /mail/send-code  发邮箱验证码，scene=register|rebind */
function api_mail_send_code(): void
{
    $email = trim((string) req('email', ''));
    $scene = (string) req('scene', 'register');
    if ($scene === 'rebind') {
        $u = auth_user(false);
        if (!$u) fail('请先登录', 401);
        $exists = DB::one('SELECT id FROM `users` WHERE `qq_email`=? AND `id`<>? LIMIT 1', [strtolower($email), (int) $u['id']]);
        if ($exists) fail('这个 QQ 邮箱已经绑定过账号');
    } else {
        $exists = DB::one('SELECT id FROM `users` WHERE `qq_email`=? LIMIT 1', [strtolower($email)]);
        if ($exists) fail('这个 QQ 邮箱已经绑定过账号，请直接登录');
    }
    $r = email_code_send($email, $scene);
    if (!$r['ok']) fail($r['msg']);
    ok(['ttl' => 600, 'resend_after' => 60], $r['msg']);
}

/** POST /account/update  修改账号名 / 换绑 QQ 邮箱（换邮箱需验证码） */
function api_account_update(): void
{
    $user = auth_user();
    if (empty($user['username'])) {
        fail('请先注册账号');
    }
    $username = trim((string) req('username', ''));
    $qq       = trim((string) req('qq_email', ''));
    $patch = [];

    if ($username !== '' && $username !== (string) $user['username']) {
        if (!preg_match('/^[A-Za-z0-9_]{3,20}$/', $username)) {
            fail('账号需为 3-20 位字母、数字或下划线');
        }
        $exists = DB::one('SELECT id FROM `users` WHERE `username`=? AND `id`<>? LIMIT 1', [$username, (int) $user['id']]);
        if ($exists) {
            fail('这个账号已经被占用');
        }
        $patch['username'] = $username;
        // 昵称还是旧账号名时一起改，避免显示不一致
        if (trim((string) $user['nickname']) === trim((string) $user['username'])) {
            $patch['nickname'] = $username;
        }
    }

    if ($qq !== '' && $qq !== (string) $user['qq_email']) {
        if (!preg_match('/^[0-9A-Za-z._%+\-]+@(qq\.com|foxmail\.com)$/i', $qq)) {
            fail('请填写正确的 QQ 邮箱');
        }
        $exists = DB::one('SELECT id FROM `users` WHERE `qq_email`=? AND `id`<>? LIMIT 1', [$qq, (int) $user['id']]);
        if ($exists) {
            fail('这个 QQ 邮箱已经绑定过账号');
        }
        // 账号名可以随便改，换邮箱必须先过邮箱验证码
        if (mail_ready()) {
            $chk = email_code_consume($qq, (string) req('email_code', ''), 'rebind');
            if (!$chk['ok']) fail($chk['msg']);
        }
        $patch['qq_email'] = $qq;
    }

    if (!$patch) {
        fail('没有需要修改的内容');
    }
    DB::update('users', $patch, 'id=?', [(int) $user['id']]);
    $fresh = DB::one('SELECT * FROM `users` WHERE `id`=?', [(int) $user['id']]);
    ok([
        'user' => [
            'id'       => (int) $fresh['id'],
            'nickname' => $fresh['nickname'],
            'udid'     => $fresh['udid'],
            'device'   => trim(($fresh['model'] ?: '') . ' ' . ($fresh['system'] ?: '')),
            'created_at' => $fresh['created_at'],
        ] + user_public_payload($fresh),
    ], '已保存');
}

function api_account_register(): void
{    $user = auth_user(false);
    if (!$user) {
        fail('设备会话已失效，请重新打开 App 后再注册', 401);
    }
    if (!empty($user['username'])) {
        fail('当前设备已经注册过账号');
    }

    $username = trim((string) req('username', ''));
    $password = (string) req('password', '');
    $qq       = trim((string) req('qq_email', ''));

    if (!preg_match('/^[A-Za-z0-9_]{3,20}$/', $username)) {
        fail('账号需为 3-20 位字母、数字或下划线');
    }
    if (strlen($password) < 6 || strlen($password) > 32) {
        fail('密码长度需为 6-32 位');
    }
    if (!preg_match('/^[0-9A-Za-z._%+\-]+@(qq\.com|foxmail\.com)$/i', $qq)) {
        fail('请填写正确的 QQ 邮箱');
    }

    $exists = DB::one('SELECT id FROM `users` WHERE `username`=? LIMIT 1', [$username]);
    if ($exists) {
        fail('这个账号已经被注册，请直接登录');
    }
    $mailExists = DB::one('SELECT id FROM `users` WHERE `qq_email`=? LIMIT 1', [$qq]);
    if ($mailExists) {
        fail('这个 QQ 邮箱已经绑定过账号');
    }
    // 防恶意注册：邮箱必须先收到验证码
    if (mail_ready()) {
        $chk = email_code_consume($qq, (string) req('email_code', ''), 'register');
        if (!$chk['ok']) fail($chk['msg']);
    }

    DB::update('users', [
        'username'      => $username,
        'password_hash' => password_hash($password, PASSWORD_DEFAULT),
        'qq_email'      => $qq,
        'registered_at' => now(),
        'nickname'      => $username,
    ], 'id=?', [(int) $user['id']]);

    $fresh = DB::one('SELECT * FROM `users` WHERE `id`=?', [(int) $user['id']]);
    ok([
        'token' => $fresh['token'],
        'user'  => [
            'id'       => (int) $fresh['id'],
            'nickname' => $fresh['nickname'],
            'udid'     => $fresh['udid'],
            'device'   => trim(($fresh['model'] ?: '') . ' ' . ($fresh['system'] ?: '')),
            'created_at' => $fresh['created_at'],
        ] + user_public_payload($fresh),
    ], '注册成功');
}

function api_account_login(): void
{
    $username = trim((string) req('username', ''));
    $password = (string) req('password', '');
    if ($username === '' || $password === '') {
        fail('请输入账号和密码');
    }

    $user = DB::one('SELECT * FROM `users` WHERE `username`=? LIMIT 1', [$username]);
    if (!$user || empty($user['password_hash']) || !password_verify($password, $user['password_hash'])) {
        fail('账号或密码不正确');
    }
    if ((int) $user['status'] !== 1) {
        fail('账号已被停用，请联系管理员', 403);
    }

    $idfv    = trim((string) req('idfv', ''));
    $model   = (string) req('model', '');
    $system  = (string) req('system', '');
    $patch = [
        'token'   => str_random(40),
        'ip'      => client_ip(),
        'last_at' => now(),
    ];
    if ($idfv) {
        if (!empty($user['idfv']) && $user['idfv'] !== $idfv) {
            // 换手机登录：旧 UDID 不能继续用于新设备
            $patch['udid'] = null;
        }
        $patch['idfv'] = $idfv;
        // IDFV 变了必须同步 device_key，否则 App 下次注册按新 key 找不到本账号，会再建一个用户
        if ((string) $user['device_key'] !== $idfv && api_user_key_free((int) $user['id'], $idfv)) {
            $patch['device_key'] = $idfv;
        }
    }
    if ($model)  $patch['model'] = $model;
    if ($system) $patch['system'] = $system;
    DB::update('users', $patch, 'id=?', [(int) $user['id']]);
    $fresh = DB::one('SELECT * FROM `users` WHERE `id`=?', [(int) $user['id']]);

    ok([
        'token' => $fresh['token'],
        'user'  => [
            'id'       => (int) $fresh['id'],
            'nickname' => $fresh['nickname'],
            'udid'     => $fresh['udid'],
            'device'   => trim(($fresh['model'] ?: '') . ' ' . ($fresh['system'] ?: '')),
            'created_at' => $fresh['created_at'],
        ] + user_public_payload($fresh),
    ], '登录成功');
}

function api_device_udid(): void
{
    $user = auth_user();
    if (empty($user['username'])) {
        fail('请先注册账号，再获取本机 UDID', 403);
    }
    $udid = $user['udid'];
    if (!$udid) {
        // 兼容：从最近的 UDID 请求记录里取
        $r = DB::one('SELECT udid FROM `udid_reqs` WHERE `user_id`=? AND `udid` IS NOT NULL ORDER BY `id` DESC LIMIT 1', [$user['id']]);
        $udid = $r['udid'] ?? null;
        if ($udid) {
            DB::update('users', ['udid' => $udid, 'device_key' => $user['device_key']], 'id=?', [$user['id']]);
        }
    }
    ok(['udid' => $udid, 'profile_url' => site_url() . '/udid/profile.mobileconfig?t=' . $user['token']]);
}

function api_device_udid_save(): void
{
    $user = auth_user();
    if (empty($user['username'])) {
        fail('请先注册账号，再保存 UDID', 403);
    }
    $udid = strtoupper(trim((string) req('udid', '')));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        fail('UDID 格式不对');
    }
    DB::update('users', ['udid' => $udid, 'last_at' => now()], 'id=?', [(int) $user['id']]);

    // 本机读到的序列号/机型一并补录，之后任何人用这个 UDID 查询都能看到
    $patch = [];
    $serial  = strtoupper(trim((string) req('serial', '')));
    $model   = trim((string) req('model', ''));
    $system  = trim((string) req('system', ''));
    $product = trim((string) req('product', ''));
    if ($serial !== '' && $serial !== '—') $patch['serial'] = $serial;
    if ($model !== '' && $model !== '—')   $patch['model'] = $model;
    if ($system !== '' && $system !== '—') $patch['system'] = $system;
    if ($product !== '' && $product !== '—') $patch['product'] = $product;
    if ($patch) {
        DB::update('users', $patch, 'id=?', [(int) $user['id']]);
    }
    ok(['udid' => $udid] + $patch);
}

function api_device_lookup(): void
{
    $udid = strtoupper(trim((string) ($_GET['udid'] ?? '')));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        fail('UDID 格式不对');
    }

    $row = DB::one(
        'SELECT `udid`, `model`, `system`, `serial`, `product` FROM `users` WHERE `udid`=? ORDER BY `id` DESC LIMIT 1',
        [$udid]
    );
    if (!$row) {
        ok(['found' => false, 'udid' => $udid]);
    }

    ok([
        'found'    => true,
        'udid'     => $row['udid'],
        'model'    => $row['model'] ?: '',
        'system'   => $row['system'] ?: '',
        'serial'   => $row['serial'] ?: null,
        'product'  => $row['product'] ?: '',
    ]);
}

/* ===================== 证书 ===================== */

function cert_public(array $c): array
{
    $prov = [];
    if (!empty($c['prov_path'])) {
        $prov = Provision::parse(storage_sub($c['prov_path']));
    }
    // 没有描述文件的证书（企业证书）视为不限设备
    $noProv = empty($c['prov_path']);
    $allDevices = $noProv || !empty($prov['all_devices']);
    $status = 'valid';
    if (!empty($c['expire_at']) && strtotime($c['expire_at']) < time()) {
        $status = 'expired';
    }
    if ((int) $c['status'] !== 1) {
        $status = 'disabled';
    }
    return [
        'id'           => (int) $c['id'],
        'name'         => $c['name'],
        'type'         => $c['type'],
        'type_name'    => ['free' => '免费证书', 'personal' => '个人证书', 'enterprise' => '企业证书'][$c['type']] ?? '证书',
        'expire_at'    => $c['expire_at'],
        'status'       => $status,
        'device_limit' => (int) $c['device_limit'],
        'device_count' => count($prov['devices'] ?? []),
        'all_devices'  => (bool) $allDevices,
        'note'         => $c['note'],
    ];
}

function api_cert_list(): void
{
    auth_user();
    $rows = DB::all('SELECT * FROM `certs` WHERE `status`=1 ORDER BY `sort` DESC, `id` ASC');
    $list = [];
    foreach ($rows as $r) {
        $list[] = cert_public($r);
    }
    ok(['list' => $list]);
}

/** 通过 UDID 检测设备是否有证书（后台会员判定与外部查询共用） */
function api_cert_check(): void
{
    $udid = strtoupper(trim((string) ($_GET['udid'] ?? '')));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        fail('UDID 格式不对');
    }
    $scope = strtolower(trim((string) ($_GET['scope'] ?? 'all')));
    if ($scope === 'local') {
        $res = cert_check_by_udid($udid);
        ok([
            'udid'       => $udid,
            'has_cert'   => (bool) $res['has_cert'],
            'cert_count' => (int) $res['cert_count'],
            'local'      => ['has_cert' => (bool) $res['has_cert'], 'cert_count' => (int) $res['cert_count']],
            'api_total'  => 0,
            'api_hit'    => 0,
            'sources'    => [],
        ]);
        return;
    }
    $res = cert_check_with_apis($udid);
    ok([
        'udid'       => $udid,
        'has_cert'   => (bool) $res['has_cert'],
        'cert_count' => (int) $res['cert_count'],
        'local'      => $res['local'],
        'api_total'  => (int) $res['api_total'],
        'api_hit'    => (int) $res['api_hit'],
        'sources'    => $res['sources'],
    ]);
}

/**
 * 按 UDID 从证书站拉取证书（p12 + mobileprovision）。
 * 服务端只在内存中解析证书站返回的 base64，不写数据库、不落盘。
 */
function api_cert_fetch(): void
{
    $user = auth_user();
    $udid = strtoupper(trim((string) ($_GET['udid'] ?? '')));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        fail('UDID 格式不对');
    }
    $own = strtoupper(trim((string) ($user['udid'] ?? '')));
    if ($own === '') {
        fail('请先保存本机 UDID 再拉取证书', 409);
    }
    if (!hash_equals($own, $udid)) {
        fail('只能拉取本机 UDID 的证书', 403);
    }
    $host = strtolower(trim((string) ($_GET['site'] ?? 'cert.suyunc.com')));
    $allow = ['cert.suyunc.com', 'cer.ihyys.cn'];
    if (!in_array($host, $allow, true)) {
        fail('不支持的证书站');
    }

    $res = cert_api_fetch_cert_zip($udid, $host);
    if (empty($res['ok'])) {
        fail((string) ($res['message'] ?? '证书拉取失败'), 404);
    }

    ok([
        'p12'              => (string) ($res['p12'] ?? ''),
        'mobileprovision'  => (string) ($res['mp'] ?? ''),
        'password'         => (string) ($res['password'] ?? '1'),
        'name'             => (string) ($res['name'] ?? ''),
        'status'           => (string) ($res['status'] ?? 'normal'),
        'kid'              => (string) ($res['kid'] ?? ''),
        'source'           => $host,
        'size'             => (int) ($res['size'] ?? 0),
    ], '证书拉取成功');
}

/**
 * 一次把本机 UDID 在各证书站里的全部证书都拉回来（有几本给几本）。
 * 服务端只在内存里转 base64，不写数据库、不落盘。
 */
function api_cert_pull(): void
{
    $user = auth_user();
    $own = strtoupper(trim((string) ($user['udid'] ?? '')));
    $udid = strtoupper(trim((string) ($_GET['udid'] ?? $own)));
    if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        fail('UDID 格式不对');
    }
    if ($own === '') {
        fail('请先保存本机 UDID 再拉取证书', 409);
    }
    if (!hash_equals($own, $udid)) {
        fail('只能拉取本机 UDID 的证书', 403);
    }

    $list = cert_api_collect_certs($udid);
    if (!$list) {
        fail('没有拉取到证书：本机 UDID 在各证书站都没有可用证书', 404);
    }
    ok([
        'total' => count($list),
        'udid'  => $udid,
        'list'  => $list,
    ], '拉取到 ' . count($list) . ' 本证书');
}

/* ===================== 应用库 ===================== */

function app_public(array $a): array
{
    return [
        'id'          => (int) $a['id'],
        'name'        => $a['name'],
        'bundle_id'   => $a['bundle_id'],
        'version'     => $a['version'],
        'icon'        => $a['icon'] ? site_url() . $a['icon'] : null,
        'size'        => (int) $a['size'],
        'size_text'   => human_size($a['size']),
        'category'    => $a['category'],
        'description' => $a['description'],
        'requires_sign' => (int) $a['requires_sign'],
        'downloads'   => (int) $a['downloads'],
        'created_at'  => $a['created_at'],
    ];
}

function api_app_list(): void
{
    auth_user();
    $page  = max(1, (int) req('page', 1));
    $size  = min(50, max(1, (int) req('page_size', 20)));
    $cat   = trim((string) req('category', ''));
    $kw    = trim((string) req('keyword', ''));

    $where = ['`status`=1', '`requires_sign`=1'];
    $args  = [];
    if ($cat !== '' && $cat !== '全部') {
        $where[] = '`category`=?';
        $args[]  = $cat;
    }
    if ($kw !== '') {
        $where[] = '(`name` LIKE ? OR `bundle_id` LIKE ?)';
        $args[]  = '%' . $kw . '%';
        $args[]  = '%' . $kw . '%';
    }
    $w = implode(' AND ', $where);
    $total = (int) DB::val("SELECT COUNT(*) FROM `apps` WHERE $w", $args);
    $rows = DB::all("SELECT * FROM `apps` WHERE $w ORDER BY `sort` DESC, `id` DESC LIMIT " . (($page - 1) * $size) . ",$size", $args);

    $list = [];
    foreach ($rows as $r) {
        $list[] = app_public($r);
    }
    $cats = DB::all('SELECT category, COUNT(*) c FROM `apps` WHERE `status`=1 AND `requires_sign`=1 GROUP BY category');
    ok([
        'list'  => $list,
        'total' => $total,
        'page'  => $page,
        'categories' => array_map(fn($c) => ['name' => $c['category'], 'count' => (int) $c['c']], $cats),
    ]);
}

function api_app_detail(): void
{
    auth_user();
    $id = (int) req('id', 0);
    $app = DB::one('SELECT * FROM `apps` WHERE `id`=? AND `requires_sign`=1', [$id]);
    if (!$app) {
        fail('应用不存在');
    }
    ok(app_public($app));
}

function api_source_list(): void
{
    auth_user();
    $rows = DB::all('SELECT * FROM `sources` WHERE `status`=1 ORDER BY `sort` DESC, `id` ASC');
    ok(['list' => array_map(fn($s) => [
        'id' => (int) $s['id'], 'name' => $s['name'], 'url' => $s['url'],
        'icon' => $s['icon'], 'description' => $s['description'],
        'bundleId' => $s['bundle_id'] ?? null,
    ], $rows)]);
}

/**
 * GET /source/default —— 内置默认软件源（公开，后台可改，App 启动时同步）
 */
function api_source_default(): void
{
    $row = DB::one('SELECT * FROM `sources` WHERE `status`=1 ORDER BY `sort` DESC, `id` ASC LIMIT 1');
    $name   = trim((string) setting('default_source_name', $row['name'] ?? setting('site_name', '艺祥签')));
    $bundle = trim((string) setting('default_source_bundle_id', $row['bundle_id'] ?? 'com.appstore.yxdz'));
    $url    = trim((string) setting('default_source_url', $row['url'] ?? (site_url() . '/appstore')));
    $icon   = trim((string) setting('default_source_icon', $row['icon'] ?? ''));
    if ($url === '') {
        $url = site_url() . '/appstore';
    }
    if ($name === '') {
        $name = '艺祥定制';
    }
    if ($bundle === '') {
        $bundle = 'com.appstore.yxdz';
    }
    ok([
        'name'     => $name,
        'bundleId' => $bundle,
        'url'      => $url,
        'icon'     => $icon,
        'updated'  => now(),
    ]);
}

/**
 * GET /plugins —— App「工具 → 插件库」外链插件列表
 * 分类固定为「微信插件 / 其他插件」，只返回名称、分类、介绍和外链。
 */
function api_plugins(): void
{
    plugins_ensure();
    $rows = DB::all('SELECT * FROM `apps` WHERE `status`=1 AND `requires_sign`=0 ORDER BY `sort` DESC, `id` DESC');
    $items = [];
    foreach ($rows as $r) {
        $url = trim((string) ($r['ipa_path'] ?? ''));
        if (!preg_match('#^https?://#i', $url)) {
            continue;
        }
        $cat = trim((string) ($r['category'] ?? ''));
        if (!in_array($cat, ['微信插件', '其他插件'], true)) {
            $cat = '其他插件';
        }
        $local = plugin_local_path($r) !== null;
        $items[] = [
            'id'          => (int) $r['id'],
            'name'        => (string) ($r['name'] ?? ''),
            'category'    => $cat,
            'description' => (string) ($r['description'] ?? ''),
            'url'         => $url,
            'code'        => trim((string) ($r['access_code'] ?? '')),
            'size'        => max((int) ($r['size'] ?? 0), (int) ($r['local_size'] ?? 0)),
            'local'       => $local,
            'fileName'    => plugin_display_name($r),
            'sort'        => (int) ($r['sort'] ?? 0),
            'updated'     => (string) ($r['created_at'] ?? ''),
        ];
    }
    $pu = auth_user(false);
    $pudid = strtoupper(trim((string) ($_GET['udid'] ?? ($pu['udid'] ?? ''))));
    $needUnlock = (int) setting('plugin_need_unlock', 1) === 1 && !appstore_public();
    ok([
        'categories' => ['微信插件', '其他插件'],
        'items'      => $items,
        'need_unlock' => $needUnlock,
        'unlocked'   => $needUnlock ? ($pudid !== '' && appstore_device_unlocked($pudid)) : true,
        'udid'       => $pudid,
        'unlock_url' => (string) setting('appstore_unlock_url', site_url() . '/appstore/unlock'),
    ]);
}

/**
 * GET /plugins/file?id=N —— App 内直接下载插件
 * 服务端只做中转：现场解析外链（含天翼云访问码 / Cookie）边下边吐，不在服务器留副本。
 * 输出的是二进制，不是 JSON。
 */
function api_plugin_file(): void
{
    plugins_ensure();
    $id = (int) ($_GET['id'] ?? 0);
    if ($id <= 0) {
        fail('缺少插件 ID');
    }
    $row = DB::one('SELECT * FROM `apps` WHERE `id`=? AND `status`=1 AND `requires_sign`=0', [$id]);
    if (!$row) {
        fail('插件不存在或已下架', 404);
    }
    // 插件库和软件源共用同一套 UDID 解锁：源没解锁，插件也下不了
    if ((int) setting('plugin_need_unlock', 1) === 1 && !appstore_public()) {
        $udid = strtoupper(trim((string) ($_GET['udid'] ?? '')));
        if ($udid === '') {
            $u = auth_user(false);
            $udid = strtoupper(trim((string) ($u['udid'] ?? '')));
        }
        if ($udid === '') {
            fail('请先在 App 里获取本机 UDID，插件库与软件源共用同一套解锁', 403);
        }
        if (!appstore_device_unlocked($udid)) {
            fail('当前设备未解锁，插件库与软件源同步锁定，请先用解锁码解锁', 403);
        }
    }
    try {
        DB::run('UPDATE `apps` SET `downloads`=`downloads`+1 WHERE `id`=?', [$id]);
    } catch (Throwable $e) {
    }
    $err = '';
    if (!plugin_proxy_stream($id, $err)) {
        fail($err !== '' ? $err : '插件下载失败', 502);
    }
    exit;
}

/**
 * GET /plugins/runtime?name=ellekit|injector —— 下发注入运行库（ElleKit）
 * 文件放 storage/runtime，App 拿到后当作普通 dylib 注入。
 */
function api_plugin_runtime(): void
{
    $map = [
        'ellekit'  => 'libellekit.dylib',
        'injector' => 'libinjector.dylib',
    ];
    $key = strtolower(trim((string) ($_GET['name'] ?? 'ellekit')));
    $file = $map[$key] ?? '';
    $path = __DIR__ . '/../storage/runtime/' . $file;
    if ($file === '' || !is_file($path)) {
        fail('运行库还没放上来', 404);
    }
    header('Content-Type: application/octet-stream');
    header('Content-Length: ' . filesize($path));
    header('Content-Disposition: attachment; filename="' . $file . '"');
    readfile($path);
    exit;
}

/**
 * POST /plugins/unpack —— 上传 deb / zip，服务器解包后只回传里面的 dylib / framework（打成 zip）
 * 全程用临时目录，响应结束立即删除，不在插件库留任何文件。
 */
function api_plugin_unpack(): void
{
    @set_time_limit(300);
    if (empty($_FILES['file']['tmp_name']) || !is_uploaded_file($_FILES['file']['tmp_name'])) {
        fail('没有收到文件');
    }
    if ((int) ($_FILES['file']['size'] ?? 0) > 200 * 1024 * 1024) {
        fail('文件超过 200MB');
    }
    $orig = strtolower((string) ($_FILES['file']['name'] ?? ''));
    $ext = pathinfo($orig, PATHINFO_EXTENSION);
    if ($ext !== 'deb' && $ext !== 'zip') {
        fail('只支持 .deb 或 .zip');
    }

    $work = sys_get_temp_dir() . '/yxq_unpack_' . bin2hex(random_bytes(6));
    $src = $work . '/src';
    $out = $work . '/out';
    @mkdir($src, 0777, true);
    @mkdir($out, 0777, true);
    $cleanup = function () use ($work) {
        if (!is_dir($work)) {
            return;
        }
        $it = new RecursiveIteratorIterator(
            new RecursiveDirectoryIterator($work, FilesystemIterator::SKIP_DOTS),
            RecursiveIteratorIterator::CHILD_FIRST
        );
        foreach ($it as $f) {
            $f->isDir() ? @rmdir($f->getPathname()) : @unlink($f->getPathname());
        }
        @rmdir($work);
    };

    $inFile = $src . '/in.' . $ext;
    if (!move_uploaded_file($_FILES['file']['tmp_name'], $inFile)) {
        $cleanup();
        fail('保存上传文件失败');
    }

    $log = [];
    $rc = 0;
    if ($ext === 'deb') {
        exec('dpkg-deb -x ' . escapeshellarg($inFile) . ' ' . escapeshellarg($out) . ' 2>&1', $log, $rc);
        if ($rc !== 0 || !is_dir($out)) {
            // 没有 dpkg-deb：自己拆 ar，再按扩展名解压 data.tar
            exec('cd ' . escapeshellarg($src) . ' && rm -f data.tar* && ar x in.deb 2>&1', $log, $rc);
            $payload = '';
            foreach ((array) glob($src . '/data.tar*') as $f) {
                $payload = $f;
                break;
            }
            if ($payload === '') {
                $cleanup();
                fail('deb 里没有 data.tar', 422);
            }
            $plain = $src . '/data.tar';
            $ext2 = strtolower(pathinfo($payload, PATHINFO_EXTENSION));
            if ($ext2 !== 'tar') {
                $cmd = [
                    'zst'  => 'zstd -q -d -f ',
                    'xz'   => 'xz -q -d -f -k ',
                    'gz'   => 'gzip -q -d -f ',
                    'bz2'  => 'bzip2 -q -d -f ',
                    'lzma' => 'xz -q -d -f -k --format=lzma ',
                ][$ext2] ?? '';
                if ($cmd === '') {
                    $cleanup();
                    fail('不认识的 deb 压缩格式：' . $ext2, 422);
                }
                exec($cmd . escapeshellarg($payload) . ' 2>&1', $log, $rc);
                $plain = preg_replace('/\.(zst|xz|gz|bz2|lzma)$/', '', $payload);
            } else {
                $plain = $payload;
            }
            if (!is_file($plain)) {
                $cleanup();
                fail('deb 解压失败：' . substr(implode(' ', (array) $log), 0, 160), 422);
            }
            exec('tar xf ' . escapeshellarg($plain) . ' -C ' . escapeshellarg($out) . ' 2>&1', $log, $rc);
        }
    } else {
        exec('unzip -q -o ' . escapeshellarg($inFile) . ' -d ' . escapeshellarg($out) . ' 2>&1', $log, $rc);
    }
    if ($rc !== 0) {
        $cleanup();
        fail('解包失败：' . substr(implode(' ', (array) $log), 0, 160), 422);
    }

    exec('cd ' . escapeshellarg($out) . ' && find . -name "*.framework" -prune -print -o -name "*.dylib" -print', $found, $rc2);
    $rels = [];
    foreach ((array) $found as $line) {
        $rel = ltrim(trim($line), './');
        if ($rel !== '' && !in_array($rel, $rels, true)) {
            $rels[] = $rel;
        }
    }
    if (!$rels) {
        $cleanup();
        fail('包里没有 .dylib 或 .framework', 422);
    }

    $zipPath = $work . '/plugins.zip';
    $args = implode(' ', array_map('escapeshellarg', $rels));
    exec('cd ' . escapeshellarg($out) . ' && zip -qry ' . escapeshellarg($zipPath) . ' ' . $args . ' 2>&1', $log2, $rc3);
    if (!is_file($zipPath)) {
        $cleanup();
        fail('打包失败', 500);
    }

    header('Content-Type: application/zip');
    header('Content-Length: ' . filesize($zipPath));
    header('Content-Disposition: attachment; filename="plugins.zip"');
    readfile($zipPath);
    $cleanup();
    exit;
}

/**
 * POST /appstore/unlock —— App 内用解锁码绑定本机 UDID
 * 只接受解锁码 + UDID，不依赖登录态；成功后会写入 appstore_devices。
 */
function api_appstore_unlock(): void
{
    $code = strtoupper(trim((string) req('code', '')));
    $udid = strtoupper(trim((string) req('udid', '')));
    if ($code === '' || $udid === '') {
        fail('解锁码和设备 UDID 都不能为空');
    }
    if (!preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
        fail('UDID 格式不对');
    }
    [$ok, $message] = appstore_redeem_code($code, $udid);
    if (!$ok) {
        fail($message, 403);
    }
    ok(['ok' => true, 'udid' => $udid, 'message' => $message], $message);
}

/* ===================== 签名 ===================== */

function api_sign_upload(): void
{
    $user = auth_user();
    if (empty($_FILES['file'])) {
        fail('未接收到文件');
    }
    $f = $_FILES['file'];
    if ($f['error'] !== UPLOAD_ERR_OK) {
        fail('上传失败，错误码 ' . $f['error']);
    }
    $limitMb = (int) setting('upload_limit_mb', app_config('upload_limit_mb', 600));
    if ($f['size'] > $limitMb * 1024 * 1024) {
        fail("文件超过 {$limitMb}MB 限制");
    }
    if (strtolower(pathinfo($f['name'], PATHINFO_EXTENSION)) !== 'ipa') {
        fail('只支持 .ipa 文件');
    }

    $md5  = md5_file($f['tmp_name']);
    $dest = storage_sub('uploads') . '/' . $md5 . '.ipa';
    if (!is_file($dest)) {
        if (!move_uploaded_file($f['tmp_name'], $dest)) {
            fail('文件保存失败，请检查 storage/uploads 目录权限');
        }
    } else {
        @unlink($f['tmp_name']);
    }

    $meta = Ipa::meta($dest);
    if (!$meta) {
        @unlink($dest);
        fail('这不是有效的 IPA 包（缺少 Payload/*.app/Info.plist）');
    }
    $iconUrl = null;
    $iconRel = Ipa::saveIcon($meta, $md5);
    if ($iconRel) {
        $iconUrl = site_url() . '/storage/icons/' . basename($iconRel);
    }

    sign_log((int) $user['id'], 0, '上传 IPA', 'info', ['md5' => $md5, 'name' => $meta['name'], 'size' => $meta['size']]);

    ok([
        'upload_id' => $md5,
        'name'      => $meta['name'],
        'bundle_id' => $meta['bundle_id'],
        'version'   => $meta['version'],
        'build'     => $meta['build'],
        'size'      => $meta['size'],
        'size_text' => human_size($meta['size']),
        'icon'      => $iconUrl,
        'has_watch' => $meta['has_watch'],
    ]);
}

function api_plugin_extract(): void
{
    $user = auth_user();
    $uploadId = strtolower(trim((string) req('upload_id', '')));
    if (!preg_match('/^[a-f0-9]{32}$/', $uploadId)) {
        fail('upload_id 不正确');
    }
    $ipa = storage_sub('uploads') . '/' . $uploadId . '.ipa';
    if (!is_file($ipa)) {
        fail('找不到上传的 IPA，请重新上传');
    }

    $zip = new ZipArchive();
    if ($zip->open($ipa) !== true) {
        fail('IPA 解压失败，文件可能损坏');
    }

    // 收集 PlugIns / Frameworks 下的顶层插件（.appex / .framework / .dylib / .bundle）
    $plugins = [];
    $count = $zip->numFiles;
    for ($i = 0; $i < $count; $i++) {
        $entry = str_replace('\\', '/', (string) $zip->getNameIndex($i));
        if (!preg_match('#^Payload/[^/]+\.app/(PlugIns|Frameworks)/(.+)$#i', $entry, $m)) {
            continue;
        }
        $group = $m[1];
        $rest = $m[2];
        $seg = explode('/', $rest)[0];
        if ($seg === '' || substr($seg, 0, 1) === '.') {
            continue;
        }
        $ext = strtolower(pathinfo($seg, PATHINFO_EXTENSION));
        if (!in_array($ext, ['appex', 'framework', 'dylib', 'bundle'], true)) {
            continue;
        }
        // Frameworks 里是 App 运行库，不是可注入插件，跳过系统库
        if ($group === 'Frameworks' && $ext === 'dylib'
            && preg_match('/^(libswift|libobjc|libSystem|libembedded|libsqlite|libxml|libz\.|libc\+\+|libLLVM|libclang)/i', $seg)) {
            continue;
        }
        $key = $group . '/' . $seg;
        if (!isset($plugins[$key])) {
            $plugins[$key] = ['name' => $seg, 'group' => $group, 'entries' => []];
        }
        // 目录本身没有内容也保留，确保空框架也能被识别
        $plugins[$key]['entries'][] = ['entry' => $entry, 'index' => $i];
    }

    if (!$plugins) {
        $zip->close();
        ok(['upload_id' => $uploadId, 'items' => [], 'message' => '这个 IPA 里没有 PlugIns 或 Frameworks 插件']);
    }

    // 放到 public/storage 下，Nginx 才能直接下载；storage 根目录不在 Web 入口内
    $outDir = dirname(__DIR__) . '/public/storage/plugins/' . $uploadId;
    if (!is_dir($outDir)) {
        @mkdir($outDir, 0755, true);
    }
    if (!is_dir($outDir)) {
        $zip->close();
        fail('插件目录创建失败，请检查 public/storage/plugins 权限');
    }
    @file_put_contents($outDir . '/index.html', '');

    $items = [];
    $idx = 0;
    foreach ($plugins as $plugin) {
        $idx++;
        $safe = preg_replace('/[^A-Za-z0-9._-]/', '_', $plugin['name']);
        if ($safe === '') { $safe = 'plugin_' . $idx; }
        $tmp = $outDir . '/_tmp_' . $idx;
        if (is_dir($tmp)) {
            rrmdir($tmp);
        }
        @mkdir($tmp, 0755, true);

        // 插件内相对路径的公共前缀
        $prefix = null;
        foreach ($plugin['entries'] as $e) {
            $full = $e['entry'];
            if (substr($full, -strlen($plugin['name'])) === $plugin['name']) {
                $prefix = substr($full, 0, strlen($full) - strlen($plugin['name']));
                break;
            }
        }
        if ($prefix === null) {
            $prefix = '';
        }

        $bytes = 0;
        foreach ($plugin['entries'] as $e) {
            $data = $zip->getFromIndex($e['index']);
            if ($data === false) { continue; }
            $full = $e['entry'];
            $rel = $prefix !== '' && strpos($full, $prefix) === 0
                ? substr($full, strlen($prefix))
                : basename($full);
            if ($rel === '') { $rel = basename($full); }
            $target = $tmp . '/' . $rel;
            $dir = dirname($target);
            if (!is_dir($dir)) { @mkdir($dir, 0755, true); }
            @file_put_contents($target, $data);
            $bytes += strlen($data);
        }

        $zipName = $safe . '.zip';
        $zipPath = $outDir . '/' . $zipName;
        $pack = new ZipArchive();
        if ($pack->open($zipPath, ZipArchive::CREATE | ZipArchive::OVERWRITE) === true) {
            add_dir_to_zip($pack, $tmp, '');
            $pack->close();
        }
        rrmdir($tmp);

        if (!is_file($zipPath)) { continue; }
        $items[] = [
            'name' => $plugin['name'],
            'group' => $plugin['group'],
            'size' => filesize($zipPath),
            'url' => site_url() . '/storage/plugins/' . $uploadId . '/' . $zipName,
        ];
    }

    $zip->close();
    sign_log((int) $user['id'], 0, '提取插件', 'info', [
        'upload_id' => $uploadId,
        'count' => count($items),
    ]);
    ok(['upload_id' => $uploadId, 'items' => $items]);
}

function add_dir_to_zip(ZipArchive $zip, string $dir, string $prefix): void
{
    foreach (scandir($dir) as $name) {
        if ($name === '.' || $name === '..') { continue; }
        $path = $dir . '/' . $name;
        $rel = $prefix === '' ? $name : $prefix . '/' . $name;
        if (is_dir($path)) {
            add_dir_to_zip($zip, $path, $rel);
        } elseif (is_file($path)) {
            $zip->addFile($path, $rel);
        }
    }
}

function rrmdir(string $dir): void
{
    if (!is_dir($dir)) { return; }
    foreach (scandir($dir) as $name) {
        if ($name === '.' || $name === '..') { continue; }
        $path = $dir . '/' . $name;
        if (is_dir($path)) { rrmdir($path); } else { @unlink($path); }
    }
    @rmdir($dir);
}

function api_sign_create(): void
{
    $user = auth_user();
    if (empty($user['username'])) {
        fail('请先注册账号后再签名', 403);
    }
    if (empty($user['udid'])) {
        fail('请先获取本机 UDID 后再签名', 403);
    }

    $uploadId = trim((string) req('upload_id', ''));
    $appId    = (int) req('app_id', 0);
    $certId   = (int) req('cert_id', 0);
    $opt      = req('options', []);
    if (!is_array($opt)) {
        $opt = [];
    }

    // 证书检查
    $cert = DB::one('SELECT * FROM `certs` WHERE `id`=? AND `status`=1', [$certId]);
    if (!$cert) {
        fail('证书不存在或已停用');
    }
    if ($cert['expire_at'] && strtotime($cert['expire_at']) < time()) {
        fail('该证书已过期，请更换证书');
    }
    if (!is_file(storage_sub($cert['p12_path']))) {
        fail('证书文件缺失，请联系管理员重新上传');
    }
    if (!empty($cert['prov_path']) && !is_file(storage_sub($cert['prov_path']))) {
        fail('描述文件缺失，请联系管理员');
    }

    // 源文件
    if ($appId > 0) {
        $app = DB::one('SELECT * FROM `apps` WHERE `id`=?', [$appId]);
        if (!$app || !$app['ipa_path']) {
            fail('应用不存在');
        }
        $srcPath    = storage_sub($app['ipa_path']);
        $srcRel     = $app['ipa_path'];
        $display    = $app['name'];
        $bundleId   = $app['bundle_id'];
        $version    = $app['version'];
    } else {
        if (!preg_match('/^[a-f0-9]{32}$/', $uploadId)) {
            fail('请先上传 IPA 文件');
        }
        $srcPath = storage_sub('uploads') . '/' . $uploadId . '.ipa';
        $srcRel  = 'uploads/' . $uploadId . '.ipa';
        if (!is_file($srcPath)) {
            fail('上传文件已失效，请重新上传');
        }
        $meta      = Ipa::meta($srcPath);
        $display   = $meta['name'] ?? '未命名应用';
        $bundleId  = $meta['bundle_id'] ?? '';
        $version   = $meta['version'] ?? '';
    }

    // 设备授权检查（个人/免费证书需要 UDID 在描述文件内）
    if (!empty($cert['prov_path'])) {
        $prov = Provision::parse(storage_sub($cert['prov_path']));
        if ($prov['raw_ok'] && !$prov['all_devices']) {
            if (empty($user['udid'])) {
                fail('该证书需要绑定设备，请先在「我的」里获取本机 UDID', 403);
            }
            if (!Provision::allowsUdid($prov, (string) $user['udid'])) {
                fail('本机 UDID 未添加到此证书的描述文件，请把 UDID 发给管理员加入后再签名', 403);
            }
        }
    }

    $options = [
        'bundle_id'        => trim((string) ($opt['bundle_id'] ?? '')),
        'display_name'     => trim((string) ($opt['display_name'] ?? '')),
        'remove_provision' => !empty($opt['remove_provision']) ? 1 : 0,
    ];
    if ($options['bundle_id'] !== '' && !preg_match('/^[A-Za-z0-9.\-]{3,155}$/', $options['bundle_id'])) {
        fail('自定义包名格式不正确');
    }

    $token = str_random(32);
    $taskId = DB::insert('tasks', [
        'user_id'    => (int) $user['id'],
        'app_id'     => $appId ?: null,
        'upload_id'  => $uploadId ?: null,
        'source_ipa' => $srcRel,
        'display_name' => $display,
        'bundle_id'  => $bundleId,
        'version'    => $version,
        'cert_id'    => $certId,
        'options'    => json_encode($options, JSON_UNESCAPED_UNICODE),
        'status'     => 'pending',
        'progress'   => 0,
        'message'    => '排队中',
        'token'      => $token,
        'ip'         => client_ip(),
        'created_at' => now(),
    ]);

    sign_log((int) $user['id'], $taskId, '创建签名任务', 'info', ['cert' => $cert['name'], 'app' => $display]);
    ok([
        'task_id' => $taskId,
        'token'   => $token,
        'status'  => 'pending',
        'message' => '已加入签名队列，请稍候',
    ]);
}

function task_public(array $t): array
{
    $data = [
        'task_id'    => (int) $t['id'],
        'name'       => $t['display_name'],
        'bundle_id'  => $t['out_bundle_id'] ?: $t['bundle_id'],
        'version'    => $t['version'],
        'status'     => $t['status'],
        'progress'   => (int) $t['progress'],
        'message'    => $t['message'],
        'size'       => (int) $t['out_size'],
        'size_text'  => human_size($t['out_size']),
        'created_at' => $t['created_at'],
        'expire_at'  => $t['expire_at'],
    ];
    if ($t['status'] === 'success') {
        $ipaUrl   = site_url() . '/ipa/' . $t['id'] . '.ipa?k=' . $t['token'];
        $plistUrl = site_url() . '/plist/' . $t['id'] . '.plist?k=' . $t['token'];
        $data['ipa_url']     = $ipaUrl;
        $data['plist_url']   = $plistUrl;
        $data['install_url'] = 'itms-services://?action=download-manifest&url=' . rawurlencode($plistUrl);
        $data['md5']         = $t['out_md5'];
    }
    return $data;
}

function api_sign_status(): void
{
    $user = auth_user();
    $id = (int) req('task_id', 0);
    $t = DB::one('SELECT * FROM `tasks` WHERE `id`=? AND `user_id`=?', [$id, $user['id']]);
    if (!$t) {
        fail('任务不存在');
    }
    ok(task_public($t));
}

function api_sign_list(): void
{
    $user = auth_user();
    $rows = DB::all("SELECT * FROM `tasks` WHERE `user_id`=? AND `status` IN ('success','failed') ORDER BY `id` DESC LIMIT 100", [$user['id']]);
    $list = [];
    foreach ($rows as $r) {
        $item = task_public($r);
        $opts = json_decode($r['options'] ?? '', true) ?: [];
        $item['remove_provision'] = (int) ($opts['remove_provision'] ?? 0);
        $list[] = $item;
    }
    ok(['list' => $list]);
}

function api_sign_delete(): void
{
    $user = auth_user();
    $id = (int) req('task_id', 0);
    $t = DB::one('SELECT * FROM `tasks` WHERE `id`=? AND `user_id`=?', [$id, $user['id']]);
    if (!$t) {
        fail('任务不存在');
    }
    if ($t['out_ipa']) {
        $p = storage_sub($t['out_ipa']);
        if (is_file($p)) {
            @unlink($p);
        }
    }
    DB::delete('tasks', 'id=?', [$id]);
    ok([], '已删除');
}

/* ===================== 公告 / 版本 / 日志 ===================== */

function api_notice_list(): void
{
    auth_user();
    $rows = DB::all('SELECT id,title,content,type,created_at FROM `notices` WHERE `status`=1 ORDER BY `sort` DESC, `id` DESC LIMIT 30');
    ok(['list' => $rows]);
}

function api_version_check(): void
{
    $cur  = (string) req('version', '');
    $curB = (string) req('build', '');
    $plat = (string) req('platform', 'ios');
    if (!in_array($plat, ['ios', 'android'], true)) {
        $plat = 'ios';
    }
    $ver = DB::one("SELECT * FROM `versions` WHERE `platform`=? ORDER BY `id` DESC LIMIT 1", [$plat]);
    if (!$ver) {
        ok(['has_update' => false]);
    }
    if ($cur === '') {
        $has = true;
    } else {
        $has = version_compare((string) $ver['version'], $cur, '>');
        // 版本号相同但 Build 更高也算更新（同一个版本号内迭代时用）
        $latestB = trim((string) ($ver['build'] ?? ''));
        if (!$has && $latestB !== '' && $curB !== '' && (string) $ver['version'] === $cur) {
            $has = version_compare($latestB, $curB, '>');
        }
    }
    // 下载地址：优先用后台填写的地址；为空但已上传安装包时，自动给 itms-services 安装链接
    $url = trim((string) ($ver['url'] ?? ''));
    if ($url === '' && trim((string) ($ver['file'] ?? '')) !== '') {
        $url = 'itms-services://?action=download-manifest&url=' . rawurlencode(site_url() . '/update/manifest.plist');
    }
    ok([
        'has_update' => $has,
        'version'    => (string) $ver['version'],
        'build'      => (string) ($ver['build'] ?? ''),
        'note'       => (string) ($ver['note'] ?? ''),
        'url'        => $url,
        'force'      => (int) $ver['force'],
        'created_at' => (string) ($ver['created_at'] ?? ''),
    ]);
}

function api_log(): void
{
    $user = auth_user(false);
    $msg  = (string) req('message', '');
    $lvl  = (string) req('level', 'info');
    $tid  = (int) req('task_id', 0);
    sign_log($user ? (int) $user['id'] : 0, $tid, $msg, $lvl, req('payload'));
    ok([]);
}

/**
 * 上传 p12，校验原密码后用新密码重新导出。
 * 只在本次请求内存中处理，不落盘、不写日志。
 */
function api_p12_password(): void
{
    auth_user(true);

    $file = $_FILES['p12'] ?? ($_FILES['file'] ?? null);
    if (!$file || (int) ($file['error'] ?? UPLOAD_ERR_NO_FILE) !== UPLOAD_ERR_OK) {
        fail('请上传 p12 证书文件');
    }
    if ((int) $file['size'] <= 0 || (int) $file['size'] > 5 * 1024 * 1024) {
        fail('p12 文件为空或超过 5MB');
    }

    $old = (string) req('old_password', '');
    $new = (string) req('new_password', '');
    if ($old === '' || $new === '') {
        fail('原密码和新密码都要填写');
    }
    if (strlen($new) > 128) {
        fail('新密码太长，最多 128 个字符');
    }

    $raw = file_get_contents($file['tmp_name']);
    if ($raw === false || $raw === '') {
        fail('读取上传文件失败');
    }

    $certs = [];
    if (!openssl_pkcs12_read($raw, $certs, $old)) {
        fail('原密码不正确，或文件不是有效的 p12');
    }
    if (empty($certs['cert']) || empty($certs['pkey'])) {
        fail('p12 里没有证书或私钥');
    }

    $options = [];
    if (!empty($certs['extracerts']) && is_array($certs['extracerts'])) {
        $options['extracerts'] = $certs['extracerts'];
    }

    $out = '';
    if (!openssl_pkcs12_export($certs['cert'], $out, $certs['pkey'], $new, $options) || $out === '') {
        fail('修改 p12 密码失败');
    }

    $base = pathinfo((string) ($file['name'] ?? 'cert.p12'), PATHINFO_FILENAME);
    $base = preg_replace('/[^A-Za-z0-9._-]/', '_', $base);
    if ($base === '' || $base === null) {
        $base = 'cert';
    }

    ok([
        'filename' => $base . '-new.p12',
        'size'     => strlen($out),
        'data'     => base64_encode($out),
    ]);
}

/* ===================== 发卡商城 ===================== */

function api_shop_list(): void
{
    ok(shop_products_payload());
}

function api_shop_orders(): void
{
    ok(shop_orders_of_user());
}

function api_shop_order(): void
{
    [$okFlag, $msg, $order] = shop_order_create();
    if (!$okFlag) {
        fail($msg, 400);
    }
    ok([
        'order'    => $order,
        'pay_note' => setting('shop_pay_note', '下单后请联系客服付款，付款后由管理员确认发货。'),
        'contact'  => setting('support_contact', ''),
    ], $msg);
}

function api_shop_cancel(): void
{
    $no = trim((string) req('order_no', ''));
    if ($no === '') {
        fail('缺少订单号');
    }
    [$okFlag, $msg] = shop_order_cancel($no);
    if (!$okFlag) {
        fail($msg, 400);
    }
    ok(['ok' => true], $msg);
}

/* ===================== P12 签名 MobileConfig ===================== */

/**
 * 用 p12（证书 + 私钥）对 .mobileconfig 做 PKCS#7 / CMS 签名。
 * 流程：App 上传 描述文件 + p12 + 密码 → openssl_cms_sign → 返回签名后的 base64。
 * 所有临时文件在请求结束前删除，私钥不落盘留存。
 */
function api_p12_sign_mobileconfig(): void
{
    $user = auth_user();
    if (empty($_FILES['config']['tmp_name']) || empty($_FILES['p12']['tmp_name'])) {
        fail('请同时上传描述文件和 p12 证书');
    }
    $password = (string) req('password', '');
    $configRaw = @file_get_contents($_FILES['config']['tmp_name']);
    $p12Raw    = @file_get_contents($_FILES['p12']['tmp_name']);
    if ($configRaw === false || $configRaw === '') {
        fail('描述文件读取失败');
    }
    if ($p12Raw === false || $p12Raw === '') {
        fail('p12 证书读取失败');
    }
    if (strlen($configRaw) > 8 * 1024 * 1024) {
        fail('描述文件不能超过 8MB');
    }
    if (strlen($p12Raw) > 4 * 1024 * 1024) {
        fail('p12 文件不能超过 4MB');
    }
    if (!function_exists('openssl_cms_sign') || !function_exists('openssl_pkcs12_read')) {
        fail('服务器 PHP 未启用 openssl 扩展，无法在服务端签名描述文件');
    }

    $bundle = [];
    if (!openssl_pkcs12_read($p12Raw, $bundle, $password)) {
        fail('p12 密码不正确，或证书格式不受支持（请先用「修改 P12 密码」工具转一次标准格式）');
    }
    if (empty($bundle['cert']) || empty($bundle['pkey'])) {
        fail('p12 里没有找到证书或私钥');
    }

    $dir = storage_sub('tmp') . '/mcsign-' . bin2hex(random_bytes(6));
    if (!is_dir($dir) && !@mkdir($dir, 0700, true)) {
        fail('服务器临时目录不可写');
    }
    $inFile   = $dir . '/in.mobileconfig';
    $outFile  = $dir . '/out.mobileconfig';
    $certFile = $dir . '/cert.pem';
    $keyFile  = $dir . '/key.pem';
    $extraFile = $dir . '/chain.pem';
    $cleanup = function () use ($dir, $inFile, $outFile, $certFile, $keyFile, $extraFile) {
        foreach ([$inFile, $outFile, $certFile, $keyFile, $extraFile] as $p) {
            if (is_file($p)) {
                @unlink($p);
            }
        }
        @rmdir($dir);
    };

    try {
        file_put_contents($inFile, $configRaw);
        file_put_contents($certFile, (string) $bundle['cert']);
        // 私钥加密为空，仅用于本次签名
        openssl_pkey_export_to_file($bundle['pkey'], $keyFile);
        $extra = '';
        if (!empty($bundle['extracerts']) && is_array($bundle['extracerts'])) {
            $extra = implode("\n", $bundle['extracerts']);
            file_put_contents($extraFile, $extra);
        }

        $flags = OPENSSL_CMS_BINARY;
        $signed = false;
        // PHP 8.0 起的 openssl_cms_sign：第 8 个参数是附带证书链
        if ($extra !== '') {
            $signed = @openssl_cms_sign($inFile, $outFile, $certFile, $keyFile, null, $flags, OPENSSL_ENCODING_DER, $extraFile);
        }
        if (!$signed) {
            $signed = @openssl_cms_sign($inFile, $outFile, $certFile, $keyFile, null, $flags, OPENSSL_ENCODING_DER);
        }
        if (!$signed || !is_file($outFile) || filesize($outFile) < 100) {
            fail('签名失败：' . (string) openssl_error_string());
        }
        $out = (string) file_get_contents($outFile);
        $base = pathinfo((string) ($_FILES['config']['name'] ?? 'profile.mobileconfig'), PATHINFO_FILENAME);
        $base = preg_replace('/[^A-Za-z0-9._-]/', '_', (string) $base);
        if ($base === '') {
            $base = 'profile';
        }
        sign_log((int) $user['id'], 0, '签名 MobileConfig', 'info', ['name' => $base, 'size' => strlen($out)]);
        $payload = [
            'filename' => $base . '-signed.mobileconfig',
            'size'     => strlen($out),
            'data'     => base64_encode($out),
        ];
    } finally {
        $cleanup();
    }
    ok($payload);
}
