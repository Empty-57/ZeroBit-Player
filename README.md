
<div align="center">
  <img src="assets/app_icon.png" alt="ZeroBit Player Logo" width="128" height="128">
  <h1>ZeroBit Player</h1>
  <p><b>基于 Flutter + Rust 的 Material 3 风格多功能 Windows 本地音乐播放器</b></p>

  <div>
    <a href="https://deepwiki.com/Empty-57/ZeroBit-Player"><img src="https://deepwiki.com/badge.svg" alt="Ask DeepWiki"></a>
    <img src="https://badgen.net/github/release/Empty-57/ZeroBit-Player?icon=github" alt="Version">
    <img src="https://img.shields.io/badge/Platform-Windows-blue?logo=windows" alt="Platform">
    <img src="https://img.shields.io/badge/Flutter-3.50+-02569B?logo=flutter" alt="Flutter">
    <img src="https://img.shields.io/badge/Rust-1.92+-black?logo=rust" alt="Rust">
    <img src="https://ghdownload.spiritlhl.net/Empty-57/ZeroBit-Player?color=054d57" alt="Downloads">
    <img src="https://img.shields.io/badge/License-GPL--3.0-green" alt="License">
    <a href="https://wakatime.com/badge/user/7dfa2142-9f15-461d-ba44-2a9e14966a3b/project/e540bf5c-e190-4823-b0bd-02e367cbfa2b"><img src="https://wakatime.com/badge/user/7dfa2142-9f15-461d-ba44-2a9e14966a3b/project/e540bf5c-e190-4823-b0bd-02e367cbfa2b.svg" alt="wakatime"></a>
    <a href="https://linux.do"><img src="https://img.shields.io/badge/LINUX_DO-社区-2244aa" alt="LINUX DO"></a>
  </div>

  <br>

  <p>
    <a href="https://github.com/Empty-57/ZeroBit-Player/releases/latest"><b>[ 立即下载最新版 ]</b></a> •
    <a href="https://empty-57.github.io/ZeroBit-Player/"><b>[ 官方文档 ]</b></a> •
    <a href="https://qm.qq.com/q/vfKdauUU12"><b>[ QQ 交流群 ]</b></a>
  </p>

  <p><sub>
    <a href="#核心特性">核心特性</a> •
    <a href="#支持的格式">支持格式</a> •
    <a href="#进阶歌词与封面指南">歌词指南</a> •
    <a href="#开发与构建指南">开发与构建</a> •
    <a href="#常见问题排查">常见问题</a> •
    <a href="#软件界面一览">界面预览</a>
  </sub></p>
</div>

---

<div align="center">
  <img src="screenshot/local_music_light.png" alt="主界面预览" width="85%">
</div>

## 核心特性

### 音频内核与播放体验
- **专业级音频引擎**：基于 `BASS` 音频内核，低延迟、高保真解码播放。
- **WASAPI 独占输出**：支持选择输出设备与硬件独占通道输出，跳过系统混音。
- **音频控制与过渡**：内置十段均衡器（80 Hz–16 kHz）、播放速度调节（0.5×–2×）、ReplayGain 音量平衡、音量平滑过渡、无缝播放（跳过首尾静音）、交叉渐入渐出（200–5000 ms）及实时频谱可视化。
- **Windows 系统集成**：支持系统媒体传输控件（SMTC）、任务栏缩略图工具栏控制、应用内/全局自定义快捷键与后台托盘运行。

### 完善的歌词系统
- **多格式解析支持**：原生支持 `QRC`、`KRC`、`YRC` 加密格式，以及标准逐行、逐字与增强型 `LRC`。
- **假名分析与注音支持**：支持日语假名标注识别与自动注音（需 Windows 日语语言包）、罗马音、原文与翻译同屏平滑滚动。
- **独立悬浮桌面歌词**：基于独立进程实现的透明轻量级悬浮桌面歌词，支持横竖排切换、描边与鼠标穿透。
- **在线检索与内嵌读写**：支持 QQ 音乐 / 网易云音乐 / 酷狗音乐在线检索歌词，可一键写入内嵌标签或保存至本地目录，并支持调整歌词时间轴偏移。

### 现代 Material 3 美学
- **动态色彩（Material You）**：自动提取当前曲目专辑封面主色，动态调整全局主题色。
- **流畅视觉动效**：流体 Mesh 渐变背景、3D 封面倾斜动效、歌词行模糊与弹性滚动。
- **自由定制**：支持深色 / 浅色模式、自定义字体、背景图片 / 透明背景与模糊不透明度调节。

