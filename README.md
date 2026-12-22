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

- **pool_id → 卡池映射**：`1001`=固定剧目、`1002`=固定独白、`2001`=限时剧目、`3001`=限时独白
- **每个 pool_id 的 token 相互独立**，token 绑定了池范围
- **分页**：`next_cursor` 为空时结束，用 cursor 翻页
- **level 语义**（经真实记录与公开攻略校验）：`0`=3★动机、`1`=4★（限定池中为 UP）、`2`=4★（限定池中为非 UP）、`3`=5★常驻、`4`=5★限定；星级映射 `0→3★、1/2→4★、3/4→5★`。同一物品跨池 level 可能不同（如法索/尔阁在固定池为 1、限时池为 2），仅为 UP 标记差异，星级不变（法索公开确认为四星）；限定由 `level=4` 判定，角色/动机由 `item_type_name` 判定

> 由于 `sign` 由游戏客户端内嵌密钥生成（ECIES），本项目不构造 redirect URL，仅从抓包中提取 token 后请求 `get_list`。

## 目录结构

```
.
├── index.html        # 导入页：HAR 导入 / Token 输入 / 自动翻页抓取
├── analysis.html     # 分析页：分池统计 / 记录表 / JSON 导出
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
