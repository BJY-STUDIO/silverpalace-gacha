# 白银之城抽卡记录分析 · Silver Palace Gacha Analyzer

> ⚠️ **仅供交流学习使用** · For communication and study purposes only
>
> 本项目为个人研究性质的学习项目，通过抓包分析游戏抽卡记录接口，展示抽卡数据并提供分析界面。**不包含任何游戏数据镜像，不存储、不分发、不篡改游戏内容**。请于学习后自行删除相关数据，遵守游戏服务条款。

---

## 项目简介

《白银之城》(Silver Palace) 抽卡记录分析工具。参考鸣潮抽卡分析器的结构设计，从游戏官方抽卡记录页提取数据，提供按卡池分组的统计分析与记录导出。

## 在线部署

- **Cloudflare Pages**: https://silverpalace-gacha.pages.dev/
- **GitHub**: https://github.com/BJY-STUDIO/silverpalace-gacha

## 功能

- 导入 HAR 抓包文件自动提取各卡池 Bearer Token，并**在线跟随 next_cursor 补全全部页**；token 失效时回退 HAR 已抓页并提示不完整
- 页级去重：保留同一秒内重复物品等多条合法记录，不误删
- 手动粘贴 Bearer Token 或 redirect URL
- 通过 Token 自动翻页拉取各卡池完整记录（cursor 分页）
- 按卡池分标签展示统计：总抽数、5★/4★/限定分布、物品类型、高频物品 TOP、全部记录表（默认折叠）
- 概率模型面板：官方基础/综合概率、递增起点与曲线步长变化、封顶与硬保底、复位规则、概率递增曲线（SVG）、当前垫抽进度与实测 5★ 间隔对照理论期望
- 概率模型口径：递增为**二次曲线**（增幅逐次加大；与公示限定综合概率 1.4%/1.5% 及常驻 1.8% 互验，线性假设被拒绝）；限定池获限定 5★ 复位、常驻池获 5★ 复位。官方"全 5★ 综合"1.63%/1.75% 仅在"任意 5★ 重置轮次"口径下自洽（二次拟合≈1.62%/1.73%），与公示复位文本不自洽，页面以公示复位规则为准
- 垫抽/5★ 间隔按接口真实时序统计：接口页序与同秒批次内均为倒序，反转即真实抽序；以"10 抽保底 4★"规则校验（反序最大低星连断 8≤9，日期排序会出现 11/14 连断而违规）
- 规则来源：官方《工作室信笺》概率递增规则公示（2026-12-19）及游民星空/网易等报道；限定池歪卡（常驻 5★）不清保底计数
- 导出 JSON（按 pool_id 分组，与官方字段同格式），可重新上传读取
- 深浅主题切换，localStorage 持久化
- 零依赖，纯 HTML/CSS/JS 单文件，双击即用（Cloudflare 部署后自动代理）

## 接口分析（仅供学习）

游戏官方抽卡记录页（`/gacha/redirect`）的鉴权链路：

```
游戏客户端 → passport/authorize (ECIES 加密) → 生成 ticket + sign
         → /gacha/redirect?pool_id=XXXX&ticket=...&sign=...
              → 返回 HTML，内嵌 window.GACHA_ACCESS_TOKEN
         → /server/index.php/gacha/get_list?page=N&cursor=...
              → 返回 JSON：该 pool_id 对应的抽卡记录（每页 5 条）
```

- **pool_id → 卡池映射**：`1001`=固定剧目、`1002`=固定独白、`2001`=限时剧目、`3001`=限时独白、`4001`=首演剧目（新手池，抽满 50 抽后入口关闭，服务端记录仍保留 6 个月，可用 `tools/fetch_cn.ps1` 补抓）
- **每个 pool_id 的 token 相互独立**，token 绑定了池范围
- **分页**：`next_cursor` 为空时结束，用 cursor 翻页
- **level 语义**（经真实记录与公开攻略校验）：`0`=3★动机、`1`=4★（限定池中为 UP）、`2`=4★（限定池中为非 UP）、`3`=5★常驻、`4`=5★限定；星级映射 `0→3★、1/2→4★、3/4→5★`。同一物品跨池 level 可能不同（如法索/尔阁在固定池为 1、限时池为 2），仅为 UP 标记差异，星级不变（法索公开确认为四星）；限定由 `level=4` 判定，角色/动机由 `item_type_name` 判定

> 原说明"sign 由客户端内嵌密钥生成（ECIES），本项目不构造 redirect URL"已更新：经抓包分析，authorize 与 redirect 的加密/签名机制可在外部复现，因此可免开游戏抓取全部卡池（含已关闭的 4001）。**下文仅阐述原理，不公开任何公钥/签名密钥常量，也不包含任何个人账号信息**；运行所需常量请自行从抓包分析获取。

## 抓包与外部抓取原理（含已关闭首演剧目 4001）

> 仅供学习。仅请求**本人账号**记录，数据全部留在本地。

### 鉴权链路（三步）

```
1. passport/authorize  → 一次性 ticket（与卡池无关）
2. /gacha/redirect     → 池专属 GACHA_ACCESS_TOKEN
3. /gacha/get_list     → 该池抽卡记录（cursor 翻页）
```

