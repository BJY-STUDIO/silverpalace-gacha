<#
.SYNOPSIS
  白银之城 · 国服抽卡记录抓取脚本（iOS 抓包凭证版）
  适配自啪啦本舖 fetch.ps1 v3.0 的直连协议，针对国服 + iOS 玩家场景改造：
  凭证来源从 PC 客户端 HeSDK 缓存改为 iOS HAR 抓包（免装 PC 客户端）。

.DESCRIPTION
  原理（2026-12-15 实测验证，7/7 签名样本命中）：
    1. 从 HAR 的 queryversionres / server_info URL 提取 channel_token、hei_token
       （iOS 凭证实测 7 天后仍有效）；从 gacha/redirect URL 提取 role_id/user_id/world_id/udid
    2. ECDH P-256（SDK 服务器静态公钥）→ SHA256 → AES-256-GCM 加密 authorize 请求
       payload 仅 4 字段：channelToken / heiToken / udid / channelName
    3. 响应同密钥解密 → 一次性 ticket（每池独立申请）
    4. sign = MD5(12参数按字典序 k=UrlEncode(v) 用&拼接 + GachaSecret)
    5. GET gacha/redirect?pool_id=XXXX&...&sign=... → HTML 中的 GACHA_ACCESS_TOKEN
       4001（首演剧目）虽已关闭入口，服务端仍保留记录，可正常补抓
    6. get_list?page=N&cursor=...&t=毫秒 翻页（仅这三个参数，勿加其他参数）

  输出：
    - 扁平数组 JSON（pool_id/pool_type_name/item_name/item_type_name/date/level），
      可直接上传 https://silverpalace-gacha.pages.dev/ 的"导入记录文件"
    - 控制台打印每池 token 与 redirect URL，可粘贴进网页版"手动输入凭证"

.EXAMPLE
  .\fetch_cn.ps1 -HarFile "D:\path\Stream.har" -OutFile ".\gacha_export.json" -SdkServerPub "<自行分析获取>" -GachaSecret "<自行分析获取>"
.EXAMPLE
  .\fetch_cn.ps1 -ChannelToken "xxx" -HeiToken "yyy" -Udid "zzz" -RoleId "<你的role_id>" -UserId "<你的user_id>" -WorldId "<你的world_id>" -SdkServerPub "..." -GachaSecret "..."
.NOTES
  仅读取本人账号记录，数据全部留在本地，不上传任何第三方站点。
  本脚本不内置任何密钥：SDK 服务器公钥与签名密钥须以 -SdkServerPub / -GachaSecret
  （或环境变量 SPT_SDK_PUB / SPT_GACHA_SECRET）自行传入，常量请从本人抓包分析获取。
  需要 Windows PowerShell 5.1+（CNG 加密）；运行目录无特殊要求。
#>
param(
    [string]$HarFile,
    [string]$ChannelToken,
    [string]$HeiToken,
    [string]$Udid,
    [string]$RoleId,
    [string]$UserId,
    [string]$WorldId,
    [string]$Pools = "1001,1002,2001,3001,4001",
    [string]$OutFile = ".\gacha_export.json",
    [string]$GameVersion = "1001.0.1",
    [int]$DelayMs = 450,
    [string]$SdkServerPub,
    [string]$GachaSecret
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch {}
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}

# ===== 国服 iOS 常量（实测验证） =====
$SdkBaseUrl  = "https://loginapi.leyuansu.com/v3"
$DcAppId     = "silver_ioscn_prod"
$GachaOrigin = "https://pd-release-cn-gacha.happyelement.com.cn"
$Region      = "cn"
$Lang        = "c_zh"
$ChannelName = "mobile"
$Platform    = "apple_release"
# 密钥不内置：从参数或环境变量读取（常量请自行从抓包分析获取，本项目不分发）
if (-not $SdkServerPub) { $SdkServerPub = $env:SPT_SDK_PUB }
if (-not $GachaSecret)  { $GachaSecret  = $env:SPT_GACHA_SECRET }
if (-not $SdkServerPub -or -not $GachaSecret) {
    throw "缺少密钥：请通过 -SdkServerPub / -GachaSecret 参数或 SPT_SDK_PUB / SPT_GACHA_SECRET 环境变量传入（从本人抓包分析获取）"
}
$PoolNames = @{ "1001"="固定剧目"; "1002"="固定独白"; "2001"="限时剧目"; "3001"="限时独白"; "4001"="首演剧目" }

