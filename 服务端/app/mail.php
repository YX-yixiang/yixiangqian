<?php
/**
 * 邮箱验证码：发信 + 校验。
 *
 * 用在哪：
 *   - 注册账号（scene=register）：防止拿随便编的邮箱批量注册
 *   - 换绑邮箱（scene=rebind）  ：账号名可以随便改，邮箱必须验过才能改
 *
 * 发信走标准 SMTP（465 SSL / 587 STARTTLS），参数在后台「基础设置」里填，
 * 不写死任何邮箱账号。QQ 邮箱要用「SMTP 授权码」，不是 QQ 密码。
 */
declare(strict_types=1);

function mail_config(): array
{
    return [
        'host'    => trim((string) setting('mail_host', '')),
        'port'    => (int) (setting('mail_port', 465) ?: 465),
        'user'    => trim((string) setting('mail_user', '')),
        'pass'    => (string) setting('mail_pass', ''),
        'from'    => trim((string) setting('mail_from', '')),
        'name'    => trim((string) setting('mail_from_name', '艺祥签')),
        'secure'  => strtolower(trim((string) setting('mail_secure', 'ssl'))), // ssl | tls | none
        'enabled' => (string) setting('mail_enabled', '0') === '1',
    ];
}

function mail_ready(): bool
{
    $c = mail_config();
    return $c['enabled'] && $c['host'] !== '' && $c['user'] !== '' && $c['pass'] !== '';
}

/** 极简 SMTP 客户端，够用且不依赖 PHPMailer。支持 QQ / 163 / 126 / Gmail / 企业邮箱 */
function mail_send(string $to, string $subject, string $bodyText): array
{
    $c = mail_config();
    if (!mail_ready()) return ['ok' => false, 'msg' => '邮件服务未开启或未配置（后台 → 基础设置 → 邮箱验证码）'];

    // 163 / 126 / yeah 强制要求 From 与认证账号完全一致，否则 553 Mail from must equal authorized user
    $host = strtolower($c['host']);
    $strictFrom = (bool) preg_match('/(163|126|yeah|188)\.com$/', $host);
    $from = $c['from'] !== '' ? $c['from'] : $c['user'];
    if ($strictFrom && strtolower($from) !== strtolower($c['user'])) {
        $from = $c['user'];
    }
    $remote = ($c['secure'] === 'ssl' ? 'ssl://' : 'tcp://') . $c['host'] . ':' . $c['port'];
    $errno = 0; $errstr = '';
    $fp = @stream_socket_client($remote, $errno, $errstr, 15, STREAM_CLIENT_CONNECT,
        stream_context_create(['ssl' => ['verify_peer' => false, 'verify_peer_name' => false]]));
    if (!$fp) return ['ok' => false, 'msg' => "连不上邮件服务器：{$errstr}"];
    stream_set_timeout($fp, 15);

    $read = function () use ($fp): string {
        $out = '';
        while (($line = fgets($fp, 1024)) !== false) {
            $out .= $line;
            if (strlen($line) < 4 || $line[3] !== '-') break;
        }
        return $out;
    };
    $cmd = function (string $s, array $expect) use ($fp, $read): array {
        if ($s !== '') fwrite($fp, $s . "\r\n");
        $r = $read();
        $code = (int) substr($r, 0, 3);
        return [in_array($code, $expect, true), $code, trim($r)];
    };

    $steps = [];
    [$ok, $code, $raw] = $cmd('', [220]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "SMTP 未就绪：{$raw}"]; }

    $ehlo = $_SERVER['SERVER_NAME'] ?? 'sign.yixsc.cn';
    [$ok, , $raw] = $cmd('EHLO ' . $ehlo, [250]);
    if (!$ok) [$ok, , $raw] = $cmd('HELO ' . $ehlo, [250]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "EHLO 失败：{$raw}"]; }

    if ($c['secure'] === 'tls') {
        [$ok, , $raw] = $cmd('STARTTLS', [220]);
        if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "STARTTLS 失败：{$raw}"]; }
        if (!@stream_socket_enable_crypto($fp, true, STREAM_CRYPTO_METHOD_TLS_CLIENT)) {
            fclose($fp); return ['ok' => false, 'msg' => 'TLS 握手失败'];
        }
        $cmd('EHLO ' . $ehlo, [250]);
    }

    [$ok, , $raw] = $cmd('AUTH LOGIN', [334]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "不支持 AUTH LOGIN：{$raw}"]; }
    [$ok, , $raw] = $cmd(base64_encode($c['user']), [334]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "用户名被拒：{$raw}"]; }
    [$ok, , $raw] = $cmd(base64_encode($c['pass']), [235]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => '认证失败：' . mail_explain($raw)]; }

    [$ok, , $raw] = $cmd('MAIL FROM:<' . $from . '>', [250]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "发件人被拒：{$raw}"]; }
    [$ok, , $raw] = $cmd('RCPT TO:<' . $to . '>', [250, 251]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "收件人被拒：{$raw}"]; }
    [$ok, , $raw] = $cmd('DATA', [354]);
    if (!$ok) { fclose($fp); return ['ok' => false, 'msg' => "DATA 被拒：{$raw}"]; }

    $domain = preg_replace('/^.*@/', '', $from) ?: 'localhost';
    $headers = [
        'From: ' . mail_encode_name($c['name']) . ' <' . $from . '>',
        'To: <' . $to . '>',
        'Subject: ' . mail_encode_name($subject),
        // 163 对缺少 Message-ID / Date 的信直接判垃圾（554 DT:SPM），这两个头必须带
        'Message-ID: <' . bin2hex(random_bytes(12)) . '@' . $domain . '>',
        'Date: ' . date('r'),
        'MIME-Version: 1.0',
        'Content-Type: text/plain; charset=UTF-8',
        'Content-Transfer-Encoding: base64',
        'X-Mailer: YXQ-Mailer',
    ];
    $data = implode("\r\n", $headers) . "\r\n\r\n" . chunk_split(base64_encode($bodyText), 76, "\r\n");
    $data = preg_replace('/^\./m', '..', $data);
    [$ok, , $raw] = $cmd($data . "\r\n.", [250]);
    $cmd('QUIT', [221]);
    fclose($fp);

    return $ok ? ['ok' => true, 'msg' => '已发送'] : ['ok' => false, 'msg' => '投递失败：' . mail_explain($raw)];
}

