# LCModHub

LiveContainer 手机端通用 **Mod 管理器 + Steam 创意工坊 + NexusMods (N网) / 香蕉网 / 开源直下全站工坊 + RE Engine PC→Switch/Switch 2 自动转换器**（独立 iOS `arm64` `.dylib` 模块）。

## 特性一览

- **严格宿主守护 & 零性能开销**：仅在 LiveContainer 宿主界面加载，进入任何 Guest 游戏 / 多任务子窗口 / SideStore 时瞬间退出；零方法交换（Zero Swizzling），与 `LCAnimeTheme.dylib` 和原版 LiveContainer 完美共存。
- **🎮 原生 Steam 创意工坊（Steam Workshop）接入**：
  - 自动匹配支持创意工坊的游戏（边缘世界 RimWorld、杀戮尖塔 2、暗黑地牢、消逝的光芒、杀戮尖塔 1、巫师 3、泰拉瑞亚等），无工坊的游戏自动提示；支持搜中文/英文游戏名或直接输 AppID 绑定，也可直接粘贴工坊 ID / 链接秒查。
  - **正版账号所有权校验**：走 Valve 官方 Steam3 WebSocket CM + SteamPipe CDN 协议，支持 **Steam 手机扫码 / 本机 Steam App 一键批准** 与 **账号密码 + Steam Guard 令牌**（凭证加密存于本机钥匙串）。**没有对应正版游戏账号时，Steam 服务器将拒绝下发解密密钥，无法下载。**
  - 静态内置 `libzstd` + `liblzma` + `zlib`，手机端原生解密解压 `VSZa` / `VZ` / `PK` 工坊分块并自动部署进游戏。
- **多源 Mod 工坊与类 Motrix 多线程下载**：
  - 无需 API Key 即可搜索与浏览全站 3,000+ 款游戏的 Mod 卡片与文件列表。
  - 自动匹配常见游戏（怪物猎人崛起、黑暗之魂重制版、消逝的光芒、暗黑地牢、边缘世界、杀戮尖塔 2、尼尔机械纪元、霍格沃茨之遗等），也支持为任意已装游戏自定义绑定任意 N网游戏。
  - 免费账号通过内置 `WKWebView` 登录自己的 N网账号点击「Slow Download」即可由 `WKDownloadDelegate` 自动接管并导入安装；Premium 会员可填个人 API Key 直链高速下载。
- **怪物猎人崛起（MHRise / `nxnative`）手机端 PC→Switch 转换引擎**：
  - `natives/STM/` → `natives/NSW/` 路径重映射。
  - 纯 C 无损将 PC 线性 `.tex.28` 转为 Switch Tegra Block-Linear GOB 重排 `.tex.28`（支持 BC1–BC7 / RGBA8 / Mipmap / Cubemap）。
  - 自动将多个已启用的松散 Mod 按优先级合并打包为 RE Engine `KPKA` v4.0 `.pak` 补丁写入 `Documents/mods/re_chunk_000.pak.patch_00X.pak`。
  - 诚实过滤并提示不兼容的 Windows x64 `REFramework` / `.lua` / `.dll` 脚本。
- **怪物猎人 GU（`MHGURecomp`）及全游戏通用支持**：
  - MHGU 原生 `_` 前缀瞬时开关（`Documents/data/mods/`）、Forge `.nro` 插件与金手指管理。
  - 通用游戏支持 `.zip`、已解压文件夹（适配用 DZIP/文件 App 解压的 `.rar`/`.7z`）、`.pak`、`.nro`、`.txt` 一键导入与无损开关。

## 安装方法

1. 从 [Releases](https://github.com/123huaiyy/LCModHub/releases/latest) 下载 `LCModHub.dylib`。
2. 官方 LC 3.8.18 可将 `LCModHub.dylib` 导入 `Tweaks/UIAddOns` 并开启 Add-ons。也可放在 `Tweaks/global` 并开启「向 LC 注入模块」。旧版使用原全局目录。只保留一份，在文件所在目录重签，彻底退出并重开 LC。
3. 屏幕右侧会出现可拖动吸附的液态玻璃「🧩 Mod」悬浮按钮，点击即可进入 Mod 工坊。
