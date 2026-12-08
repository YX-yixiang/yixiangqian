<?php
/**
 * 管理后台页面渲染
 */

function admin_render(string $page): void
{
    $titles = [
        'dashboard' => '数据概览', 'users' => '用户与设备',
        'apps' => '插件库',
        'blacklist' => '渠道拉黑',
        'notices' => '公告管理', 'versions' => '版本发布', 'sources' => '软件源',
        'certapis' => '证书接口',
        'shop' => '发卡商城',
        'logs' => '运行日志', 'settings' => '系统设置', 'admins' => '账号安全',
    ];
    if (!isset($titles[$page])) {
        http_response_code(404);
        echo '页面不存在';
        return;
    }
    $name = h(setting('site_name', '艺祥签'));
    $user = $_SESSION['admin']['username'];
    $nav  = '';
    foreach ($titles as $k => $t) {
        $cls = $k === $page ? 'active' : '';
        $nav .= '<a class="nav-item ' . $cls . '" href="' . admin_url($k) . '">' . h($t) . '</a>';
    }

    echo '<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8">';
    echo '<meta name="viewport" content="width=device-width,initial-scale=1">';
    echo '<script>(function(){var t=localStorage.getItem("yxq-theme");if(!t){t=window.matchMedia&&window.matchMedia("(prefers-color-scheme: light)").matches?"light":"dark";}document.documentElement.setAttribute("data-theme",t);})();</script>';
    echo '<title>' . h($titles[$page]) . ' · ' . $name . ' 管理后台</title>';
    echo '<link rel="stylesheet" href="../static/admin.css?v=9"></head><body>';
    echo '<div class="shell"><aside class="side"><div class="side-brand"><span class="badge">艺祥</span><div><b>' . $name . '</b><i>签名分发控制台</i></div></div>';
    echo '<nav>' . $nav . '</nav><div class="side-foot"><a href="' . admin_url('logout') . '">退出登录</a><small>登录账号：' . h($user) . '</small></div></aside>';
    echo '<main class="main"><header class="top"><h1>' . h($titles[$page]) . '</h1>';
    echo '<div class="top-right">' . (Zsign::available() ? '<span class="pill ok">签名引擎正常</span>' : '<span class="pill warn">签名引擎未就绪</span>');
    echo "<button type=\"button\" class=\"theme-fab\" title=\"切换深浅色\" onclick=\"(function(){var e=document.documentElement,c=e.getAttribute('data-theme')==='light'?'dark':'light';e.setAttribute('data-theme',c);try{localStorage.setItem('yxq-theme',c)}catch(_){}})()\">"
        . '<svg class="icon-sun" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="4.2"/><path d="M12 2.8v2.2M12 19v2.2M2.8 12h2.2M19 12h2.2M5.4 5.4l1.6 1.6M17 17l1.6 1.6M18.6 5.4L17 7M7 17l-1.6 1.6"/></svg>'
        . '<svg class="icon-moon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M20.5 14.8A8.6 8.6 0 1 1 9.2 3.5a7 7 0 0 0 11.3 11.3z"/></svg>'
        . '</button></div></header>';
    echo admin_flash_out();
    echo '<section class="content">';

    $fn = 'admin_page_' . $page;
    if (function_exists($fn)) {
        $fn();
    }

    echo '</section></main></div></body></html>';
}

function page_param(string $key = 'p'): int
{
    return max(1, (int) ($_GET[$key] ?? 1));
}

function pager(int $total, int $page, int $size, string $base): string
{
    $pages = max(1, (int) ceil($total / $size));
    if ($pages <= 1) {
        return '';
    }
    $out = '<div class="pager">';
    for ($i = 1; $i <= $pages; $i++) {
        if ($pages > 12 && abs($i - $page) > 4 && $i !== 1 && $i !== $pages) {
            if ($i === 2 || $i === $pages - 1) {
                $out .= '<span>…</span>';
            }
            continue;
        }
        $cls = $i === $page ? 'on' : '';
        $out .= '<a class="' . $cls . '" href="' . $base . '&p=' . $i . '">' . $i . '</a>';
    }
    return $out . '</div>';
}

/* ---------------- 概览 ---------------- */
function admin_page_dashboard(): void
{
    $users      = (int) DB::val('SELECT COUNT(*) FROM `users`');
    $newUsers   = (int) DB::val('SELECT COUNT(*) FROM `users` WHERE `created_at`>=?', [date('Y-m-d 00:00:00')]);
    $apps       = (int) DB::val('SELECT COUNT(*) FROM `apps` WHERE `status`=1');
    $diskFree   = @disk_free_space(app_config('storage')) ?: 0;
    shop_ensure();
    $products   = (int) DB::val('SELECT COUNT(*) FROM `shop_products` WHERE `status`=1');
    $orderPend  = (int) DB::val("SELECT COUNT(*) FROM `shop_orders` WHERE `status`='pending'");
    $orderDone  = (int) DB::val("SELECT COUNT(*) FROM `shop_orders` WHERE `status`='delivered'");
    $codeLeft   = (int) DB::val('SELECT COUNT(*) FROM `appstore_codes` WHERE `status`=0');

    echo '<div class="stat-grid">';
    $cards = [
        ['用户设备', $users, '今日新增 ' . $newUsers],
        ['在售商品', $products, '发卡商城'],
        ['待付款订单', $orderPend, '需确认收款'],
        ['已发货订单', $orderDone, '累计'],
        ['可用解锁码', $codeLeft, '软件源码池'],
        ['插件库', $apps, '外链插件已同步 App'],
    ];
    foreach ($cards as $c) {
        echo '<div class="stat"><label>' . h($c[0]) . '</label><strong>' . $c[1] . '</strong><small>' . h($c[2]) . '</small></div>';
    }
    echo '</div>';

    echo '<div class="panel"><div class="panel-head"><h2>运行状态</h2></div><ul class="kv">';
    echo '<li><span>存储剩余</span><b>' . human_size($diskFree) . '</b></li>';
    echo '<li><span>站点地址</span><b>' . h(site_url()) . '</b></li>';
    echo '<li><span>PHP 版本</span><b>' . PHP_VERSION . '</b></li>';
    echo '<li><span>ZipArchive</span><b>' . (class_exists('ZipArchive') ? '可用' : '缺少扩展') . '</b></li>';
    echo '<li><span>OpenSSL</span><b>' . (extension_loaded('openssl') ? '可用' : '缺少扩展') . '</b></li>';
    echo '</ul></div>';

    $rows = DB::all('SELECT * FROM `shop_orders` ORDER BY `id` DESC LIMIT 8');
    echo '<div class="panel"><div class="panel-head"><h2>最近订单</h2><a class="link" href="' . admin_url('shop') . '">全部订单</a></div>';
    echo '<table class="table"><thead><tr><th>订单号</th><th>商品</th><th>金额</th><th>状态</th><th>时间</th></tr></thead><tbody>';
    foreach ($rows as $r) {
        echo '<tr><td class="mono"><small>' . h((string) $r['order_no']) . '</small></td><td>' . h((string) $r['product_name']) . '</td><td>¥' . number_format((float) $r['price'], 2, '.', '') . '</td><td>' . h(shop_status_name((string) $r['status'])) . '</td><td><small>' . h((string) $r['created_at']) . '</small></td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="5" class="empty">暂无订单</td></tr>';
    }
    echo '</tbody></table></div>';
}

function status_badge(string $s): string
{
    $map = [
        'pending' => ['排队中', 'muted'], 'signing' => ['签名中', 'warn'],
        'success' => ['成功', 'ok'], 'failed' => ['失败', 'err'],
    ];
    [$t, $c] = $map[$s] ?? [$s, 'muted'];
    return '<span class="tag ' . $c . '">' . $t . '</span>';
}

