<?php
/**
 * 管理后台（默认入口 /admin-yxq，可通过 config 的 admin_path 修改）
 * 页面：dashboard 概览、users 用户、certs 证书、apps 应用库、tasks 签名记录、
 *       notices 公告、versions 版本、sources 软件源、logs 日志、settings 设置
 */

/** 后台入口片段，例：admin-yxq */
function admin_slug(): string
{
    $s = trim((string) app_config('admin_path', 'admin-yxq'), '/ ');
    return $s !== '' ? $s : 'admin-yxq';
}

/** 后台入口完整路径，例：/admin-yxq */
function admin_path(): string
{
    return '/' . admin_slug();
}

function admin_dispatch(string $path): void
{
    if (session_status() !== PHP_SESSION_ACTIVE) {
        session_start();
    }
    $page = trim(substr($path, strlen(admin_path())), '/');
    $page = $page === '' ? 'dashboard' : explode('/', $page)[0];

    if ($page === 'logout') {
        $_SESSION['admin'] = null;
        header('Location: ' . admin_url('login'));
        exit;
    }

    // 首次进入自动创建管理员
    admin_bootstrap_account();

    $logged = !empty($_SESSION['admin']['id']);
    if ($page === 'login') {
        admin_page_login($logged);
        return;
    }
    if (!$logged) {
        header('Location: ' . admin_url('login'));
        exit;
    }

    admin_handle_post($page);
    admin_render($page);
}

function admin_url(string $page = ''): string
{
    $base = $GLOBALS['__base'] ?? '';
    $page = ltrim($page, '/');
    return $base . admin_path() . ($page === '' ? '' : '/' . $page);
}

function admin_bootstrap_account(): void
{
    try {
        $count = (int) DB::val('SELECT COUNT(*) FROM `admins`');
        if ($count === 0) {
            DB::insert('admins', [
                'username'   => app_config('admin_user', 'admin'),
                'password'   => password_hash(app_config('admin_pass', 'yixiangqian2026'), PASSWORD_DEFAULT),
                'created_at' => now(),
            ]);
        }
    } catch (Throwable $e) {
    }
}

function h($s): string
{
    return htmlspecialchars((string) $s, ENT_QUOTES, 'UTF-8');
}

function csrf(): string
{
    if (empty($_SESSION['csrf'])) {
        $_SESSION['csrf'] = str_random(32);
    }
    return $_SESSION['csrf'];
}

function csrf_check(): void
{
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        $t = $_POST['_csrf'] ?? '';
        if ($t !== ($_SESSION['csrf'] ?? '')) {
            admin_flash('会话已过期，请重试', 'error');
            header('Location: ' . ($_SERVER['HTTP_REFERER'] ?? admin_url()));
            exit;
        }
    }
}

function admin_flash(string $msg, string $type = 'ok', ?string $extra = null): void
{
    $text = $msg;
    if ($extra !== null && $extra !== '') {
        $text .= '：' . $extra;
    }
    $_SESSION['flash'] = ['msg' => $text, 'type' => $type];
}

function admin_flash_out(): string
{
    if (empty($_SESSION['flash'])) {
        return '';
    }
    $f = $_SESSION['flash'];
    unset($_SESSION['flash']);
    return '<div class="flash ' . h($f['type']) . '">' . h($f['msg']) . '</div>';
}

/* ================= 登录 ================= */

