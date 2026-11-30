# 在 Windows 上把证书/描述文件转成 GitHub Secrets 需要的 Base64
# 用法：
#   powershell -ExecutionPolicy Bypass -File make-secrets.ps1 -Path "C:\path\cert.p12"
# 会在同目录生成 cert.p12.b64.txt，内容即要粘贴的 Secret 值。

param(
    [Parameter(Mandatory = $true)][string]$Path
)

if (-not (Test-Path -LiteralPath $Path)) { throw "文件不存在：$Path" }

$bytes = [System.IO.File]::ReadAllBytes($Path)
$b64 = [Convert]::ToBase64String($bytes)   # 单行，无换行符

$out = "$Path.b64.txt"
[System.IO.File]::WriteAllText($out, $b64, (New-Object System.Text.UTF8Encoding($false)))

Write-Host "已生成：$out"
Write-Host "长度：$($b64.Length) 字符"
Write-Host ""
Write-Host "把该文件内容整段复制，粘贴到 GitHub 仓库 Settings -> Secrets and variables -> Actions 里对应的 Secret。"
try { Set-Clipboard -Value $b64; Write-Host "（已同时复制到剪贴板）" } catch { }