# ===== CNG 加密助手（ECDH P-256 + AES-GCM，兼容 PS5.1 .NET Framework） =====
if (-not ([System.Management.Automation.PSTypeName]'SpCnCrypto').Type) {
Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

public static class SpCnCrypto {
    private const uint BCRYPT_ECDH_PUBLIC_P256_MAGIC = 0x314B4345;

    [StructLayout(LayoutKind.Sequential)]
    private struct BCRYPT_BUFFER { public uint cbBuffer; public uint BufferType; public IntPtr pvBuffer; }
    [StructLayout(LayoutKind.Sequential)]
    private struct BCRYPT_BUFFER_DESC { public uint ulVersion; public uint cBuffers; public IntPtr pBuffers; }
    [StructLayout(LayoutKind.Sequential)]
    private struct BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO {
        public uint cbSize; public uint dwInfoVersion;
        public IntPtr pbNonce; public uint cbNonce;
        public IntPtr pbAuthData; public uint cbAuthData;
        public IntPtr pbTag; public uint cbTag;
        public IntPtr pbMacContext; public uint cbMacContext;
        public uint cbAAD; public ulong cbData; public uint dwFlags;
    }

    [DllImport("bcrypt.dll", CharSet=CharSet.Unicode)] private static extern int BCryptOpenAlgorithmProvider(out IntPtr h, string alg, string impl, uint flags);
    [DllImport("bcrypt.dll")] private static extern int BCryptCloseAlgorithmProvider(IntPtr h, uint flags);
    [DllImport("bcrypt.dll", CharSet=CharSet.Unicode)] private static extern int BCryptSetProperty(IntPtr h, string prop, byte[] val, int cb, uint flags);
    [DllImport("bcrypt.dll")] private static extern int BCryptGenerateKeyPair(IntPtr hAlg, out IntPtr hKey, uint len, uint flags);
    [DllImport("bcrypt.dll")] private static extern int BCryptFinalizeKeyPair(IntPtr hKey, uint flags);
    [DllImport("bcrypt.dll", CharSet=CharSet.Unicode)] private static extern int BCryptExportKey(IntPtr hKey, IntPtr hExp, string blob, byte[] outBuf, int cb, out int pcb, uint flags);
    [DllImport("bcrypt.dll", CharSet=CharSet.Unicode)] private static extern int BCryptImportKeyPair(IntPtr hAlg, IntPtr hImp, string blob, out IntPtr hKey, byte[] buf, int cb, uint flags);
    [DllImport("bcrypt.dll")] private static extern int BCryptSecretAgreement(IntPtr hPriv, IntPtr hPub, out IntPtr hSecret, uint flags);
    [DllImport("bcrypt.dll", CharSet=CharSet.Unicode)] private static extern int BCryptDeriveKey(IntPtr hSecret, string kdf, ref BCRYPT_BUFFER_DESC p, byte[] outKey, int cb, out int pcb, uint flags);
    [DllImport("bcrypt.dll")] private static extern int BCryptDestroySecret(IntPtr h);
    [DllImport("bcrypt.dll")] private static extern int BCryptDestroyKey(IntPtr h);
    [DllImport("bcrypt.dll")] private static extern int BCryptGenerateSymmetricKey(IntPtr hAlg, out IntPtr hKey, IntPtr obj, int cbObj, byte[] secret, int cb, uint flags);
    [DllImport("bcrypt.dll")] private static extern int BCryptEncrypt(IntPtr hKey, byte[] input, int cbIn, ref BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO info, IntPtr iv, int cbIV, byte[] output, int cbOut, out int pcb, uint flags);
    [DllImport("bcrypt.dll")] private static extern int BCryptDecrypt(IntPtr hKey, byte[] input, int cbIn, ref BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO info, IntPtr iv, int cbIV, byte[] output, int cbOut, out int pcb, uint flags);

    private static readonly byte[] P256SpkiPrefix = {
        0x30,0x59,0x30,0x13,0x06,0x07,0x2A,0x86,0x48,0xCE,0x3D,0x02,0x01,
        0x06,0x08,0x2A,0x86,0x48,0xCE,0x3D,0x03,0x01,0x07,0x03,0x42,0x00,0x04 };

    private static void Check(int s, string op) { if (s != 0) throw new InvalidOperationException(op + " NTSTATUS=0x" + s.ToString("X8")); }

    public static void EcdhP256DeriveSha256(string serverSpkiB64, out byte[] symKey32, out string clientSpkiB64) {
        byte[] srvSpki = Convert.FromBase64String(serverSpkiB64);
        if (srvSpki.Length != 91 || srvSpki[26] != 0x04) throw new InvalidOperationException("Invalid P-256 SPKI.");
        byte[] srvBlob = new byte[72];
        BitConverter.GetBytes(BCRYPT_ECDH_PUBLIC_P256_MAGIC).CopyTo(srvBlob, 0);
        BitConverter.GetBytes((uint)32).CopyTo(srvBlob, 4);
        Buffer.BlockCopy(srvSpki, 27, srvBlob, 8, 64);
        IntPtr hAlg=IntPtr.Zero, hCli=IntPtr.Zero, hSrv=IntPtr.Zero, hSecret=IntPtr.Zero, pHash=IntPtr.Zero, pBuf=IntPtr.Zero;
        try {
            Check(BCryptOpenAlgorithmProvider(out hAlg, "ECDH_P256", null, 0), "OpenAlg");
            Check(BCryptGenerateKeyPair(hAlg, out hCli, 256, 0), "GenPair");
            Check(BCryptFinalizeKeyPair(hCli, 0), "Finalize");
            int n;
            Check(BCryptExportKey(hCli, IntPtr.Zero, "ECCPUBLICBLOB", null, 0, out n, 0), "ExpSize");
            byte[] cliBlob = new byte[n];
            Check(BCryptExportKey(hCli, IntPtr.Zero, "ECCPUBLICBLOB", cliBlob, n, out n, 0), "Export");
            byte[] cliSpki = new byte[P256SpkiPrefix.Length + 64];
            Buffer.BlockCopy(P256SpkiPrefix, 0, cliSpki, 0, P256SpkiPrefix.Length);
            Buffer.BlockCopy(cliBlob, 8, cliSpki, P256SpkiPrefix.Length, 64);
            clientSpkiB64 = Convert.ToBase64String(cliSpki);
            Check(BCryptImportKeyPair(hAlg, IntPtr.Zero, "ECCPUBLICBLOB", out hSrv, srvBlob, srvBlob.Length, 0), "Import");
            Check(BCryptSecretAgreement(hCli, hSrv, out hSecret, 0), "Agreement");
            pHash = Marshal.StringToHGlobalUni("SHA256");
            var buf = new BCRYPT_BUFFER { cbBuffer=(uint)(("SHA256".Length+1)*2), BufferType=0, pvBuffer=pHash };
            pBuf = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(BCRYPT_BUFFER)));
            Marshal.StructureToPtr(buf, pBuf, false);
            var desc = new BCRYPT_BUFFER_DESC { ulVersion=0, cBuffers=1, pBuffers=pBuf };
            symKey32 = new byte[32]; int dn;
            Check(BCryptDeriveKey(hSecret, "HASH", ref desc, symKey32, 32, out dn, 0), "Derive");
        } finally {
            if (pBuf!=IntPtr.Zero) Marshal.FreeHGlobal(pBuf);
            if (pHash!=IntPtr.Zero) Marshal.FreeHGlobal(pHash);
            if (hSecret!=IntPtr.Zero) BCryptDestroySecret(hSecret);
            if (hSrv!=IntPtr.Zero) BCryptDestroyKey(hSrv);
            if (hCli!=IntPtr.Zero) BCryptDestroyKey(hCli);
            if (hAlg!=IntPtr.Zero) BCryptCloseAlgorithmProvider(hAlg, 0);
        }
    }

    private static IntPtr SetupAesGcm(byte[] key, out IntPtr hAlg) {
        Check(BCryptOpenAlgorithmProvider(out hAlg, "AES", null, 0), "OpenAES");
        byte[] mode = Encoding.Unicode.GetBytes("ChainingModeGCM\0");
        Check(BCryptSetProperty(hAlg, "ChainingMode", mode, mode.Length, 0), "SetGCM");
        IntPtr hKey;
        Check(BCryptGenerateSymmetricKey(hAlg, out hKey, IntPtr.Zero, 0, key, key.Length, 0), "GenSym");
        return hKey;
    }

    public static byte[] AesGcmEncrypt(byte[] key, byte[] nonce12, byte[] plaintext) {
        IntPtr hAlg, hKey = SetupAesGcm(key, out hAlg);
        IntPtr pNonce = Marshal.AllocHGlobal(nonce12.Length), pTag = Marshal.AllocHGlobal(16);
        try {
            Marshal.Copy(nonce12, 0, pNonce, nonce12.Length);
            var info = new BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO {
                cbSize=(uint)Marshal.SizeOf(typeof(BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO)), dwInfoVersion=1,
                pbNonce=pNonce, cbNonce=(uint)nonce12.Length, pbTag=pTag, cbTag=16 };
            byte[] cipher = new byte[plaintext.Length]; int outLen;
            Check(BCryptEncrypt(hKey, plaintext, plaintext.Length, ref info, IntPtr.Zero, 0, cipher, cipher.Length, out outLen, 0), "Enc");
            byte[] tag = new byte[16]; Marshal.Copy(pTag, tag, 0, 16);
            byte[] res = new byte[12 + outLen + 16];
            Buffer.BlockCopy(nonce12, 0, res, 0, 12);
            Buffer.BlockCopy(cipher, 0, res, 12, outLen);
            Buffer.BlockCopy(tag, 0, res, 12 + outLen, 16);
            return res;
        } finally {
            Marshal.FreeHGlobal(pNonce); Marshal.FreeHGlobal(pTag);
            BCryptDestroyKey(hKey); BCryptCloseAlgorithmProvider(hAlg, 0);
        }
    }

    public static byte[] AesGcmDecrypt(byte[] key, byte[] nonceCipherTag) {
        if (nonceCipherTag.Length < 28) throw new InvalidOperationException("Ciphertext too short.");
        int cl = nonceCipherTag.Length - 28;
        byte[] nonce = new byte[12], cipher = new byte[cl], tag = new byte[16];
        Buffer.BlockCopy(nonceCipherTag, 0, nonce, 0, 12);
        Buffer.BlockCopy(nonceCipherTag, 12, cipher, 0, cl);
        Buffer.BlockCopy(nonceCipherTag, 12 + cl, tag, 0, 16);
        IntPtr hAlg, hKey = SetupAesGcm(key, out hAlg);
        IntPtr pNonce = Marshal.AllocHGlobal(12), pTag = Marshal.AllocHGlobal(16);
        try {
            Marshal.Copy(nonce, 0, pNonce, 12); Marshal.Copy(tag, 0, pTag, 16);
            var info = new BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO {
                cbSize=(uint)Marshal.SizeOf(typeof(BCRYPT_AUTHENTICATED_CIPHER_MODE_INFO)), dwInfoVersion=1,
                pbNonce=pNonce, cbNonce=12, pbTag=pTag, cbTag=16 };
            byte[] plain = new byte[cl]; int outLen;
            Check(BCryptDecrypt(hKey, cipher, cl, ref info, IntPtr.Zero, 0, plain, cl, out outLen, 0), "Dec");
            if (outLen != cl) { var t = new byte[outLen]; Buffer.BlockCopy(plain, 0, t, 0, outLen); return t; }
            return plain;
        } finally {
            Marshal.FreeHGlobal(pNonce); Marshal.FreeHGlobal(pTag);
            BCryptDestroyKey(hKey); BCryptCloseAlgorithmProvider(hAlg, 0);
        }
    }

    public static string Md5Hex(string text) {
        using (var md5 = MD5.Create()) {
            return BitConverter.ToString(md5.ComputeHash(Encoding.UTF8.GetBytes(text))).Replace("-", "").ToLowerInvariant();
        }
    }
}
"@ -Language CSharp
}