**第一步 authorize（换 ticket）**
- 客户端生成临时 P-256 密钥对，与 SDK 服务器的静态公钥做 ECDH 协商，再 SHA256 派生对称密钥；
- 请求体是 AES-256-GCM 加密的 JSON，仅含 `channelToken / heiToken / udid / channelName` 四个字段（无 pool_id/role_id/timestamp），密文格式 `nonce(12)‖密文‖tag(16)`，整体 base64 后发送，配 `lys-request-base64encoded: true`、`Lys-Client-Pub`（客户端公钥）等头；
- 响应用同一对称密钥解密，得到一次性 ticket。每池 redirect 前各申请一张即可。

**第二步 redirect（换池 token）**
- 12 个参数（inapp/lang/packtype/pool_id/region/role_id/ticket/timeoffset/timestamp/udid/user_id/world_id）按键名字典序以 `k=urlEncode(v)` 用 `&` 拼接，尾接签名密钥后取 MD5 得 `sign`；
- GET `/gacha/redirect?...&sign=...`，返回 HTML 内嵌 `window.GACHA_ACCESS_TOKEN`。sign 覆盖 pool_id，故改池必须重算签名。

**第三步 get_list（取记录）**
- `Authorization: Bearer <token>`，`?page=N&cursor=...&t=毫秒`；`next_cursor` 为空即止，每页 5 条。token 绑定池范围，只返回该池记录。

### 凭证来源（免装 PC 客户端）

- **iOS HAR 抓包**：`queryversionres` / `server_info` 的 URL 明文携带 `channel_token`、`hei_token`；`gacha/redirect` URL 携带 `role_id / user_id / world_id / udid`。实测凭证可维持数天有效。
- **PC 客户端**：HeSDK 登录缓存经 Windows DPAPI 保护，解密后得同组凭证（参考社区工具的直连方案）。

### 4001 首演剧目

与其他池完全同流程，无特殊接口；抽满 50 抽后游戏内入口关闭，但服务端记录保留 6 个月，可正常补抓。

### 补抓脚本 `tools/fetch_cn.ps1`

国服 iOS HAR 版抓取脚本（Windows PowerShell 5.1+，CNG 加密）。自动从 HAR 提取凭证，抓取全 5 池，输出可直接上传本工具的 JSON + 各池 token/redirect URL。

**脚本不内置任何密钥**：SDK 服务器公钥与签名密钥须以 `-SdkServerPub` / `-GachaSecret` 参数（或环境变量 `SPT_SDK_PUB` / `SPT_GACHA_SECRET`）自行传入，常量请从本人抓包分析获取，本项目不分发。

```powershell
.\tools\fetch_cn.ps1 -HarFile "D:\path\Stream.har" -OutFile ".\gacha_export.json" `
    -SdkServerPub "<自行分析获取>" -GachaSecret "<自行分析获取>"
# 可选：-Pools "4001" 只抓首演；-DelayMs 调整节流
```

凭证过期时（authorize 报错）：开抓包工具启动一次游戏，抓任意含 `channel_token`/`hei_token` 的请求即可，无需进抽卡页。

## 目录结构

```
.
├── index.html        # 导入页：HAR 导入 / Token 输入 / 自动翻页抓取
├── analysis.html     # 分析页：分池统计 / 记录表 / JSON 导出 / 概率模型
├── tools/
│   └── fetch_cn.ps1  # 国服 iOS HAR 版抓取脚本（含已关闭 4001；密钥需自行传入）
├── _worker.js       # Cloudflare Pages Worker：代理 /api/* 到游戏接口并加 CORS 头
├── README.md        # 本文档
└── .gitignore       # 白名单式忽略：HAR/TXT 等抓包与笔记文件不入库
```

> 界面标题 Logo 为内联 SVG；`logo.svg`、HAR 抓包等文件仅留在本地，不纳入版本管理。

## 本地开发

直接双击 `index.html` 即可使用界面（浏览器 fetch 受 CORS 限制，仅 JSON 导入导出可用）。

完整翻页抓取功能需部署到 Cloudflare Pages（Worker 自动代理），或使用：

```bash
npx wrangler pages dev . --proxy-port 8788
```

## 部署到 Cloudflare Pages

1. 将 `index.html`、`analysis.html`、`_worker.js` 上传到仓库
2. Cloudflare Pages 新建项目，构建设置为「无构建命令」「输出目录 `/`」
3. Worker 文件名必须为 `_worker.js`（Cloudflare Pages 固定约定）
4. 部署完成后访问 `https://<your-project>.pages.dev`
5. 静态资源必须由 `env.ASSETS.fetch(request)` 返回；用全局 `fetch(request)` 回源会使 Worker 自循环，报 Error 1019（503）

## 数据格式

导出 JSON 按 pool_id 分组：

```json
{
  "1001": [
    { "pool_id": "1001", "pool_type_name": "固定剧目", "item_name": "尔阁",
      "item_type_name": "角色", "date": "2026-12-17 09:38:09", "level": 1 }
  ],
  "2001": [ ... ]
}
```

`index.html` 导入时同时兼容：扁平数组、`{log_data:[]}`、`{data:{log_data:[]}}`、按 pool_id 分组四种格式。

## 免责声明

- 本项目仅供技术交流与学习，**请勿用于任何商业用途**
- 数据由用户自行抓取导入；仅在用户提供凭证后请求本人账号的记录接口，凭证与记录不上传、不存储到作者服务器
- 请遵守游戏服务条款与当地法律法规，使用风险自负
- 本项目与游戏官方无任何关联
