# FloatVideo

<p align="center">
  <img src="assets/icon.png" width="96" height="96" alt="FloatVideo Icon" />
</p>

<p align="center">
  <strong>极致轻量的 macOS 原生悬浮视频小窗（~1 MB Universal 二进制 · 零第三方依赖）</strong><br/>
  一边用全屏 AI 客户端 / IDE 写代码，一边丝滑挂小窗看 B站、YouTube、抖音与任意自定义直播/视频站。
</p>

<p align="center">
  中文文档 | <a href="./README_EN.md">English</a>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit%20%2B%20WKWebView-F05138?logo=swift" alt="Swift Native" />
  <img src="https://img.shields.io/badge/Arch-Universal%20(arm64%20%2B%20x86__64)-4F46E5" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/License-MIT-22C55E" alt="MIT License" />
</p>

<p align="center">
  <img src="assets/demo.gif" width="820" alt="FloatVideo 演示动画：全屏悬浮、一键贴边休眠、光学大字、沉浸满屏、四角停靠与鼠标穿透" />
</p>

---

## 为什么做 FloatVideo？

传统基于 Electron 的悬浮视频壳子通常体积超过 **250 MB**，且因缺少 H.264/HEVC 专利硬解，在刷抖音或 B站 时容易触发 JS 软解飙到 50%+ CPU 与近 1 GB 内存。

**FloatVideo** 使用纯原生 **Swift + AppKit + `WKWebView`** 编写，零第三方依赖，直接调用 Apple 芯片 **VideoToolbox 硬件解码**：

| 对比维度 | 典型 Electron 封装 | **FloatVideo（原生 Swift）** |
| :--- | :--- | :--- |
| 安装包体积 | ~250 MB | **~1 MB（Universal 双架构）** |
| 硬件解码（H.264 / HEVC / HLS） | 预编译版缺失，易回退 CPU 软解 | **Apple VideoToolbox 原生硬解** |
| 隐藏后资源占用 | 后台页面常驻 | **自动暂停并休眠媒体解码（~0% CPU）** |
| 全屏悬浮 & 空间切换 | 易触发切桌面或遮挡系统弹窗 | **精准 `Layer 10` 置顶，不切空间、不挡系统音量条与输入法** |

---

## 核心特性

### 1. 跨全屏置顶，且绝不遮挡系统浮层
- **菜单栏常驻（`LSUIElement = true`）**：无 Dock 图标，点击或打字绝不触发 macOS 桌面空间（Space）跳转；
- **精准窗口层级（`Layer 10`）**：稳稳悬浮在全屏 AI 客户端、IDE、浏览器（`0–3` 层）上方，同时严格让位给 **macOS 系统音量/亮度条、通知中心、菜单栏下拉与中文输入法候选框**；
- **隐藏即休眠 + 贴边恢复小标签**：隐藏时自动暂停所有视频/音频并挂起 WebKit 媒体解码，同时在屏幕边缘停靠一个极简可上下拖拽的小标签，点一下原地秒回。

### 2. 专为小窗打磨的「4 档光学等比例字号 + 精简排版」
- **AppKit 容器光学等比例缩放**：绕过 WebKit 中文环境 9pt 最小字号畸变，提供 **紧凑 (`52%`) / 标准 (`65%`) / 大字 (`78%`) / 超大 (`92%`)** 4 档预设，每个站点独立记忆，拉大窗口时保持所选字号不变（iPad 窗口手感）；
- **自动精简小屏排版**：自动消除横向滚动条、隐藏多余侧边栏、将 B站 / YouTube 首页调整为双列大卡片，完整保留搜索框、登录入口与播放器字幕/清晰度/倍速菜单；
- **一键沉浸满屏 (`⤢`)**：B站 触发原生网页全屏（完整保留弹幕），YouTube 铺满视口（保留字幕与设置齿轮菜单），任意自定义视频/直播站自动定位主播放器铺满小窗，并支持原生 HTML5 真全屏。

### 3. 自由拖拽 + 5 个固定停靠位置 + 自定义快捷站点
- **随心拖拽**：顶栏最左侧 `⋮⋮` 把手、顶栏空白处、或 **按住 `Option` 拖动视频任意位置**（自动隐藏顶栏时也能挪）；
- **固定位置与一键复原**：右键 `⋮⋮` 把手可选 **左上 / 右上 / 左下 / 右下 / 居中** 与 **恢复默认尺寸**，双击 `⋮⋮` 顺时针切换四角；
- **自定义快捷站点**：内置 **B站 / YouTube / 抖音**，托盘菜单一键「**收藏当前网页为快捷按钮**」，轻松添加 Twitch、虎牙、斗鱼或任意视频/直播站（并支持 JSON 配置备用镜像与 iPad 原生 HLS 模式）；
- **登录持久化 & 弹窗防坑**：共享原生 `WKWebsiteDataStore`，B站 / 抖音 登录一次持久生效；自动拦截 `target="_blank"` 在当前小窗打开，静默屏蔽第三方唤端自定义协议弹窗。