# ===== HTTP 助手（直连、禁自动重定向、UTF8） =====
function Invoke-SpHttp {
    param([string]$Url, [string]$Method = "GET", [hashtable]$Headers = @{}, [string]$Body = $null)
    $req = [Net.HttpWebRequest]::Create($Url)
    $req.Method = $Method
    $req.AllowAutoRedirect = $false
    $req.Proxy = $null
    $req.Timeout = 25000
    $req.ReadWriteTimeout = 25000
    $req.UserAgent = "SilverPalaceClient/$GameVersion (iPhone; iOS 26.7.1; Scale/3.00)"
    $req.Accept = "*/*"
    foreach ($k in $Headers.Keys) {
        if ($k -eq "Content-Type") { $req.ContentType = $Headers[$k] } else { $req.Headers[$k] = $Headers[$k] }
    }
    if ($Method -ne "GET" -and $Body) {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Body)
        $req.ContentLength = $bytes.Length
        $s = $req.GetRequestStream(); $s.Write($bytes, 0, $bytes.Length); $s.Close()
    }
    try { $resp = $req.GetResponse() } catch [Net.WebException] {
        $resp = $_.Exception.Response
        if (-not $resp) { throw }
    }
    $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
    $txt = $sr.ReadToEnd(); $sr.Close()
    $code = [int]$resp.StatusCode
    $loc = $resp.Headers["Location"]
    $resp.Close()
    return @{ Status = $code; Body = $txt; Location = $loc }
}