/** 后台登录审计表：谁、什么时候、从哪个 IP、用什么设备登的，成功失败都记 */
function admin_login_log_table(): void
{
    static $done = false;
    if ($done) return;
    $done = true;
    DB::run("CREATE TABLE IF NOT EXISTS `admin_login_logs` (
        `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
        `username` VARCHAR(64) NOT NULL DEFAULT '',
        `admin_id` INT NOT NULL DEFAULT 0,
        `ok` TINYINT NOT NULL DEFAULT 0,
        `ip` VARCHAR(45) NOT NULL DEFAULT '',
        `ua` VARCHAR(400) NOT NULL DEFAULT '',
        `device` VARCHAR(120) NOT NULL DEFAULT '',
        `reason` VARCHAR(120) NOT NULL DEFAULT '',
        `created_at` DATETIME NOT NULL,
        PRIMARY KEY (`id`),
        KEY `idx_ip` (`ip`),
        KEY `idx_time` (`created_at`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
}

/** 从 UA 里认出设备与系统，方便一眼看出是不是自己的机器 */
function admin_ua_device(string $ua): string
{
    $os = '未知系统';
    if (preg_match('/Windows NT ([0-9.]+)/', $ua, $m)) {
        $map = ['10.0' => 'Windows 10/11', '6.3' => 'Windows 8.1', '6.1' => 'Windows 7'];
        $os = $map[$m[1]] ?? ('Windows NT ' . $m[1]);
    } elseif (preg_match('/iPhone OS ([0-9_]+)/', $ua, $m)) {
        $os = 'iOS ' . str_replace('_', '.', $m[1]);
    } elseif (preg_match('/iPad.*OS ([0-9_]+)/', $ua, $m)) {
        $os = 'iPadOS ' . str_replace('_', '.', $m[1]);
    } elseif (preg_match('/Mac OS X ([0-9_]+)/', $ua, $m)) {
        $os = 'macOS ' . str_replace('_', '.', $m[1]);
    } elseif (preg_match('/Android ([0-9.]+)/', $ua, $m)) {
        $os = 'Android ' . $m[1];
    } elseif (stripos($ua, 'Linux') !== false) {
        $os = 'Linux';
    }
    $kind = '电脑';
    if (stripos($ua, 'iPhone') !== false) $kind = 'iPhone';
    elseif (stripos($ua, 'iPad') !== false) $kind = 'iPad';
    elseif (stripos($ua, 'Android') !== false) $kind = '安卓手机';
    elseif (stripos($ua, 'Macintosh') !== false) $kind = 'Mac';
    $br = '未知浏览器';
    foreach (['Edg' => 'Edge', 'OPR' => 'Opera', 'MicroMessenger' => '微信内置', 'QQBrowser' => 'QQ浏览器',
              'Chrome' => 'Chrome', 'Firefox' => 'Firefox', 'Safari' => 'Safari'] as $k => $v) {
        if (stripos($ua, $k) !== false) { $br = $v; break; }
    }
    return $kind . ' · ' . $os . ' · ' . $br;
}

function admin_login_record(string $username, bool $ok, int $adminId = 0, string $reason = ''): void
{
    try {
        admin_login_log_table();
        $ua = substr((string) ($_SERVER['HTTP_USER_AGENT'] ?? ''), 0, 400);
        DB::insert('admin_login_logs', [
            'username' => mb_substr($username, 0, 64),
            'admin_id' => $adminId,
            'ok' => $ok ? 1 : 0,
            'ip' => client_ip(),
            'ua' => $ua,
            'device' => admin_ua_device($ua),
            'reason' => $reason,
            'created_at' => now(),
        ]);
    } catch (Throwable $e) {
        // 审计失败不能挡住登录本身
    }
}

function admin_page_login(bool $logged): void
{
    if ($logged) {
        header('Location: ' . admin_url());
        exit;
    }
    $err = '';
    if ($_SERVER['REQUEST_METHOD'] === 'POST') {
        $u = trim((string) ($_POST['username'] ?? ''));
        $p = (string) ($_POST['password'] ?? '');
        $row = DB::one('SELECT * FROM `admins` WHERE `username`=?', [$u]);
        if ($row && password_verify($p, $row['password'])) {
            $_SESSION['admin'] = ['id' => (int) $row['id'], 'username' => $row['username']];
            DB::update('admins', ['last_at' => now()], 'id=?', [(int) $row['id']]);
            admin_login_record($u, true, (int) $row['id']);
            header('Location: ' . admin_url());
            exit;
        }
        admin_login_record($u, false, (int) ($row['id'] ?? 0), $row ? '密码错误' : '账号不存在');
        $err = '账号或密码错误';
    }
    $name = h(setting('site_name', '艺祥签'));
    echo <<<HTML
<!DOCTYPE html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>登录 · {$name} 管理后台</title>
<link rel="stylesheet" href="../static/admin.css"></head>
<body class="login-body">
<form class="login-card" method="post">
  <div class="brand-badge">艺祥</div>
  <h1>{$name} 管理后台</h1>
  <p class="muted">艺祥定制 YXDZ · 签名分发平台</p>
  {$err}
  <label>管理员账号<input type="text" name="username" autocomplete="username" required></label>
  <label>密码<input type="password" name="password" autocomplete="current-password" required></label>
  <button class="btn primary" type="submit">登录</button>
</form>
</body></html>
HTML;
}

/* ================= POST 处理 ================= */

function admin_handle_post(string $page): void
{
    if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
        return;
    }
    csrf_check();
    $storage = app_config('storage');

    switch ($page) {
        case 'users':
            $id = (int) ($_POST['id'] ?? 0);
            $act = $_POST['act'] ?? '';
            if ($act === 'status') {
                $u = DB::one('SELECT * FROM `users` WHERE `id`=?', [$id]);
                DB::update('users', ['status' => (int) $u['status'] === 1 ? 0 : 1], 'id=?', [$id]);
                admin_flash('用户状态已切换');
            } elseif ($act === 'cert_status') {
                $udid = strtoupper(trim((string) ($_POST['udid'] ?? '')));
                if ($udid !== '' && preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
                    cert_api_ensure_table();
                    $_SESSION['cert_status_check'] = cert_api_status_check($udid, 0);
                    admin_flash('证书检测完成');
                    header('Location: ' . admin_url('certapis'));
                    exit;
                }
                admin_flash('UDID 不正确', 'error');
            } elseif ($act === 'reset_udid') {
                DB::update('users', ['udid' => null], 'id=?', [$id]);
                admin_flash('已解绑 UDID');
            } elseif ($act === 'delete') {
                DB::delete('users', 'id=?', [$id]);
                admin_flash('用户已删除');
            }
            break;

        case 'certapis':
            cert_api_ensure_table();
            $act = (string) ($_POST['act'] ?? '');
            $id = (int) ($_POST['id'] ?? 0);
            if ($act === 'add' || $act === 'update') {
                [$data, $err, $warn] = cert_api_form_input();
                if ($err !== null) {
                    admin_flash($err, 'error');
                    break;
                }
                if ($act === 'update') {
                    $old = cert_api_row($id);
                    if (!$old) {
                        admin_flash('接口不存在', 'error');
                        break;
                    }
                    // 密钥留空表示沿用原值，避免编辑其它字段时把 Token 覆盖掉
                    if (trim((string) ($_POST['auth_value'] ?? '')) === '') {
                        $data['auth_value'] = $old['auth_value'];
                    }
                    $data['updated_at'] = now();
                    DB::update('cert_api_endpoints', $data, 'id=?', [$id]);
                    admin_flash('接口已更新', 'ok', $warn);
                } else {
                    $data['created_at'] = now();
                    DB::insert('cert_api_endpoints', $data);
                    admin_flash('接口已添加', 'ok', $warn);
                }
            } elseif ($act === 'toggle') {
                $row = cert_api_row($id);
                if ($row) {
                    DB::update('cert_api_endpoints', [
                        'status' => (int) $row['status'] === 1 ? 0 : 1,
                        'updated_at' => now(),
                    ], 'id=?', [$id]);
                    admin_flash('接口状态已切换');
                }
            } elseif ($act === 'delete') {
                DB::delete('cert_api_endpoints', 'id=?', [$id]);
                admin_flash('接口已删除');
            } elseif ($act === 'test') {
                $udid = strtoupper(trim((string) ($_POST['udid'] ?? '')));
                if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
                    admin_flash('请输入正确的 UDID', 'error');
                    break;
                }
                $_SESSION['cert_api_test'] = cert_check_with_apis($udid);
                admin_flash('检测完成');
            } elseif ($act === 'cert_status') {
                $udid = strtoupper(trim((string) ($_POST['udid'] ?? '')));
                if ($udid === '' || !preg_match('/^[0-9A-F-]{8,64}$/', $udid)) {
                    admin_flash('请输入正确的 UDID', 'error');
                    break;
                }
                $_SESSION['cert_status_check'] = cert_api_status_check($udid, (int) ($_POST['ep_id'] ?? 0));
                admin_flash('证书状态检测完成');
            }
            break;

        case 'apps':
            plugins_ensure();
            $act = $_POST['act'] ?? 'add';
            if ($act === 'save_ct189') {
                setting_set('ct189_cookie', trim((string) ($_POST['ct189_cookie'] ?? '')));
                admin_flash('天翼云 Cookie 已保存');
                break;
            }
            if ($act === 'ct189_qr_start' || $act === 'ct189_qr_poll' || $act === 'ct189_dbg' || $act === 'ct189_probe') {
                header('Content-Type: application/json; charset=utf-8');
                if ($act === 'ct189_qr_start') {
                    $out = ct189_qr_start();
                } elseif ($act === 'ct189_qr_poll') {
                    $out = ct189_qr_poll((string) ($_POST['token'] ?? ''));
                } elseif ($act === 'ct189_probe') {
                    $out = ct189_qr_probe((string) ($_POST['token'] ?? ''));
                } else {
                    $out = ct189_qr_debug((string) ($_POST['token'] ?? ''));
                }
                echo json_encode($out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
                exit;
            }
            $pluginCats = ['微信插件', '其他插件'];
            $pluginCat = trim((string) ($_POST['category'] ?? ''));
            if (!in_array($pluginCat, $pluginCats, true)) {
                $pluginCat = '其他插件';
            }
            $pluginUrl = trim((string) ($_POST['url'] ?? ''));
            $pluginCode = trim((string) ($_POST['access_code'] ?? ''));
            $pluginCode = mb_substr($pluginCode, 0, 64);
            $pluginChannel = (string) ($_POST['channel'] ?? '');
            if (!in_array($pluginChannel, ['direct', 'ct189'], true)) {
                $pluginChannel = plugin_is_ct189($pluginUrl) ? 'ct189' : 'direct';
            }
            $pluginCookie = trim((string) ($_POST['cookie'] ?? ''));
            if (mb_strlen($pluginCookie) > 4000) {
                $pluginCookie = mb_substr($pluginCookie, 0, 4000);
            }
            if ($act === 'add' || $act === 'update') {
                if (trim((string) ($_POST['name'] ?? '')) === '') {
                    admin_flash('插件名称不能为空', 'error');
                    break;
                }
                if (!preg_match('#^https?://#i', $pluginUrl)) {
                    admin_flash('插件外链必须是 http:// 或 https:// 地址', 'error');
                    break;
                }
            }
            if ($act === 'add') {
                DB::insert('apps', [
                    'name'        => trim((string) $_POST['name']),
                    'bundle_id'   => null,
                    'version'     => null,
                    'build'       => null,
                    'icon'        => null,
                    'ipa_path'    => $pluginUrl,
                    'access_code' => $pluginCode !== '' ? $pluginCode : null,
                    'channel'     => $pluginChannel,
                    'cookie'      => $pluginCookie !== '' ? $pluginCookie : null,
                    'size'        => 0,
                    'category'    => $pluginCat,
                    'description' => (string) ($_POST['description'] ?? ''),
                    'requires_sign' => 0,
                    'status'      => (int) ($_POST['status'] ?? 1),
                    'sort'        => (int) ($_POST['sort'] ?? 0),
                    'created_at'  => now(),
                ]);
                admin_flash('插件已上架');
            } elseif ($act === 'update') {
                $id = (int) $_POST['id'];
                DB::update('apps', [
                    'name'        => trim((string) $_POST['name']),
                    'ipa_path'    => $pluginUrl,
                    'access_code' => $pluginCode !== '' ? $pluginCode : null,
                    'channel'     => $pluginChannel,
                    'category'    => $pluginCat,
                    'description' => (string) $_POST['description'],
                    'sort'        => (int) $_POST['sort'],
                    'status'      => (int) ($_POST['status'] ?? 1),
                ], 'id=?', [$id]);
                admin_flash('插件信息已保存');
            } elseif ($act === 'delete') {
                $id = (int) $_POST['id'];
                $row = DB::one('SELECT * FROM `apps` WHERE `id`=?', [$id]);
                $local = $row ? trim((string) ($row['local_path'] ?? '')) : '';
                if ($local !== '' && is_file($local)) {
                    @unlink($local);
                }
                DB::delete('apps', 'id=?', [$id]);
                admin_flash('插件已删除');
            } elseif ($act === 'fetch') {
                // 直通模式：不落盘，只做一次解析测试，把结果告诉管理员
                $id = (int) ($_POST['id'] ?? 0);
                $row = DB::one('SELECT * FROM `apps` WHERE `id`=?', [$id]);
                if (!$row) {
                    admin_flash('插件不存在', 'error');
                } else {
                    $err = '';
                    $probe = plugin_ct189_resolve((string) $row['ipa_path'], trim((string) ($row['access_code'] ?? '')), $err, trim((string) ($row['cookie'] ?? '')));
                    if ($probe) {
                        @unlink((string) ($probe['jar'] ?? ''));
                        $sz = (int) ($probe['size'] ?? 0);
                        admin_flash('解析成功：' . (string) ($probe['name'] ?? '') . ($sz > 0 ? '（' . number_format($sz / 1048576, 2) . ' MB）' : '') . '，可以直接测试下载');
                    } else {
                        admin_flash('解析失败：' . ($err !== '' ? $err : '未知原因'), 'error');
                    }
                }
            } elseif ($act === 'clear_local') {
                $id = (int) ($_POST['id'] ?? 0);
                $row = DB::one('SELECT * FROM `apps` WHERE `id`=?', [$id]);
                if ($row) {
                    $local = trim((string) ($row['local_path'] ?? ''));
                    if ($local !== '' && is_file($local)) {
                        @unlink($local);
                    }
                    DB::update('apps', ['local_path' => null, 'local_size' => 0, 'fetched_at' => null], 'id=?', [$id]);
                }
                admin_flash('已清掉之前遗留的本站文件（现在本来也不存文件）');
            }
            break;

        case 'blacklist':
            blacklist_ensure_table();
            $act = $_POST['act'] ?? 'save';
            if ($act === 'save') {
                $udid = trim((string) ($_POST['udid'] ?? ''));
                $reason = trim((string) ($_POST['reason'] ?? ''));
                $scope = (string) ($_POST['scope'] ?? 'channel');
                if (!blacklist_valid_udid($udid)) {
                    admin_flash('UDID 格式不正确（8~64 位字母数字或短横线）', 'error');
                } else {
                    blacklist_upsert($udid, $reason, $scope);
                    admin_flash('已写入黑名单：' . $udid);
                }
            } elseif ($act === 'toggle') {
                $row = DB::one('SELECT * FROM `blacklist` WHERE `id`=?', [(int) ($_POST['id'] ?? 0)]);
                if ($row) {
                    DB::update('blacklist', [
                        'status' => (int) $row['status'] === 1 ? 0 : 1,
                        'updated_at' => now(),
                    ], 'id=?', [(int) $row['id']]);
                    admin_flash((int) $row['status'] === 1 ? '已解除拉黑' : '已恢复拉黑');
                }
            } elseif ($act === 'delete') {
                DB::delete('blacklist', 'id=?', [(int) ($_POST['id'] ?? 0)]);
                admin_flash('黑名单记录已删除');
            }
            break;

        case 'notices':
            $act = $_POST['act'] ?? 'add';
            if ($act === 'save') {
                $id = (int) ($_POST['id'] ?? 0);
                $data = [
                    'title'   => trim((string) $_POST['title']),
                    'content' => (string) $_POST['content'],
                    'type'    => (string) ($_POST['type'] ?? 'notice'),
                    'status'  => (int) ($_POST['status'] ?? 1),
                    'sort'    => (int) ($_POST['sort'] ?? 0),
                ];
                if ($id) {
                    DB::update('notices', $data, 'id=?', [$id]);
                } else {
                    $data['created_at'] = now();
                    DB::insert('notices', $data);
                }
                admin_flash('公告已保存');
            } elseif ($act === 'delete') {
                DB::delete('notices', 'id=?', [(int) $_POST['id']]);
                admin_flash('公告已删除');
            }
            break;

        case 'versions':
            $act = $_POST['act'] ?? 'add';
            if ($act === 'add') {
                $ver   = trim((string) $_POST['version']);
                $build = trim((string) $_POST['build']);
                $file  = '';
                if (!empty($_FILES['ipa']['tmp_name']) && is_uploaded_file($_FILES['ipa']['tmp_name'])) {
                    $dir = storage_sub('app');
                    if (!is_dir($dir)) {
                        @mkdir($dir, 0755, true);
                    }
                    $name = 'yxq-' . safe_name($ver !== '' ? $ver : '1.0') . '-' . safe_name($build !== '' ? $build : '1')
                          . '-' . substr(md5(uniqid('', true)), 0, 6) . '.ipa';
                    if (move_uploaded_file($_FILES['ipa']['tmp_name'], $dir . '/' . $name)) {
                        $file = 'app/' . $name;
                    } else {
                        admin_flash('安装包保存失败，请检查 storage 目录写权限', 'error');
                    }
                }
                $newId = DB::insert('versions', [
                    'platform' => 'ios',
                    'version'  => $ver,
                    'build'    => $build,
                    'note'     => (string) $_POST['note'],
                    'url'      => trim((string) $_POST['url']),
                    'file'     => $file,
                    'force'    => (int) ($_POST['force'] ?? 0),
                    'created_at' => now(),
                ]);
                // 服务器只保留最新一个安装包：删掉其它版本的包文件
                $pruned = versions_prune_files((int) $newId);
                admin_flash(($file !== '' ? '版本已发布，安装包已上传' : '版本已发布')
                    . ($pruned > 0 ? '；已清理 ' . $pruned . ' 个旧安装包' : ''));
            } elseif ($act === 'delete') {
                $row = DB::one('SELECT * FROM `versions` WHERE `id`=?', [(int) $_POST['id']]);
                $deleted = false;
                if ($row && trim((string) ($row['file'] ?? '')) !== '') {
                    $file = trim((string) $row['file']);
                    if (!preg_match('#^https?://#i', $file)) {
                        $rel = ltrim($file, '/');
                        if (strpos($rel, 'storage/') === 0) {
                            $rel = substr($rel, 8);
                        }
                        $paths = [
                            storage_sub($rel),
                            app_config('storage') . '/' . ltrim($file, '/'),
                            app_config('storage') . '/app/' . basename($file),
                        ];
                        foreach (array_unique($paths) as $p) {
                            if (is_file($p)) {
                                @unlink($p);
                                $deleted = true;
                            }
                        }
                    }
                }
                DB::delete('versions', 'id=?', [(int) $_POST['id']]);
                admin_flash($deleted ? '版本记录和服务器安装包已删除' : '版本记录已删除（未找到可删除的安装包）');
            } elseif ($act === 'bulk_delete') {
                $ids = array_values(array_filter(array_map('intval', (array) ($_POST['ids'] ?? []))));
                if (!$ids) {
                    admin_flash('请先勾选要清理的版本记录', 'error');
                    break;
                }
                // 线上正在下发的那一版不允许删，避免客户端更新链路断掉
                $latest = (int) DB::val("SELECT id FROM `versions` WHERE `platform`='ios' ORDER BY `id` DESC LIMIT 1");
                $kept = 0; $removed = 0; $files = 0;
                foreach ($ids as $vid) {
                    if ($vid === $latest) { $kept++; continue; }
                    $row = DB::one('SELECT * FROM `versions` WHERE `id`=?', [$vid]);
                    if (!$row) continue;
                    $f = trim((string) ($row['file'] ?? ''));
                    if ($f !== '' && !preg_match('#^https?://#i', $f)) {
                        $rel = ltrim($f, '/');
                        if (strpos($rel, 'storage/') === 0) $rel = substr($rel, 8);
                        foreach (array_unique([
                            storage_sub($rel),
                            app_config('storage') . '/' . ltrim($f, '/'),
                            app_config('storage') . '/app/' . basename($f),
                        ]) as $p) {
                            if (is_file($p)) { @unlink($p); $files++; }
                        }
                    }
                    DB::delete('versions', 'id=?', [$vid]);
                    $removed++;
                }
                admin_flash('已清理 ' . $removed . ' 条版本记录'
                    . ($files > 0 ? '、' . $files . ' 个安装包' : '')
                    . ($kept > 0 ? '；当前线上版本已自动保留' : ''));
            } elseif ($act === 'clean_old') {
                // 一键只留最近 N 条
                $keep = max(1, (int) ($_POST['keep'] ?? 5));
                $latest = (int) DB::val("SELECT id FROM `versions` WHERE `platform`='ios' ORDER BY `id` DESC LIMIT 1");
                $old = DB::all("SELECT id FROM `versions` ORDER BY `id` DESC LIMIT 1000 OFFSET $keep");
                $n = 0;
                foreach ($old as $r) {
                    $vid = (int) $r['id'];
                    if ($vid === $latest) continue;
                    DB::delete('versions', 'id=?', [$vid]);
                    $n++;
                }
                admin_flash('已清理 ' . $n . ' 条旧版本记录，保留最近 ' . $keep . ' 条');
            }
            break;

        case 'logs':
            if (($_POST['act'] ?? '') === 'login_log_clear') {
                admin_login_log_table();
                DB::run('DELETE FROM `admin_login_logs`');
                admin_flash('后台登录记录已清空');
            }
            break;

        case 'sources':
            appstore_ensure();
            $act = $_POST['act'] ?? 'save_config';
            if ($act === 'save_config') {
                foreach (['appstore_name', 'appstore_bundle_id', 'appstore_unlock_url', 'appstore_notice'] as $k) {
                    if (array_key_exists($k, $_POST)) {
                        setting_set($k, trim((string) $_POST[$k]));
                    }
                }
                setting_set('appstore_public', (int) ($_POST['appstore_public'] ?? 0) ? 1 : 0);
                setting_set('appstore_encrypted', (int) ($_POST['appstore_encrypted'] ?? 0) ? 1 : 0);
                if (!empty($_FILES['icon_file']['tmp_name']) && is_uploaded_file($_FILES['icon_file']['tmp_name'])) {
                    $ext = strtolower(pathinfo((string) $_FILES['icon_file']['name'], PATHINFO_EXTENSION));
                    if (!in_array($ext, ['png', 'jpg', 'jpeg', 'webp'], true)) {
                        $ext = 'png';
                    }
                    $dir = storage_sub('icons');
                    if (!is_dir($dir)) {
                        @mkdir($dir, 0755, true);
                    }
                    $name = 'appstore_' . substr(md5(uniqid('', true)), 0, 10) . '.' . $ext;
                    if (move_uploaded_file($_FILES['icon_file']['tmp_name'], $dir . '/' . $name)) {
                        setting_set('appstore_icon', '/storage/icons/' . $name);
                    }
                } elseif (array_key_exists('appstore_icon', $_POST)) {
                    setting_set('appstore_icon', trim((string) $_POST['appstore_icon']));
                }
                if (!empty($_POST['set_default'])) {
                    setting_set('default_source_name', trim((string) ($_POST['appstore_name'] ?? setting('site_name', '艺祥签'))));
                    setting_set('default_source_bundle_id', trim((string) ($_POST['appstore_bundle_id'] ?? 'com.appstore.yxdz')));
                    setting_set('default_source_url', site_url() . '/appstore');
                    setting_set('default_source_icon', appstore_icon_url());
                }
                admin_flash('软件源配置已保存');
            } elseif ($act === 'app_save') {
                $id = (int) ($_POST['id'] ?? 0);
                $name = trim((string) ($_POST['app_name'] ?? ''));
                $url = trim((string) ($_POST['app_url'] ?? ''));
                if ($name === '') {
                    admin_flash('应用名称不能为空', 'error');
                    break;
                }
                if (!preg_match('#^https?://#i', $url)) {
                    admin_flash('下载地址必须是 http:// 或 https:// 直链', 'error');
                    break;
                }
                $old = $id ? DB::one('SELECT * FROM `appstore_apps` WHERE `id`=?', [$id]) : null;
                $icon = trim((string) ($_POST['app_icon'] ?? ''));
                if (!empty($_FILES['app_icon_file']['tmp_name']) && is_uploaded_file($_FILES['app_icon_file']['tmp_name'])) {
                    $ext = strtolower(pathinfo((string) $_FILES['app_icon_file']['name'], PATHINFO_EXTENSION));
                    if (!in_array($ext, ['png', 'jpg', 'jpeg', 'webp'], true)) {
                        $ext = 'png';
                    }
                    $dir = storage_sub('icons');
                    if (!is_dir($dir)) {
                        @mkdir($dir, 0755, true);
                    }
                    $file = 'app_' . substr(md5(uniqid('', true)), 0, 10) . '.' . $ext;
                    if (move_uploaded_file($_FILES['app_icon_file']['tmp_name'], $dir . '/' . $file)) {
                        $icon = '/storage/icons/' . $file;
                    }
                } elseif ($icon === '' && $old) {
                    $icon = (string) ($old['icon'] ?? '');
                }
                $data = [
                    'name'            => mb_substr($name, 0, 128),
                    'bundle_id'       => mb_substr(trim((string) ($_POST['app_bundle'] ?? '')), 0, 160),
                    'version'         => mb_substr(trim((string) ($_POST['app_version'] ?? '1.0')) ?: '1.0', 0, 32),
                    'icon'            => $icon,
                    'download_url'    => substr($url, 0, 1024),
                    'size'            => appstore_size_bytes((string) ($_POST['app_size'] ?? '')),
                    'description'     => (string) ($_POST['app_desc'] ?? ''),
                    'requires_unlock' => !empty($_POST['app_requires_unlock']) ? 1 : 0,
                    'weight'          => (int) ($_POST['app_weight'] ?? 0),
                    'updated_at'      => now(),
                ];
                if ($id) {
                    DB::update('appstore_apps', $data, 'id=?', [$id]);
                    admin_flash('应用已更新');
                } else {
                    $data['status'] = 1;
                    $data['source_url'] = '手动添加';
                    $data['created_at'] = now();
                    DB::insert('appstore_apps', $data);
                    admin_flash('应用已添加');
                }
            } elseif ($act === 'app_toggle') {
                $a = DB::one('SELECT * FROM `appstore_apps` WHERE `id`=?', [(int) $_POST['id']]);
                if ($a) {
                    DB::update('appstore_apps', ['status' => (int) $a['status'] === 1 ? 0 : 1], 'id=?', [(int) $a['id']]);
                }
                admin_flash('应用上下架状态已切换');
            } elseif ($act === 'app_lock') {
                $a = DB::one('SELECT * FROM `appstore_apps` WHERE `id`=?', [(int) $_POST['id']]);
                if ($a) {
                    DB::update('appstore_apps', ['requires_unlock' => (int) $a['requires_unlock'] === 1 ? 0 : 1], 'id=?', [(int) $a['id']]);
                }
                admin_flash('需解锁状态已切换');
            } elseif ($act === 'app_top') {
                $a = DB::one('SELECT * FROM `appstore_apps` WHERE `id`=?', [(int) $_POST['id']]);
                if ($a) {
                    $weight = (int) $a['weight'];
                    $next = $weight > 0 ? 0 : ((int) DB::val('SELECT MAX(`weight`) FROM `appstore_apps`') + 1);
                    DB::update('appstore_apps', ['weight' => $next], 'id=?', [(int) $a['id']]);
                }
                admin_flash('置顶状态已切换');
            } elseif ($act === 'app_delete') {
                DB::delete('appstore_apps', 'id=?', [(int) $_POST['id']]);
                admin_flash('应用已删除');
            } elseif ($act === 'app_fix_size') {
                // 0 / 空 / 明显不对（小于 1KB 的多是错误页）都重新探测一遍
                $rows = DB::all('SELECT `id`, `download_url` FROM `appstore_apps` WHERE `size` IS NULL OR `size` < 1024 LIMIT 80');
                $fixed = 0;
                foreach ($rows as $r) {
                    $url = trim((string) $r['download_url']);
                    if ($url === '') {
                        continue;
                    }
                    $n = appstore_probe_size($url);
                    if ($n > 0) {
                        DB::update('appstore_apps', ['size' => $n], 'id=?', [(int) $r['id']]);
                        $fixed++;
                    }
                }
                admin_flash('已补齐 ' . $fixed . ' 个应用的大小' . (count($rows) > $fixed ? '，其余 ' . (count($rows) - $fixed) . ' 个取不到 Content-Length' : ''));
            } elseif ($act === 'import_preview') {
                $source = trim((string) ($_POST['source_url'] ?? ''));
                $udid = strtoupper(preg_replace('/[^A-Fa-f0-9-]/', '', (string) ($_POST['udid'] ?? '')));
                try {
                    $fetch = appstore_fetch_source($source, $udid);
                } catch (Throwable $e) {
                    admin_flash('搬运失败：' . $e->getMessage(), 'error');
                    break;
                }
                if (!$fetch['items']) {
                    admin_flash('源里没有可导入的应用', 'error');
                    break;
                }
                $_SESSION['yxq_source_preview'] = [
                    'source' => $source,
                    'items' => $fetch['items'],
                    'udid' => $udid,
                    'skip_same' => !empty($_POST['skip_same']),
                    'read_skipped' => $fetch['skipped'],
                ];
                admin_flash('已读取 ' . count($fetch['items']) . ' 个应用，请确认导入');
            } elseif ($act === 'import_commit') {
                $preview = $_SESSION['yxq_source_preview'] ?? null;
                if (!$preview) {
                    admin_flash('预览已过期，请重新加载', 'error');
                    break;
                }
                $items = array_values((array) $preview['items']);
                if (isset($_POST['pick']) && is_array($_POST['pick'])) {
                    $picked = array_map('intval', $_POST['pick']);
                    $items = array_values(array_filter($items, function ($i) use ($picked) {
                        return in_array($i, $picked, true);
                    }, ARRAY_FILTER_USE_KEY));
                }
                if (!$items) {
                    admin_flash('没有勾选任何应用，什么都没导入', 'error');
                    break;
                }
                [$added, $skipped] = appstore_import_store(
                    $items, (string) $preview['source'], !empty($preview['skip_same'])
                );
                // 搬运完顺手把新应用的大小探一遍（最多 25 秒，剩下的可再点「补齐大小」）
                $budget = time() + 25;
                $need = DB::all('SELECT `id`, `download_url` FROM `appstore_apps` WHERE `size` IS NULL OR `size` < 1024 ORDER BY `id` DESC LIMIT 40');
                foreach ($need as $nr) {
                    if (time() > $budget) {
                        break;
                    }
                    $u = trim((string) $nr['download_url']);
                    if ($u === '') {
                        continue;
                    }
                    $n = appstore_probe_size($u);
                    if ($n > 0) {
                        DB::update('appstore_apps', ['size' => $n], 'id=?', [(int) $nr['id']]);
                    }
                }
                unset($_SESSION['yxq_source_preview']);
                admin_flash('搬运完成：新增 ' . $added . ' 个，跳过 ' . $skipped . ' 个');
            } elseif ($act === 'import_cancel') {
                unset($_SESSION['yxq_source_preview']);
                admin_flash('已取消搬运');
            } elseif ($act === 'code_add') {
                $count = max(1, min(100, (int) ($_POST['count'] ?? 10)));
                $days  = max(0, (int) ($_POST['days'] ?? 30));
                for ($i = 0; $i < $count; $i++) {
                    do {
                        $code = strtoupper(substr(str_random(12), 0, 10));
                        $exists = DB::val('SELECT COUNT(*) FROM `appstore_codes` WHERE `code`=?', [$code]);
                    } while ($exists);
                    DB::insert('appstore_codes', [
                        'code' => $code, 'days' => $days, 'status' => 0, 'created_at' => now(),
                    ]);
                }
                admin_flash('已生成 ' . $count . ' 个解锁码');
            } elseif ($act === 'code_delete') {
                DB::delete('appstore_codes', 'id=?', [(int) $_POST['id']]);
                admin_flash('解锁码已删除');
            } elseif ($act === 'device_add') {
                $udid = strtoupper(preg_replace('/[^A-Fa-f0-9-]/', '', (string) ($_POST['udid'] ?? '')));
                $days = max(0, (int) ($_POST['days'] ?? 0));
                if (strlen($udid) < 8) {
                    admin_flash('UDID 格式不正确', 'error');
                    break;
                }
                $expire = $days > 0 ? date('Y-m-d H:i:s', strtotime('+' . $days . ' days')) : null;
                $old = DB::one('SELECT * FROM `appstore_devices` WHERE `udid`=?', [$udid]);
                if ($old) {
                    DB::update('appstore_devices', ['expire_at' => $expire, 'status' => 1, 'note' => (string) ($_POST['note'] ?? '')], 'udid=?', [$udid]);
                } else {
                    DB::insert('appstore_devices', [
                        'udid' => $udid, 'note' => (string) ($_POST['note'] ?? ''), 'expire_at' => $expire,
                        'status' => 1, 'created_at' => now(),
                    ]);
                }
                admin_flash('设备已解锁');
            } elseif ($act === 'device_delete') {
                DB::delete('appstore_devices', 'id=?', [(int) $_POST['id']]);
                admin_flash('设备解锁记录已删除');
            }
            break;

        case 'shop':
            shop_ensure();
            $act = (string) ($_POST['act'] ?? '');
            $id  = (int) ($_POST['id'] ?? 0);
            if ($act === 'product_save') {
                $name = trim((string) ($_POST['name'] ?? ''));
                if ($name === '') {
                    admin_flash('商品名称不能为空', 'error');
                    break;
                }
                $data = [
                    'name'        => $name,
                    'type'        => in_array($_POST['type'] ?? '', ['unlock', 'cert', 'custom'], true) ? (string) $_POST['type'] : 'unlock',
                    'price'       => max(0, (float) ($_POST['price'] ?? 0)),
                    'days'        => max(0, (int) ($_POST['days'] ?? 30)),
                    'stock'       => (int) ($_POST['stock'] ?? -1),
                    'icon'        => trim((string) ($_POST['icon'] ?? '')),
                    'badge'       => trim((string) ($_POST['badge'] ?? '')),
                    'description' => trim((string) ($_POST['description'] ?? '')),
                    'auto_code'   => (int) ($_POST['auto_code'] ?? 0) ? 1 : 0,
                    'status'      => (int) ($_POST['status'] ?? 1) ? 1 : 0,
                    'sort'        => (int) ($_POST['sort'] ?? 0),
                    'updated_at'  => now(),
                ];
                if ($id > 0) {
                    DB::update('shop_products', $data, 'id=?', [$id]);
                    admin_flash('商品已更新');
                } else {
                    $data['created_at'] = now();
                    DB::insert('shop_products', $data);
                    admin_flash('商品已添加');
                }
            } elseif ($act === 'product_delete') {
                DB::delete('shop_products', 'id=?', [$id]);
                admin_flash('商品已删除');
            } elseif ($act === 'order_paid') {
                [$okP, $msgP] = shop_mark_paid($id);
                admin_flash($msgP, $okP ? 'ok' : 'error');
            } elseif ($act === 'order_deliver') {
                [$okD, $msgD] = shop_deliver_order($id, trim((string) ($_POST['secret'] ?? '')));
                admin_flash($msgD, $okD ? 'ok' : 'error');
            } elseif ($act === 'order_delete') {
                DB::delete('shop_orders', 'id=?', [$id]);
                admin_flash('订单已删除');
            }
            break;

        case 'settings':
            if (($_POST['act'] ?? '') === 'mail_test') {
                $to = trim((string) ($_POST['to'] ?? ''));
                if (!email_valid($to)) {
                    admin_flash('请填写正确的收件邮箱', 'error');
                } else {
                    $r = mail_send($to, '艺祥签发信测试', "这是一封测试邮件。\r\n收到说明 SMTP 配置正确，可以开启邮箱验证码了。\r\n时间：" . now());
                    admin_flash($r['ok'] ? ('测试邮件已发往 ' . $to . '，去收件箱（含垃圾箱）看看') : ('发送失败：' . $r['msg']), $r['ok'] ? 'ok' : 'error');
                }
                break;
            }
            foreach (['site_name', 'site_url', 'upload_limit_mb',
                      'zsign_path', 'allow_source',
                      'about_text', 'support_contact',
                      'social_qq', 'social_tg', 'social_wechat', 'social_reward',
                      'wechat_mp_name', 'wechat_mp_qr', 'shop_pay_note', 'shop_notice',
                      'default_source_name', 'default_source_bundle_id', 'default_source_url', 'default_source_icon',
                      'client_bundle_id', 'client_api_base', 'online_sign_url', 'blacklist_upstream',
                      'mail_enabled', 'mail_host', 'mail_port', 'mail_secure',
                      'mail_user', 'mail_pass', 'mail_from', 'mail_from_name'] as $k) {
                if (array_key_exists($k, $_POST)) {
                    setting_set($k, (string) $_POST[$k]);
                }
            }
            admin_flash('设置已保存');
            break;

        case 'admins':
            if (($_POST['act'] ?? '') === 'password') {
                $old = (string) $_POST['old'];
                $new = (string) $_POST['new'];
                $row = DB::one('SELECT * FROM `admins` WHERE `id`=?', [$_SESSION['admin']['id']]);
                if (!password_verify($old, $row['password'])) {
                    admin_flash('原密码不正确', 'error');
                } elseif (strlen($new) < 6) {
                    admin_flash('新密码至少 6 位', 'error');
                } else {
                    DB::update('admins', ['password' => password_hash($new, PASSWORD_DEFAULT)], 'id=?', [(int) $row['id']]);
                    admin_flash('密码已修改');
                }
            }
            break;
    }

    header('Location: ' . ($_SERVER['HTTP_REFERER'] ?? admin_url($page)));
    exit;
}

/**
 * 只保留最新一个 IPA：删掉其它版本记录的包文件，并清掉 storage/app 下多余 .ipa
 * 返回清理掉的文件数量
 */
function versions_prune_files(int $keepId = 0): int
{
    $n = 0;
    try {
        $sql = "SELECT `id`,`file` FROM `versions` WHERE `file`<>''";
        $args = [];
        if ($keepId > 0) {
            $sql .= ' AND `id`<>?';
            $args[] = $keepId;
        }
        foreach (DB::all($sql, $args) as $r) {
            $rel = ltrim(trim((string) $r['file']), '/');
            if ($rel !== '' && !preg_match('#^https?://#i', $rel)) {
                if (strpos($rel, 'storage/') === 0) {
                    $rel = substr($rel, 8);
                }
                $p = app_config('storage') . '/' . $rel;
                if (is_file($p)) {
                    @unlink($p);
                    $n++;
                }
            }
            DB::update('versions', ['file' => ''], 'id=?', [(int) $r['id']]);
        }
        if ($keepId > 0) {
            $dir = storage_sub('app');
            $keepRel = trim((string) DB::val('SELECT `file` FROM `versions` WHERE `id`=?', [$keepId]));
            $keepBase = $keepRel !== '' ? basename($keepRel) : '';
            foreach ((array) glob($dir . '/*.ipa') as $f) {
                if ($keepBase !== '' && basename($f) === $keepBase) {
                    continue;
                }
                if (@unlink($f)) {
                    $n++;
                }
            }
        }
    } catch (Throwable $e) {
    }
    return $n;
}