---

## 快捷键速查

| 快捷键 | 作用域 | 功能说明 |
| :--- | :--- | :--- |
| **`⌥ + →`** | 全局 | 往右收起隐藏小窗（暂停静音 + 停靠贴边小标签） |
| **`⌥ + ←`** | 全局 | 往左拉回呼出小窗 |
| **`⌘ + ⇧ + H`** | 全局 | 备用隐藏 / 呼出切换 |
| **`⌘ + ⇧ + X`** | 全局 | 开启 / 关闭鼠标穿透（开启时自动降至 60% 透明度；托盘菜单随时可关） |
| **`⌥ + 鼠标拖拽`** | 小窗任意处 | 自由拖动小窗位置 |
| **`⌘ + 1 ~ 5`** | 小窗聚焦 | 停靠：左上(`1`) / 右上(`2`) / 左下(`3`) / 右下(`4`) / 居中(`5`) |
| **`⌘ + +` / `⌘ + -` / `⌘ + 0`** | 小窗聚焦 | 放大 / 缩小显示字号 / 恢复默认 `65%` |
| **`⌘ + ⇧ + 0`** | 小窗聚焦 | 恢复默认窗口尺寸（`480×300` 或 `360×640`） |
| **`⌘ + W` / `⌘ + H`** | 小窗聚焦 | 隐藏到贴边小标签（不会退出） |
| **`⌘ + R` / `⌘ + [`** | 小窗聚焦 | 刷新 / 后退 |

> 提示：如果在写英文文档时需要用 `⌥ + →/←` 按词移动光标，可在顶部菜单栏托盘中随时取消勾选「`快捷键 ⌥→ 收起 / ⌥← 拉回`」。

---

## 下载与安装

### 方式一：直接下载预编译版本（推荐）
1. 前往 [Releases](https://github.com/Alantai987/FloatVideo/releases) 下载最新的 `FloatVideo-v*-macOS-universal.zip`（同时支持 Apple Silicon 与 Intel Mac）；
2. 解压并将 `FloatVideo.app` 拖入 `/Applications`；
3. 由于个人开源项目未做 Apple 开发者公证签名，首次打开若提示「无法验证开发者 / 已损坏」，在终端执行一行命令移除隔离属性即可正常打开：
   ```bash
   xattr -cr /Applications/FloatVideo.app && open /Applications/FloatVideo.app
   ```

### 方式二：从源码一键本地编译
只需 macOS 13+ 与 Xcode Command Line Tools（`xcode-select --install`），**无需安装 Xcode 或 Node.js**：
```bash
git clone https://github.com/Alantai987/FloatVideo.git
cd FloatVideo
bash scripts/build.sh
cp -R dist/FloatVideo.app /Applications/FloatVideo.app
open /Applications/FloatVideo.app
```
> 如仅需快速编译本机 Apple Silicon 版本，可运行 `bash scripts/build.sh --arch arm64 --no-zip`。

---

## 自定义快捷站点配置（进阶）

除了在托盘菜单直接点「**自定义快捷站点 → 收藏当前网页为快捷按钮**」，也可以点「**编辑配置文件 (JSON)**」打开 `~/Library/Application Support/FloatVideo/native-settings-v2.json`，在 `customSites` 中自由配置多站点、圆点颜色、超时备用地址以及 iPad 原生硬件 HLS 模式：

```json
"customSites": [
  {
    "id": "twitch",
    "label": "Twitch",
    "shortLabel": "TW",
    "url": "https://www.twitch.tv",
    "fallbackURLs": [],
    "colorHex": "#9146FF",
    "preferIPadUA": false
  }
]
```

---

## 已知限制说明

- **YouTube 账号登录**：Google 的 `accounts.google.com` 出于安全规范（RFC 8252）禁止在第三方内嵌 WebView 中直接登录 Google 账号。YouTube 免登录即可正常搜索、看视频、开字幕与调倍速；如需看个人订阅，可在系统 Chrome 中复制视频链接后粘贴进 FloatVideo 迷你地址栏观看。
- **网络代理分流**：原生 `WKWebView` 跟随 macOS 系统代理设置，建议在你的代理客户端（如 Shadowrocket / Clash / Surge）规则模式下将国内视频站点设为直连以获得最佳流畅度。

---

## License

[MIT License](./LICENSE) © 2026 Alantai987