### 本地曲库与数据统计
- **智能排序与多视图浏览**：
  - 歌曲列表支持中文**全拼 + 二级排序**（支持多音字、繁体字与同音防混排），可切换列表 / 表格视图。
  - **专辑 / 艺术家页**支持按「名称 / 歌曲数量 / 总时长」排序、升/降序，以及按名称排序时在「首字母分组」与「平铺显示」间切换。
  - **文件夹页**支持平铺与树形双视图浏览。
- **元数据读写**：基于 Rust `Lofty` 无阻塞解析与编辑 ID3v1/ID3v2、Vorbis、APE 等标签和封面。
- **听歌数据统计**：内置本地听歌日历热力图、按日 / 按周收听时段分析、单曲与艺术家排行榜。

---

## 支持的格式

### 1. 支持的音频格式
> `aac`、`ape`、`aiff`、`aif`、`flac`、`mp3`、`mp4`（`m4a`、`m4b`、`m4p`、`m4v`）、`mpc`、`opus`、`ogg`、`oga`、`spx`、`wav`、`wv`、`dff`、`dsf`

### 2. 支持的歌词格式
> `qrc`、`krc`、`yrc`、标准逐行 `lrc`、逐字 `lrc`、增强型 `lrc`

### 3. 音频元数据（Metadata）读写支持

| 音频格式 | 元数据标签标准 |
| :--- | :--- |
| **AAC (ADTS)** | `ID3v2`, `ID3v1` |
| **APE** | `APE`, `ID3v2`*, `ID3v1` |
| **AIFF** | `ID3v2`, `Text Chunks` |
| **FLAC** | `Vorbis Comments`, `ID3v2`* |
| **MP3** | `ID3v2`, `ID3v1`, `APE` |
| **MP4 / M4A** | `iTunes-style ilst` |
| **MPC** | `APE`, `ID3v2`*, `ID3v1`* |
| **Opus / Ogg / Speex** | `Vorbis Comments` |
| **WAV** | `ID3v2`, `RIFF INFO` |
| **WavPack** | `APE`, `ID3v1` |

> \* 由于缺乏官方支持，该标签只能被**读取**，无法被修改。

---

## 进阶歌词与封面指南

### 歌词检索与优先级机制
1. **本地外部歌词**：优先匹配歌曲同目录下的同名文件，格式优先级为 `.qrc` > `.krc` > `.yrc` > `.lrc`。
2. **音频内嵌歌词**：同目录下无独立歌词文件时，自动解析音频内嵌标签。
3. **网络精准检索**：均未命中或需要更换歌词时，可在播放页通过「网络歌词」按歌名/艺术家搜索，并支持「写入内嵌」或「保存到本地目录」。

> 默认优先级可在「设置 → 常规 → 首选歌词来源」中调整。

### 复杂 LRC 多行注音解析规则
- **三行同时间戳**：第一行为注音，第二行为原文，第三行为翻译：
  ```lrc
  [00:24.212]qi yo to ma ga sa xi ta n da    -> 自动作为注音
  [00:24.212]ちょっと魔がさしたんだ          -> 自动作为原文
  [00:24.212]我是有点鬼迷心窍了              -> 自动作为翻译
  ```
- **单行复合歌词**：通过 ` / ` 自动切分为原文与译文：
  ```lrc
  [00:24.21]ちょっと魔がさしたんだ / 我是有点鬼迷心窍了  -> 前半为原文，后半为译文
  ```