# ===== 凭证准备：HAR 提取 + 手动参数覆盖 =====
if ($HarFile) {
    if (-not (Test-Path $HarFile)) { throw "HAR 文件不存在: $HarFile" }
    Write-Host "[*] 解析 HAR: $HarFile"
    $har = Get-Content $HarFile -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($e in $har.log.entries) {
        $u = $e.request.url
        if ($u -match '[?&]channel_token=([^&]+)' -and -not $ChannelToken) { $ChannelToken = $Matches[1] }
        if ($u -match '[?&]hei_token=([^&]+)') {
            $v = $Matches[1]
            if ($v.Length -gt $HeiToken.Length) { $HeiToken = $v }
        }
        if ($u -match 'gacha/redirect\?') {
            if ($u -match '[?&]role_id=([^&]+)'  -and -not $RoleId)  { $RoleId  = $Matches[1] }
            if ($u -match '[?&]user_id=([^&]+)'  -and -not $UserId)  { $UserId  = $Matches[1] }
            if ($u -match '[?&]world_id=([^&]+)' -and -not $WorldId) { $WorldId = $Matches[1] }
            if ($u -match '[?&]udid=([^&]+)'     -and -not $Udid)    { $Udid    = $Matches[1] }
        }
        if ($u -match '[?&]udid=([^&]+)' -and -not $Udid) { $Udid = $Matches[1] }
    }
}
foreach ($pair in @(@("ChannelToken",$ChannelToken), @("HeiToken",$HeiToken), @("Udid",$Udid), @("RoleId",$RoleId), @("UserId",$UserId), @("WorldId",$WorldId))) {
    if (-not $pair[1]) { throw "缺少凭证字段 $($pair[0])：请提供含 channel_token/hei_token 与 gacha/redirect 的 HAR，或用参数手动传入" }
}
Write-Host "[*] 凭证就绪 role=$RoleId world=$WorldId udid=$($Udid.Substring(0,8))..."