/* ---------------- 用户 ---------------- */
function admin_page_users(): void
{
    $page = page_param();
    $size = 20;
    $kw   = trim((string) ($_GET['kw'] ?? ''));
    $w    = '1=1';
    $args = [];
    if ($kw !== '') {
        $w = '(`nickname` LIKE ? OR `username` LIKE ? OR `qq_email` LIKE ? OR `udid` LIKE ? OR `device_key` LIKE ?)';
        $args = ["%$kw%", "%$kw%", "%$kw%", "%$kw%", "%$kw%"];
    }
    $total = (int) DB::val("SELECT COUNT(*) FROM `users` WHERE $w", $args);
    $rows  = DB::all("SELECT * FROM `users` WHERE $w ORDER BY `id` DESC LIMIT " . (($page - 1) * $size) . ",$size", $args);

    // 本地证书先判定，未命中的再并行查询外部接口，避免逐行串行等待
    $localCert = [];
    $needApi = [];
    foreach ($rows as $u) {
        $udid = strtoupper(trim((string) ($u['udid'] ?? '')));
        if ($udid === '') {
            continue;
        }
        $localCert[$u['id']] = cert_check_by_udid($udid);
        if (empty($localCert[$u['id']]['has_cert'])) {
            $needApi[$udid] = true;
        }
    }
    $apiResults = cert_api_enabled_count() > 0 ? cert_api_check_many(array_keys($needApi)) : [];

    echo '<form class="toolbar" method="get" action="' . admin_url('users') . '"><input name="kw" value="' . h($kw) . '" placeholder="账号 / QQ 邮箱 / 昵称 / UDID / 设备标识"><button class="btn">搜索</button><span class="muted">共 ' . $total . ' 台设备</span></form>';
    echo '<div style="overflow-x:auto"><table class="table" style="min-width:1100px"><thead><tr><th>ID</th><th>账号 / 昵称</th><th>QQ 邮箱</th><th>注册时间</th><th>设备 UDID</th><th>设备版本</th><th>设备型号</th><th>证书来源</th><th>状态</th><th>操作</th></tr></thead><tbody>';
    foreach ($rows as $u) {
        $registered = !empty($u['username']);
        $udidKey = strtoupper(trim((string) ($u['udid'] ?? '')));
        $localHas = !empty($localCert[$u['id']]['has_cert']);
        $sources = $apiResults[$udidKey] ?? [];
        $apiHit = 0;
        $hitNames = [];
        $hitNotes = [];
        foreach ($sources as $s) {
            if (($s['has_cert'] ?? null) !== true) {
                continue;
            }
            // 只展示「有证书 + 仍然有效」的接口：过期 / 已注销封禁的一律不列
            $ts = isset($s['expire_ts']) ? (int) $s['expire_ts'] : 0;
            if ($ts > 0 && $ts < time()) {
                continue;
            }
            $blob = (string) ($s['state_text'] ?? '') . ' ' . (string) ($s['message'] ?? '');
            if (preg_match('/过期|失效|注销|封禁|吊销|撤销|revoked|expired|invalid/i', $blob)) {
                continue;
            }
            $apiHit++;
            $n = trim((string) ($s['name'] ?? ''));
            if ($n !== '') {
                $hitNames[] = $n;
                $hitNotes[] = $ts > 0 ? date('Y-m-d', $ts) : '';
            }
        }
        $hasCert = $localHas || $apiHit > 0;

        echo '<tr>';
        echo '<td>' . $u['id'] . '</td>';
        echo '<td>' . ($registered ? '<b>' . h($u['username']) . '</b>' : '<span class="tag err">未注册</span>');
        echo '<br><small>' . h($u['nickname'] ?: '—') . '</small></td>';
        echo '<td><small>' . ($u['qq_email'] ? h($u['qq_email']) : '—') . '</small></td>';
        echo '<td><small>' . ($u['registered_at'] ? h($u['registered_at']) : '—') . '</small></td>';
        echo '<td class="mono"><small>' . ($u['udid'] ? h($u['udid']) : '未获取') . '</small></td>';
        echo '<td><small>' . ($u['system'] ? h($u['system']) : '—') . '</small></td>';
        echo '<td><small>' . ($u['model'] ? h($u['model']) : '—') . '</small></td>';
        echo '<td>';
        echo $hasCert ? '<span class="tag ok">有证书</span>' : '<span class="tag err">无</span>';
        if ($localHas) {
            echo '<br><small>本地证书库</small>';
        }
        foreach ($hitNames as $i => $n) {
            $note = $hitNotes[$i] ?? '';
            echo '<br><small class="mono">● ' . h($n) . ($note !== '' ? '（至 ' . h($note) . '）' : '') . '</small>';
        }
        if ($sources) {
            echo '<br><small class="muted">已查 ' . count($sources) . ' 个接口，仅列出有效证书</small>';
        }
        echo '</td>';
        echo '<td>' . ((int) $u['status'] === 1 ? '<span class="tag ok">正常</span>' : '<span class="tag err">停用</span>') . '</td>';
        echo '<td class="ops">';
        echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $u['id'] . '"><input type="hidden" name="act" value="status"><button class="btn xs">' . ((int) $u['status'] === 1 ? '停用' : '启用') . '</button></form>';
        if ($udidKey !== '') {
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="udid" value="' . h($udidKey) . '"><input type="hidden" name="act" value="cert_status"><button class="btn xs">证书状态</button></form>';
        }
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除该用户？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $u['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form>';
        echo '</td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="10" class="empty">暂无用户</td></tr>';
    }
    echo '</tbody></table></div>';
    echo pager($total, $page, $size, admin_url('users') . '?kw=' . urlencode($kw));
}

/* ---------------- 证书 ---------------- */
function admin_page_certs(): void
{
    $rows = DB::all('SELECT * FROM `certs` ORDER BY `sort` DESC, `id` ASC');
    echo '<div class="panel"><div class="panel-head"><h2>添加签名证书</h2></div>';
    echo '<form method="post" enctype="multipart/form-data" class="grid-form">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="add">';
    echo '<label>证书名称<input name="name" placeholder="如：艺祥企业证书-2026"></label>';
    echo '<label>证书类型<select name="type"><option value="enterprise">企业证书</option><option value="personal">个人证书</option><option value="free">免费证书</option></select></label>';
    echo '<label>p12 文件<input type="file" name="p12" accept=".p12,.pfx" required></label>';
    echo '<label>p12 密码<input name="password" placeholder="导出的证书密码"></label>';
    echo '<label>描述文件 mobileprovision<input type="file" name="prov" accept=".mobileprovision,.mobileprovision,.plist"></label>';
    echo '<label>设备上限（0=不限）<input type="number" name="device_limit" value="0"></label>';
    echo '<label class="span2">备注<input name="note" placeholder="用途、来源、采购渠道等"></label>';
    echo '<div class="span2"><button class="btn primary">上传并保存证书</button><span class="muted">企业证书无需描述文件即可全设备安装；个人/免费证书需把用户 UDID 加入描述文件</span></div>';
    echo '</form></div>';

    echo '<table class="table"><thead><tr><th>ID</th><th>证书</th><th>类型</th><th>到期</th><th>设备</th><th>状态</th><th>操作</th></tr></thead><tbody>';
    foreach ($rows as $c) {
        $info = cert_public($c);
        $badge = ['valid' => '<span class="tag ok">有效</span>', 'expired' => '<span class="tag err">已过期</span>', 'disabled' => '<span class="tag muted">已停用</span>'][$info['status']];
        echo '<tr><td>' . $c['id'] . '</td>';
        echo '<td><b>' . h($c['name']) . '</b><br><small>' . h($c['note']) . '</small></td>';
        echo '<td>' . h($info['type_name']) . '</td>';
        echo '<td>' . h($c['expire_at'] ?: '—') . '</td>';
        echo '<td>' . ($info['all_devices'] ? '全部设备' : $info['device_count'] . ' / ' . ($info['device_limit'] ?: '不限')) . '</td>';
        echo '<td>' . $badge . '</td>';
        echo '<td class="ops">';
        echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $c['id'] . '"><input type="hidden" name="act" value="toggle"><button class="btn xs">' . ((int) $c['status'] === 1 ? '停用' : '启用') . '</button></form>';
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除证书及文件？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $c['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form>';
        echo '</td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="7" class="empty">还没有证书，先上传一张 .p12</td></tr>';
    }
    echo '</tbody></table>';
}

/* ---------------- 证书接口 ---------------- */
function admin_page_certapis(): void
{
    cert_api_ensure_table();
    $editId = (int) ($_GET['edit'] ?? 0);
    $edit = $editId ? cert_api_row($editId) : null;
    $rows = cert_api_rows();

    $v = function (string $k, $default = '') use ($edit) {
        if ($edit && array_key_exists($k, $edit)) {
            return $edit[$k];
        }
        return $default;
    };

    echo '<div class="panel"><div class="panel-head"><h2>' . ($edit ? '编辑证书接口' : '添加证书接口') . '</h2>';
    if ($edit) {
        echo '<a class="btn xs" href="' . admin_url('certapis') . '">取消编辑</a>';
    }
    echo '</div>';
    echo '<form method="post" class="grid-form">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '">';
    echo '<input type="hidden" name="act" value="' . ($edit ? 'update' : 'add') . '">';
    if ($edit) {
        echo '<input type="hidden" name="id" value="' . (int) $edit['id'] . '">';
    }
    $nameVal = $edit ? (string) $v('name') : '证书接口';
    $methodVal = $edit ? (string) $v('method', 'GET') : 'GET';
    $authTypeVal = $edit ? (string) $v('auth_type', 'none') : 'none';
    $authKeyVal = $edit ? (string) $v('auth_key', 'Authorization') : 'Authorization';
    $udidParamVal = $edit ? (string) $v('udid_param', 'udid') : 'udid';
    $contentTypeVal = $edit ? (string) $v('content_type', 'json') : 'json';
    $hasCertPathVal = $edit ? (string) $v('has_cert_path', '') : '';
    echo '<input type="hidden" name="timeout_ms" value="' . (int) $v('timeout_ms', 8000) . '">';
    echo '<input type="hidden" name="message_path" value="' . h($v('message_path')) . '">';
    echo '<input type="hidden" name="success_values" value="' . h($v('success_values')) . '">';
    echo '<input type="hidden" name="sort" value="' . (int) $v('sort', 0) . '">';
    echo '<input type="hidden" name="body_template" value="' . h($v('body_template')) . '">';
    echo '<input type="hidden" name="note" value="' . h($v('note')) . '">';
    echo '<input type="hidden" name="verify_ssl" value="' . ((int) $v('verify_ssl', 1) === 1 ? '1' : '0') . '">';
    echo '<input type="hidden" name="status" value="' . ((int) $v('status', 1) === 1 ? '1' : '0') . '">';

    echo '<label>接口名称<input name="name" value="' . h($nameVal) . '" maxlength="64" required></label>';
    echo '<label>密钥 / Token<input type="password" name="auth_value" value="" placeholder="' . ($edit && !empty($edit['auth_value']) ? '已配置，留空保持不变' : '没有鉴权可留空') . '" autocomplete="new-password"></label>';
    echo '<label>接口类型<select name="preset">'
        . '<option value="auto" selected>自动识别（只填域名时自动探测）</option>'
        . '<option value="v3">默认签类：POST /api/Getcertificate（表单）</option>'
        . '<option value="hiuc">云趣签类：POST /api/getcertificate（表单）</option>'
        . '<option value="neicexia">内测侠：POST /public_service/query_cer（表单）</option>'
        . '<option value="dump">Dump 站：GET /api/open/certificate/{udid}</option>'
        . '<option value="custom">自定义（按填写的地址原样保存，不探测）</option>'
        . '</select><small class="muted">不知道选哪个就用自动识别；识别不到也会照样保存，再用 UDID 检测验证</small></label>';
    echo '<label class="span2">查询地址<input name="url" value="' . h($edit ? cert_api_short_url((string) $v('url')) : $v('url')) . '" placeholder="https://api.example.com 或完整接口地址" required>'
        . '<small class="muted">选上面类型时只填域名即可；自定义时填完整地址，支持 {udid} 占位符</small></label>';

    echo '<div class="span2"><details style="border:1px solid rgba(0,0,0,.08);border-radius:10px;padding:10px 12px">'
        . '<summary style="cursor:pointer;font-size:12.5px;color:#3b4a5a;outline:none">高级参数：请求方式 / UDID 参数名 / 返回字段路径 / 额外 Header</summary>'
        . '<div class="grid-form" style="margin-top:12px;padding:0">';

    echo '<label>请求方式<select name="method">'
        . '<option value="GET"' . ($methodVal === 'GET' ? ' selected' : '') . '>GET</option>'
        . '<option value="POST"' . ($methodVal === 'POST' ? ' selected' : '') . '>POST</option>'
        . '</select></label>';
    echo '<label>POST 编码<select name="content_type">'
        . '<option value="json"' . ($contentTypeVal !== 'form' ? ' selected' : '') . '>JSON</option>'
        . '<option value="form"' . ($contentTypeVal === 'form' ? ' selected' : '') . '>表单</option>'
        . '</select></label>';
    echo '<label>UDID 参数名<input name="udid_param" value="' . h($udidParamVal) . '" placeholder="udid" maxlength="64"></label>';
    echo '<label>返回“有证书”字段路径<input name="has_cert_path" value="' . h($hasCertPathVal) . '" placeholder="留空自动判断" maxlength="128">'
        . '<small class="muted">一般留空：系统会自动从返回里找 p12 / mobileprovision / 证书编号；特殊站再填 data.has_cert 这类路径</small></label>';
    echo '<label>鉴权方式<select name="auth_type">'
        . '<option value="none"' . ($authTypeVal === 'none' ? ' selected' : '') . '>无</option>'
        . '<option value="bearer"' . ($authTypeVal === 'bearer' ? ' selected' : '') . '>Bearer</option>'
        . '<option value="header"' . ($authTypeVal === 'header' ? ' selected' : '') . '>自定义 Header</option>'
        . '<option value="body"' . ($authTypeVal === 'body' ? ' selected' : '') . '>请求体参数（token）</option>'
        . '<option value="query"' . ($authTypeVal === 'query' ? ' selected' : '') . '>URL 参数</option>'
        . '</select></label>';
    echo '<label>鉴权字段名<input name="auth_key" value="' . h($authKeyVal) . '" placeholder="Authorization / token" maxlength="64">'
        . '<small class="muted">请求体参数方式一般填 token</small></label>';
    echo '<label class="span2">额外 Headers（JSON 对象，可空）<textarea name="headers_json" rows="2" placeholder=\'{"X-Api-Key":"xxx"}\'>' . h($v('headers_json')) . '</textarea></label>';
    echo '<label class="span2">额外参数（JSON 对象，可空）<textarea name="params_json" rows="2" placeholder=\'{"type":"ios"}\'>' . h($v('params_json')) . '</textarea></label>';

    echo '</div></details></div>';
    echo '<div class="span2"><button class="btn primary">' . ($edit ? '保存修改' : '添加接口') . '</button><span class="muted">保存后可在下方输入 UDID 直接测通不通</span></div>';
    echo '</form></div>';

    // 证书检测：一次查完「有没有证书」+「证书是否过期 / 被封禁注销」
    $statusCheck = $_SESSION['cert_status_check'] ?? null;
    unset($_SESSION['cert_status_check']);
    echo '<div class="panel"><div class="panel-head"><h2>证书检测</h2><span class="muted">输入 UDID 一次查完：各证书站有没有证书，并逐本向 Apple OCSP 核实是否已吊销（签发超 365 天的不再对外显示）</span></div>';
    echo '<form method="post" class="toolbar">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="cert_status">';
    echo '<input name="udid" value="' . h($statusCheck['udid'] ?? '') . '" placeholder="输入设备 UDID，如 00008140-0018385E0C7B001C" style="min-width:340px">';
    echo '<select name="ep_id" style="min-width:180px"><option value="0">全部启用接口</option>';
    foreach ($rows as $r) {
        echo '<option value="' . (int) $r['id'] . '">' . h($r['name']) . '</option>';
    }
    echo '</select>';
    echo '<button class="btn primary">开始检测</button>';
    echo '</form>';

    if ($statusCheck) {
        $list = $statusCheck['list'] ?? [];
        $bad = 0;
        $hit = 0;
        foreach ($list as $it) {
            if ($it['has_cert']) {
                $hit++;
            }
            if (in_array($it['state'], ['expired', 'revoked', 'too_old'], true)) {
                $bad++;
            }
        }
        echo '<div style="margin:10px 0 14px">';
        echo $hit > 0 ? '<span class="tag ok">查到 ' . $hit . ' 处有证书</span>' : '<span class="tag muted">没有查到证书</span>';
        echo ' ';
        echo $bad > 0 ? '<span class="tag err">其中 ' . $bad . ' 个已过期 / 已吊销 / 超 365 天</span>' : '<span class="tag ok">未发现过期、吊销或超龄</span>';
        echo ' <small class="mono">' . h($statusCheck['udid'] ?? '') . '</small> <small class="muted">检测时间 ' . h($statusCheck['checked'] ?? '') . '</small></div>';
        echo '<table class="table"><thead><tr><th>来源</th><th>是否有证书</th><th>证书编号</th><th>到期时间</th><th>剩余</th><th>有效性</th><th>站点返回</th></tr></thead><tbody>';
        foreach ($list as $it) {
            $tag = [
                'valid'    => '<span class="tag ok">正常</span>',
                'expiring' => '<span class="tag warn">即将过期</span>',
                'expired'  => '<span class="tag err">已过期</span>',
                'revoked'  => '<span class="tag err">已吊销</span>',
                'too_old'  => '<span class="tag warn">超 365 天</span>',
                'none'     => '<span class="tag muted">无证书</span>',
                'unknown'  => '<span class="tag warn">未识别</span>',
            ][$it['state']] ?? '<span class="tag muted">未识别</span>';
            $days = $it['days_left'];
            $daysText = $days === null ? '—' : ($days < 0 ? '已过期 ' . abs((int) $days) . ' 天' : $days . ' 天');
            echo '<tr>';
            echo '<td><b>' . h($it['name']) . '</b>';
            if (!empty($it['cert_name'])) {
                echo '<br><small class="muted">' . h($it['cert_name']) . '</small>';
            }
            echo '</td>';
            echo '<td>' . ($it['has_cert'] ? '<span class="tag ok">有</span>' : '<span class="tag err">无</span>') . '</td>';
            echo '<td class="mono"><small>' . h($it['cert_id'] ?: '—') . '</small></td>';
            echo '<td><small>' . h($it['expire_at'] ?: '—') . '</small></td>';
            echo '<td><small>' . h($daysText) . '</small></td>';
            echo '<td>' . $tag . '<br><small>' . h($it['state_label']) . '</small></td>';
            echo '<td><small>' . h(mb_substr($it['message'], 0, 60)) . '</small></td>';
            echo '</tr>';
        }
        if (!$list) {
            echo '<tr><td colspan="7" class="empty">还没有启用的证书接口</td></tr>';
        }
        echo '</tbody></table>';
    }
    echo '</div>';

    echo '<div class="panel"><div class="panel-head"><h2>已配置接口</h2></div>';
    echo '<table class="table"><thead><tr><th>ID</th><th>接口</th><th>请求</th><th>鉴权</th><th>字段路径</th><th>状态</th><th>操作</th></tr></thead><tbody>';
    foreach ($rows as $r) {
        $auth = ['none' => '无', 'bearer' => 'Bearer', 'header' => 'Header', 'query' => '参数'][$r['auth_type']] ?? '无';
        echo '<tr><td>' . (int) $r['id'] . '</td>';
        echo '<td><b>' . h($r['name']) . '</b><br><small class="mono">' . h($r['url']) . '</small>' . ($r['note'] ? '<br><small class="muted">' . h($r['note']) . '</small>' : '') . '</td>';
        echo '<td>' . h($r['method']) . '<br><small>' . (int) $r['timeout_ms'] . 'ms</small></td>';
        echo '<td>' . $auth . '</td>';
        echo '<td><small class="mono">' . h($r['has_cert_path']) . '</small></td>';
        echo '<td>' . ((int) $r['status'] === 1 ? '<span class="tag ok">启用</span>' : '<span class="tag muted">停用</span>') . '</td>';
        echo '<td class="ops"><a class="btn xs" href="' . admin_url('certapis') . '?edit=' . (int) $r['id'] . '">编辑</a>';
        echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $r['id'] . '"><input type="hidden" name="act" value="toggle"><button class="btn xs">' . ((int) $r['status'] === 1 ? '停用' : '启用') . '</button></form>';
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除这个证书接口？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $r['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form></td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="7" class="empty">还没有配置证书接口，先在上方添加一个</td></tr>';
    }
    echo '</tbody></table>';
}

/* ---------------- 插件库（外链插件，App 工具页同步） ---------------- */
function admin_page_apps(): void
{
    plugins_ensure();
    $page = page_param();
    $size = 20;
    $total = (int) DB::val('SELECT COUNT(*) FROM `apps`');
    $rows  = DB::all("SELECT * FROM `apps` ORDER BY `sort` DESC, `id` DESC LIMIT " . (($page - 1) * $size) . ",$size");
    $cats = ['微信插件', '其他插件'];

    echo '<div class="panel"><div class="panel-head"><h2>插件库</h2><span class="muted">服务端只当中转站：App 下载时现场解析并转发，服务器不留文件</span></div>';

    $ct189Cookie = trim((string) setting('ct189_cookie', ''));
    $ct189At = trim((string) setting('ct189_cookie_at', ''));
    echo '<details style="margin:0 0 14px;border:1px dashed #d3dbe6;border-radius:6px;padding:7px 12px;background:#fafcff">';
    echo '<summary style="cursor:pointer;font-size:12.5px;color:#3b4a5a;outline:none">天翼云登录态：<b style="color:' . ($ct189Cookie !== '' ? '#1a7f37' : '#d4380d') . '">' . ($ct189Cookie !== '' ? '已设置' : '未设置') . '</b>'
        . ($ct189At !== '' ? '<span class="muted" style="margin-left:8px">更新于 ' . h($ct189At) . '</span>' : '')
        . '<span class="muted" style="margin-left:8px">只需设置一次，所有天翼云插件共用；过期了再来扫一次</span></summary>';

    echo '<div style="margin-top:10px">';
    echo '<button type="button" class="btn" id="ct189QrBtn">扫码登录天翼云</button>'
        . '<span class="muted" id="ct189QrMsg" style="margin-left:10px">点一下，用手机「天翼云盘」App 扫码即可，不用复制 Cookie</span>';
    echo '<div id="ct189QrBox" style="display:none;margin-top:10px">'
        . '<img id="ct189QrImg" alt="天翼云登录二维码" style="width:180px;height:180px;border:1px solid #e3eaf3;border-radius:6px;background:#fff">'
        . '<div class="muted" style="margin-top:6px">手机扫码时请关闭 WiFi，用 4G/5G；扫完在手机上点确认</div>'
        . '</div></div>';

    echo '<details style="margin-top:10px"><summary class="muted" style="cursor:pointer">手工粘贴 Cookie（备用）</summary>';
    echo '<form method="post" class="grid-form" style="margin-top:8px">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="save_ct189">';
    echo '<label class="span2">Cookie<textarea name="ct189_cookie" rows="2" placeholder="cookieUserSession=...">' . h($ct189Cookie) . '</textarea>'
        . '<small class="muted">仅在扫码登录不可用时使用</small></label>';
    echo '<div class="span2"><button class="btn">保存 Cookie</button></div></form></details></details>';

    echo '<script>(function(){'
        . 'var btn=document.getElementById("ct189QrBtn"),msg=document.getElementById("ct189QrMsg"),box=document.getElementById("ct189QrBox"),img=document.getElementById("ct189QrImg");'
        . 'if(!btn)return;var tk="",timer=null;'
        . 'function csrf(){var i=document.querySelector(\'input[name="_csrf"]\');return i?i.value:"";}'
        . 'function post(act,extra){var d=new FormData();d.append("_csrf",csrf());d.append("act",act);for(var k in extra)d.append(k,extra[k]);'
        . 'return fetch(location.href,{method:"POST",body:d,credentials:"same-origin"}).then(function(r){return r.json();});}'
        . 'function stop(){if(timer){clearTimeout(timer);timer=null;}}'
        . 'function poll(){post("ct189_qr_poll",{token:tk}).then(function(j){'
        . 'if(!j.ok){msg.style.color="#d4380d";msg.textContent=j.msg||"失败";stop();return;}'
        . 'if(j.done){msg.style.color="#1a7f37";msg.textContent=j.msg||"已保存";stop();setTimeout(function(){location.reload();},1200);return;}'
        . 'msg.style.color="#3b4a5a";msg.textContent=j.msg||"等待扫码…";timer=setTimeout(poll,3000);'
        . '}).catch(function(){msg.style.color="#d4380d";msg.textContent="网络异常，请重试";stop();});}'
        . 'btn.addEventListener("click",function(){stop();msg.style.color="#3b4a5a";msg.textContent="正在生成二维码…";'
        . 'post("ct189_qr_start",{}).then(function(j){if(!j.ok){msg.style.color="#d4380d";msg.textContent=j.msg||"生成失败";return;}'
        . 'tk=j.token;img.src=j.image;box.style.display="block";msg.textContent="请用手机天翼云盘 App 扫码";timer=setTimeout(poll,2000);'
        . '}).catch(function(){msg.style.color="#d4380d";msg.textContent="网络异常，请重试";});});'
        . '})();</script>';

    echo '<form method="post" class="grid-form">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="add">';
    echo '<label>插件名称<input name="name" required maxlength="128" placeholder="例如：微信防撤回"></label>';
    echo '<label>插件分类<select name="category">';
    foreach ($cats as $c) {
        echo '<option value="' . h($c) . '">' . h($c) . '</option>';
    }
    echo '</select></label>';
    echo '<label class="span2">插件外链<input name="url" id="pluginUrl" required placeholder="https://cloud.189.cn/t/xxxx 或 https://xxx.com/xxx.dylib" pattern="https?://.*"></label>';
    echo '<label>下载渠道<select name="channel" id="pluginChannel">'
        . '<option value="direct">直链（链接直接下载）</option>'
        . '<option value="ct189">天翼云盘（分享链接）</option>'
        . '</select></label>';
    echo '<label>排序权重<input type="number" name="sort" value="0"></label>';
    echo '<label>状态<select name="status"><option value="1">上架</option><option value="0">下架</option></select></label>';
    echo '<div class="span2" id="ct189Box" style="display:none;grid-column:1/-1"><div class="grid-form" style="gap:10px">';
    echo '<label>访问码（私密分享必填）<input name="access_code" maxlength="64" placeholder="天翼云提取码，如 obs1"></label>';
    echo '<div style="align-self:end;font-size:11.5px;color:#8a97a6;line-height:1.5">Cookie 不用在这里填：点上方「天翼云 Cookie」设置一次，所有天翼云链接通用。</div>';
    echo '</div></div>';
    echo '<label class="span2">插件介绍<textarea name="description" rows="3" placeholder="显示在 App 插件库卡片里"></textarea></label>';
    echo '<div class="span2"><button class="btn primary">添加插件</button></div></form>';
    echo '<script>(function(){var s=document.getElementById("pluginChannel"),b=document.getElementById("ct189Box"),u=document.getElementById("pluginUrl");'
        . 'function t(){b.style.display=s.value==="ct189"?"":"none";}'
        . 'if(s&&u){u.addEventListener("input",function(){if(/cloud\\.189\\.cn/i.test(u.value)){s.value="ct189";}t();});}'
        . 'if(s){s.addEventListener("change",t);t();}})();</script></div>';

    echo '<table class="table"><thead><tr><th>插件</th><th>分类</th><th>外链 / 访问码</th><th>中转</th><th>状态</th><th>操作</th></tr></thead><tbody>';
    foreach ($rows as $a) {
        echo '<tr><td><form method="post" id="pf' . $a['id'] . '" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="update"><input type="hidden" name="id" value="' . $a['id'] . '">';
        echo '<input name="name" value="' . h($a['name']) . '" class="mini wide" required><br>';
        echo '<textarea name="description" rows="2" class="mini wide" placeholder="插件介绍">' . h((string) $a['description']) . '</textarea></td>';
        echo '<td><select name="category" form="pf' . $a['id'] . '" class="mini">';
        foreach ($cats as $c) {
            echo '<option value="' . h($c) . '"' . ((string) $a['category'] === $c ? ' selected' : '') . '>' . h($c) . '</option>';
        }
        echo '</select></td>';
        $ch = trim((string) ($a['channel'] ?? ''));
        if ($ch === '') {
            $ch = plugin_is_ct189((string) $a['ipa_path']) ? 'ct189' : 'direct';
        }
        echo '<td><input type="hidden" name="channel" form="pf' . $a['id'] . '" value="' . h($ch) . '">';
        echo '<input name="url" form="pf' . $a['id'] . '" value="' . h((string) $a['ipa_path']) . '" class="mini wide" required pattern="https?://.*"><br>';
        echo '<span class="muted" style="font-size:11px">' . ($ch === 'ct189' ? '天翼云盘' : '直链') . '</span> ';
        if ($ch === 'ct189') {
            echo '<input name="access_code" form="pf' . $a['id'] . '" value="' . h((string) ($a['access_code'] ?? '')) . '" class="mini" maxlength="64" placeholder="访问码（可选）">';
        } else {
            echo '<input type="hidden" name="access_code" form="pf' . $a['id'] . '" value="' . h((string) ($a['access_code'] ?? '')) . '">';
        }
        echo '</td>';
        echo '<td>';
        $sz = max((int) ($a['size'] ?? 0), (int) ($a['local_size'] ?? 0));
        echo '<div class="muted" style="font-size:11px">' . ($sz > 0 ? number_format($sz / 1048576, 2) . ' MB' : '大小待解析') . '</div>';
        echo '<div class="muted" style="font-size:10.5px;line-height:1.35">服务器不存文件，App 下载时实时中转</div>';
        echo '<a class="btn xs" href="' . h(site_url() . '/api/v1/plugins/file?id=' . (int) $a['id']) . '" target="_blank" style="margin-top:4px;display:inline-block">测试下载</a>';
        $fe = trim((string) ($a['fetch_error'] ?? ''));
        if ($fe !== '') {
            echo '<div style="font-size:10.5px;color:#e0533d;line-height:1.35;margin-top:3px">' . h(mb_substr($fe, 0, 60)) . '</div>';
        }
        echo '</td>';
        echo '<td><select name="status" form="pf' . $a['id'] . '" class="mini"><option value="1"' . ((int) $a['status'] === 1 ? ' selected' : '') . '>上架</option><option value="0"' . ((int) $a['status'] === 0 ? ' selected' : '') . '>下架</option></select>';
        echo '<input type="hidden" name="sort" form="pf' . $a['id'] . '" value="' . (int) $a['sort'] . '"></td>';
        echo '<td class="ops"><button class="btn xs" form="pf' . $a['id'] . '">保存</button></form>';
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除这个插件？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $a['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form></td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="6" class="empty">插件库为空，先添加一个外链插件</td></tr>';
    }
    echo '</tbody></table>';
    echo pager($total, $page, $size, admin_url('apps') . '?');
}

/* ---------------- 签名记录 ---------------- */
function admin_page_tasks(): void
{
    $page = page_param();
    $size = 20;
    $st = (string) ($_GET['st'] ?? '');
    $w = '1=1';
    $args = [];
    if ($st !== '') {
        $w = '`status`=?';
        $args = [$st];
    }
    $total = (int) DB::val("SELECT COUNT(*) FROM `tasks` WHERE $w", $args);
    $rows  = DB::all("SELECT * FROM `tasks` WHERE $w ORDER BY `id` DESC LIMIT " . (($page - 1) * $size) . ",$size", $args);

    $tabs = ['' => '全部', 'pending' => '排队', 'signing' => '签名中', 'success' => '成功', 'failed' => '失败'];
    echo '<div class="tabs">';
    foreach ($tabs as $k => $t) {
        $cls = $st === $k ? 'on' : '';
        echo '<a class="' . $cls . '" href="' . admin_url('tasks') . '?st=' . $k . '">' . $t . '</a>';
    }
    echo '</div>';

    echo '<table class="table"><thead><tr><th>#</th><th>应用</th><th>用户</th><th>证书</th><th>状态</th><th>时间</th><th>操作</th></tr></thead><tbody>';
    foreach ($rows as $r) {
        $u = DB::one('SELECT nickname FROM `users` WHERE `id`=?', [$r['user_id']]);
        $c = DB::one('SELECT name FROM `certs` WHERE `id`=?', [$r['cert_id']]);
        echo '<tr><td>' . $r['id'] . '</td>';
        echo '<td><b>' . h($r['display_name']) . '</b><br><small>' . h($r['out_bundle_id'] ?: $r['bundle_id']) . ' ' . h($r['version']) . '</small></td>';
        echo '<td>' . h($u['nickname'] ?? '—') . '<br><small>' . h($r['ip']) . '</small></td>';
        echo '<td><small>' . h($c['name'] ?? '—') . '</small></td>';
        echo '<td>' . status_badge($r['status']) . '<br><small>' . h(mb_substr((string) $r['message'], 0, 40)) . '</small></td>';
        echo '<td><small>' . h($r['created_at']) . '</small></td>';
        echo '<td class="ops">';
        if ($r['status'] === 'failed' || $r['status'] === 'success') {
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $r['id'] . '"><input type="hidden" name="act" value="retry"><button class="btn xs">重签</button></form>';
        }
        if ($r['status'] === 'pending' || $r['status'] === 'signing') {
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $r['id'] . '"><input type="hidden" name="act" value="cancel"><button class="btn xs">取消</button></form>';
        }
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除记录？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $r['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form>';
        echo '</td></tr>';
        if (!empty($r['log'])) {
            echo '<tr class="logrow"><td colspan="7"><details><summary>查看签名日志</summary><pre>' . h($r['log']) . '</pre></details></td></tr>';
        }
    }
    if (!$rows) {
        echo '<tr><td colspan="7" class="empty">暂无签名记录</td></tr>';
    }
    echo '</tbody></table>';
    echo pager($total, $page, $size, admin_url('tasks') . '?st=' . urlencode($st));
}

/* ---------------- 渠道拉黑 ---------------- */
function admin_page_blacklist(): void
{
    blacklist_ensure_table();
    $rows = DB::all('SELECT * FROM `blacklist` ORDER BY `id` DESC LIMIT 300');
    $active = 0;
    $global = 0;
    foreach ($rows as $r) {
        if ((int) ($r['status'] ?? 0) === 1) {
            $active++;
            if (($r['scope'] ?? '') === 'global') {
                $global++;
            }
        }
    }

    echo '<div class="panel"><div class="panel-head"><h2>拉黑一台设备</h2></div>';
    echo '<form method="post" class="form-grid">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="save">';
    echo '<label class="span2">设备 UDID<input name="udid" required maxlength="64" placeholder="00008020-001234567890ABCD"></label>';
    echo '<label class="span2">拉黑原因<input name="reason" maxlength="255" placeholder="可选，例如：违规外挂 / 退款 / 到期"></label>';
    echo '<label>拉黑范围<select name="scope"><option value="channel">渠道拉黑（本渠道）</option><option value="global">全局拉黑（所有渠道）</option></select></label>';
    echo '<div class="span2"><button class="btn primary">写入黑名单</button><span class="muted">同一 UDID 已存在时会恢复生效并更新原因。App 启动联网时会自动校验。</span></div>';
    echo '</form></div>';

    echo '<div class="panel"><div class="panel-head"><h2>黑名单记录</h2><span class="muted">生效 ' . $active . ' 条 · 全局 ' . $global . ' 条</span></div>';
    echo '<table class="table"><thead><tr><th>UDID</th><th>原因</th><th>范围</th><th>状态</th><th>更新时间</th><th>操作</th></tr></thead><tbody>';
    if (!$rows) {
        echo '<tr><td colspan="6" class="empty">还没有拉黑记录</td></tr>';
    }
    foreach ($rows as $r) {
        $on = (int) ($r['status'] ?? 0) === 1;
        $isGlobal = ($r['scope'] ?? '') === 'global';
        echo '<tr>';
        echo '<td class="mono">' . h((string) $r['udid']) . '</td>';
        echo '<td>' . ((string) ($r['reason'] ?? '') === '' ? '<span class="muted">—</span>' : h((string) $r['reason'])) . '</td>';
        echo '<td>' . ($isGlobal ? '<span class="pill warn">全局</span>' : '<span class="pill">渠道</span>') . '</td>';
        echo '<td>' . ($on ? '<span class="pill ok">生效</span>' : '<span class="pill">已解除</span>') . '</td>';
        echo '<td class="muted">' . h((string) ($r['updated_at'] ?: $r['created_at'])) . '</td>';
        echo '<td class="row-actions">';
        echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $r['id'] . '"><input type="hidden" name="act" value="toggle"><button class="btn xs">' . ($on ? '解除' : '恢复') . '</button></form>';
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除这条黑名单记录？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $r['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form>';
        echo '</td></tr>';
    }
    echo '</tbody></table>';
    echo '<p class="muted" style="margin-top:12px">前台查询接口：<code>POST /api/sign/blacklist-lookup</code>，请求体 <code>{"udid":"..."}</code>。返回 <code>none / channel / global</code>，会合并芒果公开查询结果；可在「系统设置」里把 <code>blacklist_upstream</code> 留空以只查本地库。</p>';
    echo '</div>';
}

/* ---------------- 公告 ---------------- */
function admin_page_notices(): void
{
    $rows = DB::all('SELECT * FROM `notices` ORDER BY `sort` DESC, `id` DESC LIMIT 50');
    echo '<div class="panel"><div class="panel-head"><h2>发布公告</h2></div>';
    echo '<form method="post" class="grid-form"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="save">';
    echo '<label class="span2">标题<input name="title" required></label>';
    echo '<label class="span2">内容<textarea name="content" rows="4"></textarea></label>';
    echo '<label>类型<select name="type"><option value="notice">通知</option><option value="update">更新</option><option value="activity">活动</option></select></label>';
    echo '<label>排序<input type="number" name="sort" value="0"></label>';
    echo '<label>状态<select name="status"><option value="1">显示</option><option value="0">隐藏</option></select></label>';
    echo '<div class="span2"><button class="btn primary">发布</button></div></form></div>';

    echo '<table class="table"><thead><tr><th>ID</th><th>标题</th><th>内容</th><th>类型</th><th>状态</th><th>发布时间</th><th>操作</th></tr></thead><tbody>';
    foreach ($rows as $n) {
        echo '<tr><td>' . $n['id'] . '</td><td><b>' . h($n['title']) . '</b></td><td><small>' . h(mb_substr((string) $n['content'], 0, 60)) . '</small></td><td>' . h($n['type']) . '</td><td>' . ((int) $n['status'] ? '显示' : '隐藏') . '</td><td><small>' . h($n['created_at']) . '</small></td>';
        echo '<td class="ops"><form method="post" class="inline" onsubmit="return confirm(\'删除公告？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $n['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form></td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="7" class="empty">暂无公告</td></tr>';
    }
    echo '</tbody></table>';
}

/* ---------------- 版本 ---------------- */
function admin_page_versions(): void
{
    $rows = DB::all('SELECT * FROM `versions` ORDER BY `id` DESC LIMIT 30');
    echo '<div class="panel"><div class="panel-head"><h2>发布客户端版本</h2></div>';
    echo '<form method="post" enctype="multipart/form-data" class="grid-form"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="add">';
    echo '<label>版本号<input name="version" placeholder="1.0.6" required></label>';
    echo '<label>Build<input name="build" placeholder="6072"></label>';
    echo '<label class="span2">更新说明<textarea name="note" rows="3"></textarea></label>';
    echo '<label class="span2">下载/安装地址<input name="url" placeholder="留空则用下面上传的 IPA 生成 /update/ipa 下载地址"></label>';
    echo '<label class="span2">客户端 IPA 安装包<input type="file" name="ipa" accept=".ipa"></label>';
    echo '<label>强制更新<select name="force"><option value="0">否</option><option value="1">是</option></select></label>';
    echo '<div class="span2"><button class="btn primary">发布版本</button><span class="muted">客户端启动时会调用 /api/v1/version/check 做比较</span></div></form></div>';
    $latestId = (int) DB::val("SELECT id FROM `versions` WHERE `platform`='ios' ORDER BY `id` DESC LIMIT 1");
    echo '<div class="panel"><div class="panel-head"><h2>版本记录</h2><div style="display:flex;gap:8px;flex-wrap:wrap;align-items:center">';
    echo '<button type="button" class="btn" onclick="yxqVerAll(true)">全选</button>';
    echo '<button type="button" class="btn" onclick="yxqVerAll(false)">全不选</button>';
    echo '<button type="button" class="btn" onclick="yxqVerOld()">只选旧版本</button>';
    echo '<button type="button" class="btn danger" onclick="yxqVerBulk()">批量清理选中</button>';
    echo '<form method="post" class="inline" onsubmit="return confirm(\'只保留最近 5 条版本记录，其余全部清理？\')">'
       . '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="clean_old">'
       . '<input type="hidden" name="keep" value="5"><button class="btn">一键只留最近 5 条</button></form>';
    echo '</div></div>';
    echo '<p class="muted">勾选后点「批量清理选中」，会同时删掉这些记录对应的服务器安装包。<b>当前线上版本（ID ' . $latestId . '）不会被删除</b>，避免客户端更新链路断掉。</p>';
    echo '<form method="post" id="yxqVerBulkForm"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="bulk_delete"></form>';
    echo '<table class="table"><thead><tr><th style="width:38px"><input type="checkbox" onclick="yxqVerAll(this.checked)" style="width:auto"></th><th>ID</th><th>版本</th><th>Build</th><th>说明</th><th>强制</th><th>时间</th><th>操作</th></tr></thead><tbody>';
    foreach ($rows as $v) {
        $isLive = (int) $v['id'] === $latestId;
        echo '<tr><td>' . ($isLive
            ? '<span class="tag ok" title="线上版本，不参与批量清理">线上</span>'
            : '<input type="checkbox" class="yxq-ver-cb" name="ids[]" value="' . (int) $v['id'] . '" form="yxqVerBulkForm" style="width:auto">') . '</td>';
        echo '<td>' . $v['id'] . '</td><td><b>' . h($v['version']) . '</b>' . ($isLive ? ' <span class="tag ok">当前下发</span>' : '') . '</td><td>' . h($v['build']) . '</td><td><small>' . h(mb_substr((string) $v['note'], 0, 50)) . '</small></td><td>' . ((int) $v['force'] ? '是' : '否') . '</td><td><small>' . h($v['created_at']) . '</small></td>';
        echo '<td class="ops"><form method="post" class="inline"' . ($isLive ? ' onsubmit="return confirm(\'这是当前线上版本，删除后客户端将无法更新，确定？\')"' : '') . '><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . $v['id'] . '"><input type="hidden" name="act" value="delete"><button class="btn xs danger">删除</button></form></td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="8" class="empty">暂无版本</td></tr>';
    }
    echo '</tbody></table></div>';
    echo <<<JS
<script>
function yxqVerAll(on){ document.querySelectorAll('.yxq-ver-cb').forEach(function(c){ c.checked = !!on; }); }
function yxqVerOld(){ var a=document.querySelectorAll('.yxq-ver-cb'); a.forEach(function(c,i){ c.checked = i>0; }); }
function yxqVerBulk(){
  var n = document.querySelectorAll('.yxq-ver-cb:checked').length;
  if(!n){ alert('先勾选要清理的版本记录'); return; }
  if(!confirm('确定清理选中的 ' + n + ' 条版本记录？对应的安装包也会一并删除。')) return;
  document.getElementById('yxqVerBulkForm').submit();
}
</script>
JS;
}

/* ---------------- 软件源 ---------------- */
function admin_page_sources(): void
{
    appstore_ensure();
    $tab  = (string) ($_GET['tab'] ?? 'config');
    if (!in_array($tab, ['config', 'apps', 'codes'], true)) {
        $tab = 'config';
    }
    $base = admin_url('sources');
    $url  = site_url() . '/appstore';
    $pub  = (int) setting('appstore_public', 1) === 1;
    $icon = appstore_icon_url();

    echo '<div class="tabs">';
    foreach (['config' => '源配置', 'apps' => '应用列表', 'codes' => '解锁码'] as $k => $label) {
        echo '<a class="' . ($tab === $k ? 'on' : '') . '" href="' . $base . '?tab=' . $k . '">' . $label . '</a>';
    }
    echo '</div>';

    if ($tab === 'config') {
        echo '<div class="panel"><div class="panel-head"><h2>本站软件源</h2><span class="tag ' . ($pub ? 'ok' : 'warn') . '">' . ($pub ? '公开访问' : '仅解锁设备') . '</span></div>';
        echo '<div class="grid-form"><label class="span2">本站软件源地址（客户端添加这个链接）<div style="display:flex;gap:8px;margin-top:7px">';
        echo '<input id="src-url" value="' . h($url) . '" readonly style="flex:1"><button type="button" class="btn" onclick="(function(){var i=document.getElementById(\'src-url\');i.select();document.execCommand(\'copy\');})()">复制</button>';
        echo '<a class="btn" href="' . h($url) . '" target="_blank">访问</a></div></label></div>';
        echo '<form method="post" enctype="multipart/form-data" class="grid-form" style="margin-top:18px"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="save_config">';
        echo '<label>源名称<input name="appstore_name" value="' . h(setting('appstore_name', setting('site_name', '艺祥签'))) . '"></label>';
        echo '<label>源识别标识（Bundle ID）<input name="appstore_bundle_id" value="' . h(setting('appstore_bundle_id', 'com.appstore.yxdz')) . '"></label>';
        echo '<label>公开软件源<select name="appstore_public"><option value="1"' . ($pub ? ' selected' : '') . '>公开，所有设备可下载</option><option value="0"' . (!$pub ? ' selected' : '') . '>不公开，仅解锁设备可下载</option></select></label>';
        echo '<label>加密标记<select name="appstore_encrypted"><option value="0"' . ((int) setting('appstore_encrypted', 0) === 0 ? ' selected' : '') . '>关闭</option><option value="1"' . ((int) setting('appstore_encrypted', 0) === 1 ? ' selected' : '') . '>开启（仅标记）</option></select></label>';
        echo '<label class="span2">解锁发卡地址<input name="appstore_unlock_url" value="' . h(setting('appstore_unlock_url', site_url() . '/appstore/unlock')) . '" placeholder="发卡/购买链接"></label>';
        echo '<label class="span2">软件源公告<textarea name="appstore_notice" rows="4" placeholder="支持占位符：[刷新时间] [到期时间] [软件个数] [近期数量] [拉黑数量] [设备]">' . h(setting('appstore_notice', '欢迎使用艺祥定制软件源')) . '</textarea></label>';
        echo '<label class="span2">源图标<div style="display:flex;gap:14px;align-items:center;margin-top:8px">';
        echo $icon !== '' ? '<img class="thumb" style="width:74px;height:74px" src="' . h($icon) . '">' : '<div class="thumb ph" style="width:74px;height:74px">无图标</div>';
        echo '<div style="flex:1"><input type="file" name="icon_file" accept="image/*"><input name="appstore_icon" value="' . h(setting('appstore_icon', '')) . '" placeholder="也可填图片 URL" style="margin-top:8px"></div></div></label>';
        echo '<div class="span2"><label style="display:flex;align-items:center;gap:8px"><input type="checkbox" name="set_default" value="1" checked style="width:auto"> 同时设为客户端内置默认源（推荐）</label></div>';
        echo '<div class="span2"><button class="btn primary">保存源配置</button><span class="muted" style="margin-left:12px">保存后 /appstore 立即生效</span></div>';
        echo '</form></div>';
    } elseif ($tab === 'apps') {
        $rows = DB::all('SELECT * FROM `appstore_apps` ORDER BY `status` DESC, `weight` DESC, `id` DESC LIMIT 300');
        $preview = $_SESSION['yxq_source_preview'] ?? null;
        echo '<div class="panel"><div class="panel-head"><h2>源内应用</h2><div style="display:flex;gap:8px;flex-wrap:wrap">';
        echo '<button type="button" class="btn primary" onclick="openAppModal()">添加应用</button>';
        echo '<button type="button" class="btn" onclick="openImportModal()">一键搬运</button>';
        echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="app_fix_size"><button class="btn">补齐大小</button></form>';
        echo '<a class="btn" href="' . $base . '?tab=apps">刷新</a>';
        echo '</div></div>';
        echo '<p class="muted">源里只保存应用名称、图标和外部下载地址，不上传 IPA、不保存证书。客户端打开源后直接走这里登记的外链。</p>';
        echo '<table class="table"><thead><tr><th>ID</th><th>图标</th><th>应用</th><th>包名</th><th>版本</th><th>大小</th><th>下载地址</th><th>状态</th><th>操作</th></tr></thead><tbody>';
        foreach ($rows as $a) {
            $aicon = (string) ($a['icon'] ?? '');
            $aicon = $aicon !== '' && stripos($aicon, 'http') !== 0 ? site_url() . '/' . ltrim($aicon, '/') : $aicon;
            $appJson = h(json_encode([
                'id' => (int) $a['id'], 'name' => (string) $a['name'], 'bundle_id' => (string) ($a['bundle_id'] ?? ''),
                'version' => (string) ($a['version'] ?? ''), 'icon' => (string) ($a['icon'] ?? ''),
                'download_url' => (string) ($a['download_url'] ?? ''), 'size' => (int) ($a['size'] ?? 0),
                'description' => (string) ($a['description'] ?? ''), 'requires_unlock' => (int) ($a['requires_unlock'] ?? 0),
                'weight' => (int) ($a['weight'] ?? 0),
            ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
            echo '<tr><td class="mono">' . (int) $a['id'] . '</td>';
            echo '<td>' . ($aicon !== '' ? '<img class="thumb" src="' . h($aicon) . '">' : '<div class="thumb ph">无</div>') . '</td>';
            echo '<td><b>' . h($a['name']) . '</b><br><small class="muted">' . h(mb_substr((string) $a['description'], 0, 36)) . '</small></td>';
            echo '<td class="mono"><small>' . h($a['bundle_id'] ?: '—') . '</small></td><td>' . h($a['version'] ?: '1.0') . '</td>';
            echo '<td>' . ((int) $a['size'] > 0 ? number_format((float) $a['size'] / 1048576, 1) . ' MB' : '—') . '</td>';
            $dl = (string) ($a['download_url'] ?? '');
            echo '<td class="mono"><small title="' . h($dl) . '">' . h(mb_substr($dl, 0, 46)) . (mb_strlen($dl) > 46 ? '…' : '') . '</small></td>';
            echo '<td><span class="tag ' . ((int) $a['status'] ? 'ok' : 'muted') . '">' . ((int) $a['status'] ? '已上架' : '已下架') . '</span>';
            echo ((int) ($a['requires_unlock'] ?? 0) ? '<br><span class="tag warn">需解锁</span>' : '');
            echo ((int) ($a['weight'] ?? 0) ? '<br><span class="tag">置顶</span>' : '') . '</td>';
            echo '<td class="ops" style="min-width:178px">';
            echo '<button type="button" class="btn xs" data-app="' . $appJson . '" onclick="openAppModal(this)">编辑</button> ';
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="app_lock"><input type="hidden" name="id" value="' . (int) $a['id'] . '"><button class="btn xs">' . ((int) ($a['requires_unlock'] ?? 0) ? '设为免费' : '设为需解锁') . '</button></form> ';
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="app_top"><input type="hidden" name="id" value="' . (int) $a['id'] . '"><button class="btn xs">' . ((int) ($a['weight'] ?? 0) ? '取消置顶' : '置顶') . '</button></form> ';
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="app_toggle"><input type="hidden" name="id" value="' . (int) $a['id'] . '"><button class="btn xs">' . ((int) $a['status'] ? '下架' : '上架') . '</button></form> ';
            echo '<form method="post" class="inline" onsubmit="return confirm(\'删除这个应用？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="app_delete"><input type="hidden" name="id" value="' . (int) $a['id'] . '"><button class="btn xs danger">删除</button></form>';
            echo '</td></tr>';
        }
        if (!$rows) {
            echo '<tr><td colspan="9" class="empty">还没有应用，点「添加应用」或「一键搬运」。</td></tr>';
        }
        echo '</tbody></table></div>';

        if (is_array($preview)) {
            $pvItems = array_values((array) ($preview['items'] ?? []));
            echo '<div class="panel" style="border-color:rgba(47,107,255,.45)"><div class="panel-head"><h2>搬运预览</h2><span class="tag">' . count($pvItems) . ' 个应用</span></div>';
            echo '<p class="muted">来源：' . h((string) ($preview['source'] ?? '')) . '；读取时跳过无名称/无下载地址 ' . (int) ($preview['read_skipped'] ?? 0) . ' 个；导入时' . (!empty($preview['skip_same']) ? '跳过同名' : '不跳过同名') . '。不想搬的取消勾选即可。</p>';
            echo '<form method="post" id="pvForm"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="import_commit">';
            echo '<div style="display:flex;gap:10px;align-items:center;margin:0 0 10px">';
            echo '<label style="display:flex;gap:6px;align-items:center;font-size:13px;color:var(--text)"><input type="checkbox" id="pvAll" checked onchange="pvToggle(this.checked)"> 全选</label>';
            echo '<span class="muted" id="pvCount">已选 ' . count($pvItems) . ' 个</span>';
            echo '</div>';
            echo '<table class="table"><thead><tr><th style="width:40px">搬</th><th>名称</th><th>包名</th><th>版本</th><th>大小</th><th>下载地址</th></tr></thead><tbody>';
            foreach ($pvItems as $idx => $it) {
                echo '<tr><td><input type="checkbox" class="pv-pick" name="pick[]" value="' . (int) $idx . '" checked onchange="pvRefresh()"></td>';
                echo '<td><b>' . h((string) $it['name']) . '</b></td><td class="mono"><small>' . h((string) (($it['bundle_id'] ?? '') ?: '—')) . '</small></td><td>' . h((string) $it['version']) . '</td>';
                echo '<td>' . ((int) $it['size'] > 0 ? number_format((float) $it['size'] / 1048576, 1) . ' MB' : '—') . '</td>';
                echo '<td class="mono"><small>' . h(mb_substr((string) $it['download_url'], 0, 60)) . '</small></td></tr>';
            }
            echo '</tbody></table><div style="display:flex;gap:10px;margin-top:14px">';
            echo '<button class="btn primary" id="pvSubmit">导入所选</button>';
            echo '<button class="btn" type="submit" form="pvCancel">取消</button></div></form>';
            echo '<form method="post" id="pvCancel"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="import_cancel"></form>';
            echo '<script>function pvToggle(v){document.querySelectorAll(".pv-pick").forEach(function(c){c.checked=v});var a=document.getElementById("pvAll");if(a)a.checked=v;pvRefresh()}'
                . 'function pvRefresh(){var n=document.querySelectorAll(".pv-pick:checked").length;var c=document.getElementById("pvCount");if(c)c.textContent="已选 "+n+" 个";'
                . 'var s=document.getElementById("pvSubmit");if(s)s.disabled=n===0;'
                . 'var a=document.getElementById("pvAll");if(a)a.checked=n>0&&n===document.querySelectorAll(".pv-pick").length}</script></div>';
        }
        admin_sources_modal_html();
    } else {
        $codes = DB::all('SELECT * FROM `appstore_codes` ORDER BY `id` DESC LIMIT 100');
        $devices = DB::all('SELECT * FROM `appstore_devices` ORDER BY `id` DESC LIMIT 100');
        echo '<div class="panel"><div class="panel-head"><h2>生成解锁码</h2></div>';
        echo '<p class="muted">设备打开 <code>' . h(site_url() . '/appstore/unlock') . '</code>，填 UDID 和这里的解锁码即可绑定。</p>';
        echo '<form method="post" class="grid-form"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="code_add">';
        echo '<label>生成数量<input type="number" name="count" value="10" min="1" max="100"></label>';
        echo '<label>有效天数（0=永久）<input type="number" name="days" value="30" min="0"></label>';
        echo '<div class="span2"><button class="btn primary">生成解锁码</button></div></form>';
        echo '<table class="table" style="margin-top:16px"><thead><tr><th>解锁码</th><th>天数</th><th>状态</th><th>绑定 UDID</th><th>使用时间</th><th>操作</th></tr></thead><tbody>';
        foreach ($codes as $c) {
            echo '<tr><td class="mono"><b>' . h($c['code']) . '</b></td><td>' . ((int) $c['days'] === 0 ? '永久' : (int) $c['days'] . ' 天') . '</td>';
            echo '<td><span class="tag ' . ((int) $c['status'] ? 'ok' : 'muted') . '">' . ((int) $c['status'] ? '已使用' : '未使用') . '</span></td>';
            echo '<td class="mono"><small>' . h($c['udid'] ?: '—') . '</small></td><td><small>' . h($c['used_at'] ?: '—') . '</small></td>';
            echo '<td><form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="code_delete"><input type="hidden" name="id" value="' . $c['id'] . '"><button class="btn xs danger">删除</button></form></td></tr>';
        }
        if (!$codes) {
            echo '<tr><td colspan="6" class="empty">还没有解锁码</td></tr>';
        }
        echo '</tbody></table></div>';

        echo '<div class="panel"><div class="panel-head"><h2>手动解锁设备</h2></div>';
        echo '<form method="post" class="grid-form"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="device_add">';
        echo '<label>设备 UDID<input name="udid" placeholder="00008020-001234567890ABCD" required></label>';
        echo '<label>有效天数（0=永久）<input type="number" name="days" value="30" min="0"></label>';
        echo '<label class="span2">备注<input name="note" placeholder="例如：客户微信昵称"></label>';
        echo '<div class="span2"><button class="btn primary">添加解锁设备</button></div></form>';
        echo '<table class="table" style="margin-top:16px"><thead><tr><th>UDID</th><th>备注</th><th>到期时间</th><th>状态</th><th>添加时间</th><th>操作</th></tr></thead><tbody>';
        foreach ($devices as $d) {
            echo '<tr><td class="mono"><small>' . h($d['udid']) . '</small></td><td>' . h($d['note']) . '</td>';
            echo '<td>' . h($d['expire_at'] ?: '永久') . '</td><td><span class="tag ' . ((int) $d['status'] ? 'ok' : 'muted') . '">' . ((int) $d['status'] ? '已解锁' : '停用') . '</span></td>';
            echo '<td><small>' . h($d['created_at']) . '</small></td>';
            echo '<td><form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="device_delete"><input type="hidden" name="id" value="' . $d['id'] . '"><button class="btn xs danger">删除</button></form></td></tr>';
        }
        if (!$devices) {
            echo '<tr><td colspan="6" class="empty">还没有解锁设备</td></tr>';
        }
        echo '</tbody></table></div>';
    }
}

function admin_sources_modal_html(): void
{
    ?>
    <style>
    .yxq-modal{display:none;position:fixed;inset:0;background:rgba(5,10,20,.62);z-index:999;align-items:center;justify-content:center;padding:18px}
    .yxq-modal-box{width:min(560px,96vw);max-height:92vh;overflow:auto;background:var(--panel);border:1px solid var(--line);border-radius:16px;box-shadow:0 24px 80px rgba(0,0,0,.35);color:var(--text)}
    .yxq-modal-head{display:flex;align-items:center;justify-content:space-between;padding:16px 18px;border-bottom:1px solid var(--line)}
    .yxq-modal-head h2{margin:0;font-size:17px}
    .yxq-close{border:0;background:transparent;color:var(--muted);font-size:22px;line-height:1;cursor:pointer}
    .yxq-form{padding:16px 18px 18px}
    .yxq-form label{display:block;margin-bottom:12px;font-size:13px;color:var(--text)}
    .yxq-form label span{display:block;margin-bottom:6px;color:var(--muted);font-size:12.5px}
    .yxq-form input[type=text],.yxq-form input[type=number],.yxq-form input[type=url],.yxq-form textarea{width:100%;box-sizing:border-box;background:var(--panel2);border:1px solid var(--line);border-radius:8px;color:var(--text);padding:9px 10px;font-size:13px}
    .yxq-form textarea{min-height:76px;resize:vertical}
    .yxq-form .row2{display:grid;grid-template-columns:1fr 1fr;gap:12px}
    .yxq-form .row3{display:grid;grid-template-columns:1fr 1fr;gap:12px}
    .yxq-form .checkline{display:flex;align-items:center;gap:8px;margin:2px 0 14px;color:var(--text);font-size:13px}
    .yxq-form .checkline input{width:auto}
    .yxq-form .iconrow{display:flex;gap:12px;align-items:flex-start}
    .yxq-form .iconrow .thumb{width:64px;height:64px;border-radius:12px;object-fit:cover;background:var(--panel2);border:1px solid var(--line)}
    .yxq-form .iconrow .iconfields{flex:1}
    .yxq-form input[type=file]{font-size:12px;margin-top:6px;max-width:100%}
    .yxq-actions{display:flex;justify-content:flex-end;gap:10px;padding-top:4px}
    .yxq-note{color:var(--muted);font-size:12px;line-height:1.7;margin-top:12px}
    @media(max-width:620px){.yxq-form .row2,.yxq-form .row3{grid-template-columns:1fr}}
    </style>
    <div id="app-modal" class="yxq-modal" aria-hidden="true">
      <div class="yxq-modal-box" role="dialog" aria-modal="true">
        <div class="yxq-modal-head"><h2 id="app-modal-title">添加软件源应用</h2><button type="button" class="yxq-close" onclick="closeAppModal()">×</button></div>
        <form id="app-form" class="yxq-form" method="post" enctype="multipart/form-data" action="<?= h(admin_url('sources')) ?>">
          <input type="hidden" name="_csrf" value="<?= h(csrf()) ?>">
          <input type="hidden" name="act" value="app_save">
          <input type="hidden" name="id" id="app-id" value="">
          <label><span>应用名称 *</span><input type="text" name="app_name" id="app-name" required placeholder="应用名称"></label>
          <div class="row2">
            <label><span>包名</span><input type="text" name="app_bundle" id="app-bundle" placeholder="可选，如 com.example.app"></label>
            <label><span>版本</span><input type="text" name="app_version" id="app-version" value="1.0" placeholder="1.0"></label>
          </div>
          <label><span>图标</span></label>
          <div class="iconrow">
            <img class="thumb" id="app-icon-preview" alt="" style="display:none">
            <div class="iconfields">
              <input type="text" name="app_icon" id="app-icon" placeholder="图片 URL，或上传图片">
              <input type="file" name="app_icon_file" accept="image/*">
            </div>
          </div>
          <label style="margin-top:12px"><span>下载地址 *</span><input type="url" name="app_url" id="app-url" required placeholder="IPA / 安装包直链"></label>
          <div class="row2">
            <label><span>大小</span><input type="text" name="app_size" id="app-size" placeholder="如 128 MB"></label>
            <label><span>权重</span><input type="number" name="app_weight" id="app-weight" value="0" step="1"></label>
          </div>
          <label><span>描述</span><textarea name="app_desc" id="app-desc" placeholder="请输入"></textarea></label>
          <label class="checkline"><input type="checkbox" name="app_requires_unlock" id="app-lock" value="1"> 需解锁（未绑定设备时不下发下载地址）</label>
          <div class="yxq-actions"><button type="button" class="btn" onclick="closeAppModal()">取消</button><button class="btn primary">确定</button></div>
        </form>
      </div>
    </div>

    <div id="import-modal" class="yxq-modal" aria-hidden="true">
      <div class="yxq-modal-box" role="dialog" aria-modal="true">
        <div class="yxq-modal-head"><h2>一键搬运</h2><button type="button" class="yxq-close" onclick="closeImportModal()">×</button></div>
        <form class="yxq-form" method="post" action="<?= h(admin_url('sources')) ?>">
          <input type="hidden" name="_csrf" value="<?= h(csrf()) ?>">
          <input type="hidden" name="act" value="import_preview">
          <label><span>源地址 *</span><input type="url" name="source_url" required placeholder="https://xxx.com/appstore 或本站 http://127.0.0.1:8000/appstore"></label>
          <label><span>UDID</span><input type="text" name="udid" placeholder="已在源站解锁的设备 UDID（必填才能拿到下载地址）"></label>
          <label class="checkline"><input type="checkbox" name="skip_same" value="1" checked> 跳过同名应用</label>
          <div class="yxq-note">外站需要填写已解锁 UDID，否则接口可能返回应用列表但下载地址为空；本站源会直接读取应用列表和外链。搬运只保存名称、图标、大小和下载地址，不下载 IPA。</div>
          <div class="yxq-actions"><button type="button" class="btn" onclick="closeImportModal()">取消</button><button class="btn primary">加载预览</button></div>
        </form>
      </div>
    </div>

    <script>
    function showModal(id){var m=document.getElementById(id);if(m){m.style.display='flex';m.setAttribute('aria-hidden','false');document.body.style.overflow='hidden';}}
    function hideModal(id){var m=document.getElementById(id);if(m){m.style.display='none';m.setAttribute('aria-hidden','true');document.body.style.overflow='';}}
    function closeAppModal(){hideModal('app-modal');}
    function closeImportModal(){hideModal('import-modal');}
    function openImportModal(){showModal('import-modal');}
    function appIconPreview(url){
      var img=document.getElementById('app-icon-preview'); if(!img) return;
      if(!url){img.style.display='none';img.removeAttribute('src');return;}
      img.src=url; img.style.display='block';
      img.onerror=function(){this.style.display='none';};
    }
    function openAppModal(btn){
      var f=document.getElementById('app-form'); if(!f) return;
      f.reset();
      document.getElementById('app-id').value='';
      document.getElementById('app-version').value='1.0';
      document.getElementById('app-weight').value='0';
      document.getElementById('app-icon').value='';
      document.getElementById('app-lock').checked=false;
      document.getElementById('app-modal-title').textContent='添加软件源应用';
      appIconPreview('');
      if(btn && btn.getAttribute('data-app')){
        try{
          var d=JSON.parse(btn.getAttribute('data-app'));
          document.getElementById('app-modal-title').textContent='编辑软件源应用';
          document.getElementById('app-id').value=d.id||'';
          document.getElementById('app-name').value=d.name||'';
          document.getElementById('app-bundle').value=d.bundle_id||'';
          document.getElementById('app-version').value=d.version||'1.0';
          document.getElementById('app-icon').value=d.icon||'';
          document.getElementById('app-url').value=d.download_url||'';
          document.getElementById('app-size').value=(d.size>0? (Math.round(d.size/1048576*10)/10+' MB') : '');
          document.getElementById('app-desc').value=d.description||'';
          document.getElementById('app-weight').value=d.weight||0;
          document.getElementById('app-lock').checked=!!d.requires_unlock;
          appIconPreview(d.icon||'');
        }catch(e){}
      }
      showModal('app-modal');
    }
    document.getElementById('app-icon').addEventListener('input',function(){appIconPreview(this.value.trim());});
    document.getElementById('app-modal').addEventListener('click',function(e){if(e.target===this)closeAppModal();});
    document.getElementById('import-modal').addEventListener('click',function(e){if(e.target===this)closeImportModal();});
    document.addEventListener('keydown',function(e){if(e.key==='Escape'){closeAppModal();closeImportModal();}});
    </script>
    <?php
}

/* ---------------- 日志 ---------------- */
function admin_page_logs(): void
{
    $tab = (string) ($_GET['tab'] ?? 'run');
    if (!in_array($tab, ['run', 'login'], true)) $tab = 'run';
    $base = admin_url('logs');
    echo '<div class="tabs">';
    echo '<a class="' . ($tab === 'run' ? 'on' : '') . '" href="' . $base . '?tab=run">运行日志</a>';
    echo '<a class="' . ($tab === 'login' ? 'on' : '') . '" href="' . $base . '?tab=login">后台登录记录</a>';
    echo '</div>';

    if ($tab === 'login') {
        admin_login_log_table();
        $page = page_param();
        $size = 30;
        $total = (int) DB::val('SELECT COUNT(*) FROM `admin_login_logs`');
        $rows  = DB::all("SELECT * FROM `admin_login_logs` ORDER BY `id` DESC LIMIT " . (($page - 1) * $size) . ",$size");
        $fail24 = (int) DB::val("SELECT COUNT(*) FROM `admin_login_logs` WHERE `ok`=0 AND `created_at`>?", [date('Y-m-d H:i:s', time() - 86400)]);
        $ips24  = (int) DB::val("SELECT COUNT(DISTINCT ip) FROM `admin_login_logs` WHERE `created_at`>?", [date('Y-m-d H:i:s', time() - 86400)]);
        echo '<div class="stat-grid">';
        echo '<div class="stat"><i>24 小时登录失败</i><b>' . $fail24 . '</b><span>次数多说明有人在试密码</span></div>';
        echo '<div class="stat"><i>24 小时来源 IP</i><b>' . $ips24 . '</b><span>出现陌生 IP 要立刻改密码</span></div>';
        echo '<div class="stat"><i>累计记录</i><b>' . $total . '</b><span>成功与失败都留痕</span></div>';
        echo '</div>';
        echo '<div class="panel"><div class="panel-head"><h2>后台登录记录</h2>'
           . '<form method="post" class="inline" onsubmit="return confirm(\'清空全部登录记录？\')">'
           . '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="login_log_clear">'
           . '<button class="btn xs danger">清空记录</button></form></div>';
        echo '<table class="table"><thead><tr><th>#</th><th>时间</th><th>账号</th><th>结果</th><th>IP</th><th>设备 / 系统 / 浏览器</th><th>说明</th></tr></thead><tbody>';
        foreach ($rows as $l) {
            $ok = (int) $l['ok'] === 1;
            echo '<tr><td>' . (int) $l['id'] . '</td><td><small>' . h($l['created_at']) . '</small></td>'
               . '<td><b>' . h($l['username'] ?: '—') . '</b></td>'
               . '<td><span class="tag ' . ($ok ? 'ok' : 'danger') . '">' . ($ok ? '登录成功' : '登录失败') . '</span></td>'
               . '<td class="mono"><small>' . h($l['ip']) . '</small></td>'
               . '<td><small>' . h($l['device']) . '</small><br><small class="muted" title="' . h($l['ua']) . '">' . h(mb_substr((string) $l['ua'], 0, 60)) . '</small></td>'
               . '<td><small>' . h($l['reason'] ?: '—') . '</small></td></tr>';
        }
        if (!$rows) echo '<tr><td colspan="7" class="empty">还没有登录记录</td></tr>';
        echo '</tbody></table></div>';
        echo pager($total, $page, $size, $base . '?tab=login&');
        return;
    }

    $page = page_param();
    $size = 30;
    $total = (int) DB::val('SELECT COUNT(*) FROM `sign_logs`');
    $rows  = DB::all("SELECT * FROM `sign_logs` ORDER BY `id` DESC LIMIT " . (($page - 1) * $size) . ",$size");
    echo '<table class="table"><thead><tr><th>#</th><th>时间</th><th>用户</th><th>任务</th><th>级别</th><th>内容</th><th>IP</th></tr></thead><tbody>';
    foreach ($rows as $l) {
        echo '<tr><td>' . $l['id'] . '</td><td><small>' . h($l['created_at']) . '</small></td><td>' . $l['user_id'] . '</td><td>' . $l['task_id'] . '</td><td>' . h($l['level']) . '</td><td><small>' . h(mb_substr((string) $l['message'], 0, 80)) . '</small></td><td><small>' . h($l['ip']) . '</small></td></tr>';
    }
    if (!$rows) {
        echo '<tr><td colspan="7" class="empty">暂无日志</td></tr>';
    }
    echo '</tbody></table>';
    echo pager($total, $page, $size, admin_url('logs') . '?tab=run&');
}

/* ---------------- 发卡商城 ---------------- */
function admin_page_shop(): void
{
    shop_ensure();
    appstore_ensure();
    $st = (string) ($_GET['st'] ?? '');
    $w = '1=1';
    $args = [];
    if ($st !== '') {
        $w = '`status`=?';
        $args = [$st];
    }
    $total = (int) DB::val("SELECT COUNT(*) FROM `shop_orders` WHERE $w", $args);
    $page = page_param();
    $size = 20;
    $orders = DB::all("SELECT * FROM `shop_orders` WHERE $w ORDER BY `id` DESC LIMIT " . (($page - 1) * $size) . ",$size", $args);
    $products = DB::all('SELECT * FROM `shop_products` ORDER BY `sort` ASC, `id` ASC');
    $codeLeft = (int) DB::val('SELECT COUNT(*) FROM `appstore_codes` WHERE `status`=0');

    echo '<div class="stat-grid">';
    echo '<div class="stat"><i>商品数</i><b>' . count($products) . '</b><span>在售 ' . (int) DB::val('SELECT COUNT(*) FROM `shop_products` WHERE `status`=1') . '</span></div>';
    echo '<div class="stat"><i>待付款订单</i><b>' . (int) DB::val("SELECT COUNT(*) FROM `shop_orders` WHERE `status`='pending'") . '</b><span>需人工确认收款</span></div>';
    echo '<div class="stat"><i>可用解锁码</i><b>' . $codeLeft . '</b><span>软件源解锁码池</span></div>';
    echo '</div>';

    echo '<div class="panel"><div class="panel-head"><h2>添加商品</h2></div><form method="post" class="grid-form">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '">';
    echo '<input type="hidden" name="act" value="product_save">';
    echo '<label>商品名称<input name="name" required placeholder="例如：软件源解锁码 30 天"></label>';
    echo '<label>类型<select name="type"><option value="unlock">软件源解锁码</option><option value="cert">签名证书</option><option value="custom">其他</option></select></label>';
    echo '<label>价格（元）<input name="price" type="number" step="0.01" min="0" value="9.90"></label>';
    echo '<label>有效期天数（解锁码用）<input name="days" type="number" min="0" value="30"></label>';
    echo '<label>库存（-1 为不限）<input name="stock" type="number" value="-1"></label>';
    echo '<label>角标（可空，如 热卖）<input name="badge" maxlength="16"></label>';
    echo '<label class="span2">说明<textarea name="description" rows="3" placeholder="展示在 App 商品卡片里"></textarea></label>';
    echo '<label>自动从解锁码池发码<select name="auto_code"><option value="1">是</option><option value="0">否（人工填发货内容）</option></select></label>';
    echo '<label>状态<select name="status"><option value="1">上架</option><option value="0">下架</option></select></label>';
    echo '<div class="span2"><button class="btn primary">添加商品</button></div></form></div>';

    echo '<div class="panel"><div class="panel-head"><h2>商品列表</h2></div>';
    echo '<table class="table"><thead><tr><th>#</th><th>商品</th><th>类型</th><th>价格</th><th>天数</th><th>库存</th><th>自动发码</th><th>状态</th><th>操作</th></tr></thead><tbody>';
    foreach ($products as $p) {
        $fid = 'pf' . (int) $p['id'];
        echo '<tr><form method="post" id="' . $fid . '"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="product_save"><input type="hidden" name="id" value="' . (int) $p['id'] . '"></form>';
        echo '<td>' . (int) $p['id'] . '</td>';
        echo '<td><input name="name" form="' . $fid . '" class="mini wide" value="' . h((string) $p['name']) . '" required><br><input name="description" form="' . $fid . '" class="mini wide" value="' . h((string) $p['description']) . '" placeholder="说明"></td>';
        echo '<td><select name="type" form="' . $fid . '" class="mini">';
        foreach (['unlock' => '解锁码', 'cert' => '证书', 'custom' => '其他'] as $k => $t) {
            echo '<option value="' . $k . '"' . ((string) $p['type'] === $k ? ' selected' : '') . '>' . $t . '</option>';
        }
        echo '</select></td>';
        echo '<td><input name="price" form="' . $fid . '" type="number" step="0.01" min="0" class="mini" value="' . h((string) $p['price']) . '"></td>';
        echo '<td><input name="days" form="' . $fid . '" type="number" min="0" class="mini" value="' . (int) $p['days'] . '"></td>';
        echo '<td><input name="stock" form="' . $fid . '" type="number" class="mini" value="' . (int) $p['stock'] . '"></td>';
        echo '<td><select name="auto_code" form="' . $fid . '" class="mini"><option value="1"' . ((int) $p['auto_code'] === 1 ? ' selected' : '') . '>是</option><option value="0"' . ((int) $p['auto_code'] === 0 ? ' selected' : '') . '>否</option></select></td>';
        echo '<td><select name="status" form="' . $fid . '" class="mini"><option value="1"' . ((int) $p['status'] === 1 ? ' selected' : '') . '>上架</option><option value="0"' . ((int) $p['status'] === 0 ? ' selected' : '') . '>下架</option></select>';
        echo '<input type="hidden" name="sort" form="' . $fid . '" value="' . (int) $p['sort'] . '">';
        echo '<input type="hidden" name="badge" form="' . $fid . '" value="' . h((string) ($p['badge'] ?? '')) . '">';
        echo '<input type="hidden" name="icon" form="' . $fid . '" value="' . h((string) ($p['icon'] ?? '')) . '"></td>';
        echo '<td class="ops"><button class="btn xs" form="' . $fid . '">保存</button>';
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除这个商品？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $p['id'] . '"><input type="hidden" name="act" value="product_delete"><button class="btn xs danger">删除</button></form></td></tr>';
    }
    if (!$products) {
        echo '<tr><td colspan="9" class="empty">还没有商品，先在上面添加一个</td></tr>';
    }
    echo '</tbody></table></div>';

    $tabs = ['' => '全部', 'pending' => '待付款', 'paid' => '已付款', 'delivered' => '已发货', 'canceled' => '已取消'];
    echo '<div class="panel"><div class="panel-head"><h2>订单</h2></div><div class="tabs">';
    foreach ($tabs as $k => $t) {
        $cls = $st === $k ? 'on' : '';
        echo '<a class="' . $cls . '" href="' . admin_url('shop') . '?st=' . $k . '">' . $t . '</a>';
    }
    echo '</div>';
    echo '<table class="table"><thead><tr><th>订单号</th><th>用户</th><th>商品</th><th>金额</th><th>UDID</th><th>联系方式</th><th>状态</th><th>发货内容</th><th>时间</th><th>操作</th></tr></thead><tbody>';
    foreach ($orders as $o) {
        $u = DB::one('SELECT nickname,udid FROM `users` WHERE `id`=?', [(int) $o['user_id']]);
        echo '<tr><td><small>' . h((string) $o['order_no']) . '</small></td>';
        echo '<td>' . h((string) ($u['nickname'] ?? '—')) . '</td>';
        echo '<td>' . h((string) $o['product_name']) . '<br><small>' . h(shop_type_name((string) $o['product_type'])) . '</small></td>';
        echo '<td>¥' . number_format((float) $o['price'], 2, '.', '') . '</td>';
        echo '<td><small>' . h((string) ($o['udid'] ?? '—')) . '</small></td>';
        echo '<td><small>' . h((string) ($o['contact'] ?? '—')) . '</small></td>';
        echo '<td><b>' . h(shop_status_name((string) $o['status'])) . '</b></td>';
        echo '<td><small>' . h((string) ($o['secret'] ?? '')) . '</small></td>';
        echo '<td><small>' . h((string) $o['created_at']) . '</small></td>';
        echo '<td class="ops">';
        if ((string) $o['status'] === 'pending') {
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $o['id'] . '"><input type="hidden" name="act" value="order_paid"><button class="btn xs">标记已付款</button></form>';
        }
        if ((string) $o['status'] !== 'delivered' && (string) $o['status'] !== 'canceled') {
            echo '<form method="post" class="inline"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $o['id'] . '"><input type="hidden" name="act" value="order_deliver">';
            echo '<input name="secret" class="mini" placeholder="留空自动取解锁码">';
            echo '<button class="btn xs primary">发货</button></form>';
        }
        echo '<form method="post" class="inline" onsubmit="return confirm(\'删除这个订单？\')"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="id" value="' . (int) $o['id'] . '"><input type="hidden" name="act" value="order_delete"><button class="btn xs danger">删除</button></form>';
        echo '</td></tr>';
    }
    if (!$orders) {
        echo '<tr><td colspan="10" class="empty">还没有订单</td></tr>';
    }
    echo '</tbody></table>';
    echo pager($total, $page, $size, admin_url('shop') . '?st=' . $st . '&');
    echo '</div>';
}

/* ---------------- 设置 ---------------- */
function admin_page_settings(): void
{
    $items = [
        ['site_name', '站点/应用名称', 'text'],
        ['site_url', '站点地址（必须 https）', 'text'],
        ['client_api_base', '客户端 API 地址（App 内只读，改这里生效；留空用站点地址）', 'text'],
        ['upload_limit_mb', '单次上传大小上限(MB)', 'number'],
        ['zsign_path', 'zsign 可执行文件路径', 'text'],
        ['allow_source', '允许添加第三方软件源(1/0)', 'number'],
        ['default_source_name', '内置默认源名称', 'text'],
        ['default_source_bundle_id', '内置默认源 Bundle ID', 'text'],
        ['default_source_url', '内置默认源地址（App 首页默认源）', 'text'],
        ['default_source_icon', '内置默认源图标地址（可空）', 'text'],
        ['client_bundle_id', '客户端 Bundle ID（OTA 安装清单用，默认 com.yxqsign.app）', 'text'],
        ['online_sign_url', '在线签名跳转地址（工具页「在线签名」按钮打开的网页）', 'text'],
        ['support_contact', '客服联系方式', 'text'],
        ['social_qq', 'QQ 交流群链接', 'text'],
        ['social_wechat', '公众号跳转链接（可填微信内链接，留空则 App 复制公众号名并打开微信）', 'text'],
        ['wechat_mp_name', '公众号名称（App「关注公众号」弹窗展示）', 'text'],
        ['wechat_mp_qr', '公众号二维码图片地址（保存到相册后可扫码关注）', 'text'],
        ['shop_pay_note', '商城付款说明（下单后展示给用户）', 'textarea'],
        ['shop_notice', '商城顶部公告（可空）', 'text'],
        ['social_reward', '友情赞助链接', 'text'],
        ['blacklist_upstream', '黑名单外部查询接口（留空只查本地）', 'text'],
        ['about_text', '关于说明', 'textarea'],
        ['mail_enabled', '开启邮箱验证码(1/0)：注册与换绑邮箱必须收码验证', 'number'],
        ['mail_host', 'SMTP 服务器（QQ 邮箱填 smtp.qq.com）', 'text'],
        ['mail_port', 'SMTP 端口（SSL 用 465，STARTTLS 用 587）', 'number'],
        ['mail_secure', '加密方式：ssl / tls / none', 'text'],
        ['mail_user', 'SMTP 账号（发信邮箱全地址）', 'text'],
        ['mail_pass', 'SMTP 授权码（QQ 邮箱在设置→账户里开启 SMTP 后生成，不是 QQ 密码）', 'text'],
        ['mail_from', '发件人地址（留空用 SMTP 账号）', 'text'],
        ['mail_from_name', '发件人显示名', 'text'],
    ];
    echo '<div class="panel"><div class="panel-head"><h2>基础设置</h2></div><form method="post" class="grid-form">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '">';
    foreach ($items as $it) {
        [$k, $label, $type] = $it;
        $v = h(setting($k, ''));
        echo '<label class="' . ($type === 'textarea' ? 'span2' : '') . '">' . h($label);
        if ($type === 'textarea') {
            echo '<textarea name="' . $k . '" rows="4">' . $v . '</textarea>';
        } else {
            echo '<input type="' . $type . '" name="' . $k . '" value="' . $v . '">';
        }
        echo '</label>';
    }
    echo '<div class="span2"><button class="btn primary">保存设置</button><span class="muted">修改 site_url 后需重新生成安装链接</span></div></form></div>';

    /* 邮箱验证码：服务商一键填充 + 测试发信 */
    $ready = mail_ready();
    echo '<div class="panel"><div class="panel-head"><h2>邮箱验证码 · 发信通道</h2><span class="tag ' . ($ready ? 'ok' : 'warn') . '">' . ($ready ? '已开启' : '未开启') . '</span></div>';
    echo '<p class="muted">先点下面的服务商按钮自动填好服务器/端口/加密方式，再回到上方填「SMTP 账号」和「授权码」并保存。'
       . '163 邮箱在网页版「设置 → POP3/SMTP/IMAP」开启服务后生成<b>授权码</b>；QQ 邮箱在「设置 → 账户」开启 SMTP 后生成授权码。都不是邮箱登录密码。</p>';
    echo '<div style="display:flex;gap:8px;flex-wrap:wrap;margin:10px 0 16px">';
    foreach ([
        ['163 邮箱', 'smtp.163.com', 465, 'ssl'],
        ['126 邮箱', 'smtp.126.com', 465, 'ssl'],
        ['QQ 邮箱', 'smtp.qq.com', 465, 'ssl'],
        ['Foxmail', 'smtp.qq.com', 465, 'ssl'],
        ['Gmail', 'smtp.gmail.com', 465, 'ssl'],
        ['Outlook', 'smtp.office365.com', 587, 'tls'],
        ['阿里企业邮', 'smtp.qiye.aliyun.com', 465, 'ssl'],
        ['腾讯企业邮', 'smtp.exmail.qq.com', 465, 'ssl'],
    ] as $p) {
        [$label, $host, $port, $sec] = $p;
        echo '<button type="button" class="btn" onclick="yxqMailPreset(' . h(json_encode($host)) . ',' . (int) $port . ',' . h(json_encode($sec)) . ')">' . h($label) . '</button>';
    }
    echo '</div>';
    echo '<form method="post" class="grid-form"><input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="mail_test">';
    echo '<label class="span2">测试收件地址<input name="to" placeholder="填你自己的邮箱，点下面按钮收一封测试信"></label>';
    echo '<div class="span2"><button class="btn primary">发送测试邮件</button><span class="muted" style="margin-left:12px">失败会直接把 SMTP 原始报错和原因显示出来</span></div></form>';
    echo '<ul class="kv" style="margin-top:14px">';
    echo '<li><span>当前服务器</span><b>' . h(setting('mail_host', '未填') ?: '未填') . ':' . (int) setting('mail_port', 465) . ' · ' . h(setting('mail_secure', 'ssl')) . '</b></li>';
    echo '<li><span>SMTP 账号</span><b>' . h(setting('mail_user', '未填') ?: '未填') . '</b></li>';
    echo '<li><span>授权码</span><b>' . (setting('mail_pass', '') !== '' ? '已填写' : '未填写') . '</b></li>';
    echo '</ul>';
    echo <<<JS
<script>
function yxqMailPreset(host, port, sec){
  var f = document.querySelector('form.grid-form');
  var set = function(n, v){ var el = document.querySelector('[name="'+n+'"]'); if(el){ el.value = v; el.style.background='#fff7e0'; } };
  set('mail_host', host); set('mail_port', port); set('mail_secure', sec);
  alert('已填入 ' + host + ':' + port + '（' + sec + '）\\n请继续填写 SMTP 账号与授权码，然后点「保存设置」。');
}
</script>
JS;
    echo '</div>';
}

/* ---------------- 账号 ---------------- */
function admin_page_admins(): void
{
    echo '<div class="panel"><div class="panel-head"><h2>修改后台密码</h2></div><form method="post" class="grid-form">';
    echo '<input type="hidden" name="_csrf" value="' . csrf() . '"><input type="hidden" name="act" value="password">';
    echo '<label>原密码<input type="password" name="old" required></label>';
    echo '<label>新密码<input type="password" name="new" minlength="6" required></label>';
    echo '<div class="span2"><button class="btn primary">保存</button></div></form></div>';
    echo '<div class="panel"><div class="panel-head"><h2>安全提醒</h2></div><ul class="kv">';
    echo '<li><span>后台入口</span><b>' . h(admin_url()) . '</b></li>';
    echo '<li><span>storage 目录</span><b>含证书私钥，务必禁止外部访问，并做好备份</b></li>';
    echo '<li><span>HTTPS</span><b>itms-services 必须 https，请在宝塔申请 SSL</b></li>';
    echo '</ul></div>';
}