> **搭配 LDDC 建议**：若使用 [LDDC](https://github.com/chenmozhijin/LDDC) 匹配歌词，建议在顺序设置中勾选 `罗马音 → 原文 → 译文`，以获得最佳兼容效果。

---

## 开发与构建指南

更多架构与构建细节请参阅官方文档：[架构说明](https://empty-57.github.io/ZeroBit-Player/dev/) · [构建指南](https://empty-57.github.io/ZeroBit-Player/dev/build)。

### 环境要求
- **操作系统**：Windows 10 / 11（x64）
- **Flutter SDK**：3.50+（随附 Dart 3.14+）
- **Rust Toolchain**：stable 1.92+
- **Visual Studio**：需安装「使用 C++ 的桌面开发」、Windows SDK 与 CMake 工具
- **FRB Codegen**（仅修改 Rust 暴露 API 时需要）：`flutter_rust_bridge_codegen` 2.11.1

### 1. 克隆与安装依赖
```powershell
git clone https://github.com/Empty-57/ZeroBit-Player.git
cd ZeroBit-Player
flutter pub get
```

### 2. 运行与编译
```powershell
# 启动开发调试
flutter run -d windows

# 构建 Release 版本
flutter build windows --release
```

### 3. 配置原生依赖库（重要）

> [!IMPORTANT]
> 运行或打包前，请在构建产物目录（如 `build/windows/x64/runner/Debug/` 或 `Release/`）下放入以下原生文件：
> 1. 新建 `BASSDLL/` 目录，放入以下 **[BASS](https://www.un4seen.com/) 64 位动态链接库**：
>    `bass.dll`、`bass_fx.dll`、`basswasapi.dll`、`bassflac.dll`、`bassalac.dll`、`bassape.dll`、`bassdsd.dll`、`bassmidi.dll`、`bassopus.dll`、`basswebm.dll`、`basswv.dll`
> 2. 新建 `desktop_lyrics/` 目录，放入编译好的 [Zerobit Player Desktop Lyrics](https://github.com/Empty-57/zerobit_player_desktop_lyrics) 产物以启用悬浮桌面歌词。

### 4. 修改 Rust API 时重新生成绑定
```powershell
cargo install flutter_rust_bridge_codegen --version 2.11.1 --locked
flutter_rust_bridge_codegen generate
flutter pub get
```

### 5. 本地预览官方文档（VitePress）
```powershell
pnpm install
pnpm docs:dev    # 本地预览
pnpm docs:build  # 构建静态站点
```

---

## 常见问题排查

> [!WARNING]
> **软件发生严重异常或配置损坏时如何重置？**
> - 软件配置文件位于：`C:\Users\<你的用户名>\Documents\zerobit_config`
> - 日志文件位于：`C:\Users\<你的用户名>\Documents\zerobit_logs`
> - 如遇启动闪退或严重配置异常，请先完全退出软件，备份后删除 `zerobit_config` 中的 `.hive` 与 `.lock` 文件，再重新启动即可恢复默认设置。

更多使用问题请查阅 [常见问题文档](https://empty-57.github.io/ZeroBit-Player/guide/faq)。

---

## 软件界面一览

### 播放页面与桌面歌词
<div align="center">
  <img src="screenshot/play_page.png" width="48%" alt="play_page">
  <img src="screenshot/play_page2.png" width="48%" alt="play_page2">
</div>

<div align="center">
  <img src="screenshot/row_lyric.png" alt="row_lyric">
  <img src="screenshot/col_lyric.png" width="48%" alt="col_lyric">
  <p><sub>桌面歌词（横排 / 竖排）</sub></p>
</div>

<details>
<summary><b>点击展开：浅色模式预览</b></summary>
<br>

<div align="center">
  <img src="screenshot/local_music_light.png" width="48%" alt="local_music_light">
  <img src="screenshot/artist_light.png" width="48%" alt="artist_light">
  <img src="screenshot/album_light.png" width="48%" alt="album_light">
  <img src="screenshot/stat_rank_light.png" width="48%" alt="stat_rank_light">
  <img src="screenshot/stat_chart_light.png" width="48%" alt="stat_chart_light">
  <img src="screenshot/stat_hotmap_light.png" width="48%" alt="stat_hotmap_light">
</div>
</details>

<details>
<summary><b>点击展开：深色模式预览</b></summary>
<br>

<div align="center">
  <img src="screenshot/local_music_dark.png" width="48%" alt="local_music_dark">
  <img src="screenshot/artist_dark.png" width="48%" alt="artist_dark">
  <img src="screenshot/album_dark.png" width="48%" alt="album_dark">
  <img src="screenshot/set_dark.png" width="48%" alt="set_dark">
</div>
</details>

---

## 鸣谢与致敬

项目在开发过程中深受以下优秀开源项目的启发与支持：
- [coriander_player](https://github.com/Ferry-200/coriander_player) & [Pure-music](https://github.com/qingyueyin/Pure-music) — UI 界面设计参考
- [BASS](https://www.un4seen.com/) — 底层音频内核
- [Lofty](https://crates.io/crates/lofty) — Rust 音频标签读写库

---

## 贡献与赞助

欢迎提交 [Issue](https://github.com/Empty-57/ZeroBit-Player/issues) 反馈 Bug，或直接发起 [Pull Request](https://github.com/Empty-57/ZeroBit-Player/pulls) 参与贡献！

提交前请阅读 [贡献指南](.github/CONTRIBUTING.md)，了解 [Issue 提交规范](.github/CONTRIBUTING.md#issue-提交规范) 和 [PR 提交规范](.github/CONTRIBUTING.md#pr-提交规范)，并遵守 [贡献者行为公约](.github/CODE_OF_CONDUCT.md)。

如果你认可这个项目并希望它变得更好，欢迎请作者喝杯咖啡：

<div align="center">
  <a href="https://ifdian.net/a/emp57"><b>[ 前往爱发电赞助 ]</b></a>
  <br><br>
  <img src="screenshot/funding_code.png" alt="赞赏码" width="80%">
</div>