# ===== authorize → ticket =====
function Request-SpTicket {
    $symKey = $null; $cliPub = $null
    [SpCnCrypto]::EcdhP256DeriveSha256($SdkServerPub, [ref]$symKey, [ref]$cliPub)
    $payload = [ordered]@{ channelToken=$ChannelToken; heiToken=$HeiToken; udid=$Udid; channelName=$ChannelName } | ConvertTo-Json -Compress
    $nonce = New-Object byte[] 12
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create(); $rng.GetBytes($nonce); $rng.Dispose()
    $enc = [SpCnCrypto]::AesGcmEncrypt($symKey, $nonce, [Text.Encoding]::UTF8.GetBytes($payload))
    $headers = @{
        "Content-Type"="application/json"; "Lys-Service"="app"
        "Lys-Client-Pub"=$cliPub; "lys-request-base64encoded"="true"
        "sdk-udid"=$Udid; "sdk-appid"="silver"; "sdk-channelname"=$ChannelName
        "sdk-gameversion"=$GameVersion; "sdk-platform"=$Platform
        "Lys-TraceId"=[Guid]::NewGuid().ToString("N")
        "Lys-DcAppId"=$DcAppId
        "Lys-SessionId"=[Guid]::NewGuid().ToString("N").ToUpperInvariant()
        "Lys-PageSource"="login"
    }
    $r = Invoke-SpHttp -Url "$SdkBaseUrl/api/v3/passport/authorize" -Method "POST" -Headers $headers -Body ([Convert]::ToBase64String($enc))
    $doc = $r.Body | ConvertFrom-Json
    if ($doc.code -ne 0) { throw "authorize 失败 code=$($doc.code) msg=$($doc.message)（凭证可能已过期，请重新抓包）" }
    $respBytes = [Convert]::FromBase64String([string]$doc.data)
    $plain = [SpCnCrypto]::AesGcmDecrypt($symKey, $respBytes)
    $auth = ([Text.Encoding]::UTF8.GetString($plain)) | ConvertFrom-Json
    if (-not $auth.ticket) { throw "authorize 响应无 ticket" }
    return [string]$auth.ticket
}