/** 把 SMTP 的原始报错翻译成能照着改的提示 */
function mail_explain(string $raw): string
{
    $r = trim($raw);
    if (stripos($r, 'DT:SPM') !== false) {
        return $r . '（163 判定为垃圾邮件：换个发信邮箱、降低发送频率，或先在网页版给收件人发一封正常邮件）';
    }
    if (stripos($r, 'must equal authorized user') !== false || stripos($r, '553') === 0) {
        return $r . '（发件人地址必须和 SMTP 账号完全一致）';
    }
    if (stripos($r, '535') === 0 || stripos($r, 'authentication fail') !== false) {
        return $r . '（授权码不对：163 在「设置 → POP3/SMTP/IMAP」开启服务后生成授权码，不是邮箱登录密码）';
    }
    if (stripos($r, '550') === 0 && stripos($r, 'User not found') !== false) {
        return $r . '（收件地址不存在）';
    }
    return $r;
}

function mail_encode_name(string $s): string
{
    return preg_match('/[\x80-\xff]/', $s) ? '=?UTF-8?B?' . base64_encode($s) . '?=' : $s;
}

/* ---------------- 验证码 ---------------- */

function email_code_table(): void
{
    static $done = false;
    if ($done) return;
    $done = true;
    DB::run("CREATE TABLE IF NOT EXISTS `email_codes` (
        `id` INT UNSIGNED NOT NULL AUTO_INCREMENT,
        `email` VARCHAR(120) NOT NULL,
        `scene` VARCHAR(20) NOT NULL DEFAULT 'register',
        `code_hash` CHAR(64) NOT NULL,
        `ip` VARCHAR(45) NOT NULL DEFAULT '',
        `tries` TINYINT NOT NULL DEFAULT 0,
        `used` TINYINT NOT NULL DEFAULT 0,
        `expires_at` INT UNSIGNED NOT NULL,
        `created_at` INT UNSIGNED NOT NULL,
        PRIMARY KEY (`id`),
        KEY `idx_email_scene` (`email`, `scene`, `id`),
        KEY `idx_ip` (`ip`, `created_at`)
    ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
}

function email_valid(string $email): bool
{
    return (bool) preg_match('/^[0-9A-Za-z._%+\-]+@[0-9A-Za-z.\-]+\.[A-Za-z]{2,}$/', $email);
}

/**
 * 发验证码。scene: register | rebind
 * 限流：同邮箱 60 秒一封、同邮箱每天 10 封、同 IP 每天 20 封。
 */
function email_code_send(string $email, string $scene): array
{
    $email = strtolower(trim($email));
    $scene = in_array($scene, ['register', 'rebind'], true) ? $scene : 'register';
    if (!email_valid($email)) return ['ok' => false, 'msg' => '邮箱格式不正确'];
    if (!mail_ready()) return ['ok' => false, 'msg' => '邮箱验证暂未开启，请联系客服'];

    email_code_table();
    $now = time();
    $ip = client_ip();

    $last = (int) DB::val("SELECT MAX(created_at) FROM email_codes WHERE email=? AND scene=?", [$email, $scene]);
    if ($last && $now - $last < 60) {
        return ['ok' => false, 'msg' => '发送太频繁，请 ' . (60 - ($now - $last)) . ' 秒后再试'];
    }
    $dayMail = (int) DB::val("SELECT COUNT(*) FROM email_codes WHERE email=? AND created_at>?", [$email, $now - 86400]);
    if ($dayMail >= 10) return ['ok' => false, 'msg' => '该邮箱今天获取验证码次数已达上限'];
    $dayIp = (int) DB::val("SELECT COUNT(*) FROM email_codes WHERE ip=? AND created_at>?", [$ip, $now - 86400]);
    if ($dayIp >= 20) return ['ok' => false, 'msg' => '当前网络今天获取验证码次数已达上限'];

    $code = (string) random_int(100000, 999999);
    $site = (string) setting('site_name', '艺祥签');
    $what = $scene === 'rebind' ? '换绑邮箱' : '注册账号';
    $body = "【{$site}】{$what}验证码：{$code}\r\n\r\n"
          . "10 分钟内有效，请勿转发给他人。\r\n"
          . "如果不是你本人操作，忽略这封邮件即可。\r\n";
    $sent = mail_send($email, "{$site} {$what}验证码", $body);
    if (!$sent['ok']) return $sent;

    DB::insert('email_codes', [
        'email' => $email, 'scene' => $scene,
        'code_hash' => hash('sha256', $code . '|' . $email . '|' . $scene),
        'ip' => $ip, 'expires_at' => $now + 600, 'created_at' => $now,
    ]);
    return ['ok' => true, 'msg' => '验证码已发送，10 分钟内有效'];
}

/** 校验并核销验证码（一次性）。失败返回原因 */
function email_code_consume(string $email, string $code, string $scene): array
{
    $email = strtolower(trim($email));
    $code = trim($code);
    if (!preg_match('/^\d{6}$/', $code)) return ['ok' => false, 'msg' => '请输入 6 位邮箱验证码'];
    email_code_table();
    $row = DB::one("SELECT * FROM email_codes WHERE email=? AND scene=? AND used=0 ORDER BY id DESC LIMIT 1", [$email, $scene]);
    if (!$row) return ['ok' => false, 'msg' => '请先获取邮箱验证码'];
    if ((int) $row['expires_at'] < time()) return ['ok' => false, 'msg' => '验证码已过期，请重新获取'];
    if ((int) $row['tries'] >= 5) return ['ok' => false, 'msg' => '验证码错误次数过多，请重新获取'];

    $want = hash('sha256', $code . '|' . $email . '|' . $scene);
    if (!hash_equals((string) $row['code_hash'], $want)) {
        DB::update('email_codes', ['tries' => (int) $row['tries'] + 1], 'id=?', [(int) $row['id']]);
        return ['ok' => false, 'msg' => '验证码不正确'];
    }
    DB::update('email_codes', ['used' => 1], 'id=?', [(int) $row['id']]);
    return ['ok' => true, 'msg' => '验证通过'];
}