# ===== redirect URL 构造（签名已对 7 组国服样本验证） =====
function New-SpRedirectUrl {
    param([string]$PoolId, [string]$Ticket)
    $tzSec = [int][TimeZoneInfo]::Local.GetUtcOffset([DateTimeOffset]::UtcNow).TotalSeconds
    $q = [ordered]@{
        inapp="1"; lang=$Lang; packtype="release"; pool_id=$PoolId; region=$Region
        role_id=$RoleId; ticket=$Ticket; timeoffset="$tzSec"
        timestamp=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds().ToString()
        udid=$Udid; user_id=$UserId; world_id=$WorldId
    }
    $parts = foreach ($k in ($q.Keys | Sort-Object)) { "$k=$([Uri]::EscapeDataString([string]$q[$k]))" }
    $formatted = $parts -join "&"
    $sign = [SpCnCrypto]::Md5Hex($formatted + $GachaSecret)
    return "$GachaOrigin/gacha/redirect?$formatted&sign=$sign"
}

# ===== 主流程：逐池抓取 =====
$allRecords = New-Object System.Collections.ArrayList
$poolSummary = @()
foreach ($pid0 in ($Pools.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
    $pname = if ($PoolNames[$pid0]) { $PoolNames[$pid0] } else { "池$pid0" }
    Write-Host ""
    Write-Host "=== [$pid0] $pname ==="
    try {
        $ticket = Request-SpTicket
        Start-Sleep -Milliseconds $DelayMs
        $rurl = New-SpRedirectUrl -PoolId $pid0 -Ticket $ticket
        $r = Invoke-SpHttp -Url $rurl
        if ($r.Status -ne 200) { throw "redirect HTTP $($r.Status) → $($r.Location)" }
        $m = [regex]::Match($r.Body, 'GACHA_ACCESS_TOKEN\s*=\s*"([^"]+)"')
        if (-not $m.Success) { throw "redirect 未返回 token" }
        $token = $m.Groups[1].Value
        Write-Host "    token: $token"

        $records = New-Object System.Collections.ArrayList
        $cursor = ""; $page = 1; $seen = @{}
        while ($page -le 500) {
            $api = "$GachaOrigin/server/index.php/gacha/get_list?page=$page&cursor=$([Uri]::EscapeDataString($cursor))&t=$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())"
            $gr = Invoke-SpHttp -Url $api -Headers @{ Authorization = "Bearer $token" }
            $gd = $gr.Body | ConvertFrom-Json
            if ($gd.code -ne 0) { throw "get_list code=$($gd.code) desc=$($gd.desc)" }
            $rows = @($gd.data.log_data)
            foreach ($row in $rows) {
                [void]$records.Add([ordered]@{
                    pool_id=$pid0
                    pool_type_name=[string]$row.pool_type_name
                    item_name=[string]$row.item_name
                    item_type_name=[string]$row.item_type_name
                    date=[string]$row.date
                    level=[int]$row.level
                })
            }
            $nxt = [string]$gd.data.next_cursor
            if (-not $nxt -or $rows.Count -eq 0 -or $seen.ContainsKey($nxt)) { break }
            $seen[$nxt] = $true; $cursor = $nxt; $page++
            Start-Sleep -Milliseconds $DelayMs
        }
        Write-Host "    记录: $($records.Count) 条（$page 页）"
        if ($pid0 -eq "4001" -and $records.Count -gt 0) { Write-Host "    [已关闭新手池补抓成功!]" -ForegroundColor Green }
        [void]$allRecords.AddRange($records)
        $poolSummary += [pscustomobject]@{ pool_id=$pid0; name=$pname; count=$records.Count; token=$token; redirect_url=$rurl }
    } catch {
        Write-Warning "[$pid0] 失败: $($_.Exception.Message)"
        $poolSummary += [pscustomobject]@{ pool_id=$pid0; name=$pname; count=-1; token=""; redirect_url="" }
    }
    Start-Sleep -Milliseconds $DelayMs
}

# ===== 导出 =====
$json = ConvertTo-Json @($allRecords) -Depth 5
$outFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
[IO.File]::WriteAllText($outFull, $json, (New-Object Text.UTF8Encoding($false)))
Write-Host ""
Write-Host "============================================"
Write-Host "总计 $($allRecords.Count) 条记录 → $OutFile"
Write-Host "上传 https://silverpalace-gacha.pages.dev/ '导入记录文件' 即可分析"
Write-Host "============================================"
$poolSummary | Format-Table pool_id, name, count -AutoSize
Write-Host "各池 token（可粘贴进网页版手动凭证，token 长效但会过期，-7399 时重抓）:"
foreach ($s in $poolSummary) { if ($s.token) { "  [$($s.pool_id)] $($s.token)" } }