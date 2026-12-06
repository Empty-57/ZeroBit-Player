<script setup>
import libraryScreenshot from '../../screenshot/local_music_light.png'
</script>

# 快速上手

从 [下载页](/download) 安装或解压 ZeroBit Player，然后添加存放音乐的文件夹。

## 1. 添加音乐文件夹

1. 打开「设置 → 常规」，在「歌曲文件夹」一栏点击「管理」。
2. 点击「添加」，选择存放歌曲的目录，再点击「确定」。
3. 等待扫描结束。曲库会同时查找所选目录下的子文件夹。

::: info 音乐文件保存在原目录
导入只建立曲库索引。设置、索引等应用数据保存在 Windows「文档」下的 `zerobit_config`，以后移除曲库目录也会保留原音乐文件。
:::

## 2. 开始播放

打开侧栏的「音乐」，点击一首歌播放。也可从「艺术家」「专辑」「文件夹」或「歌单」找到曲目。点击底部迷你播放条进入播放页，查看封面、进度、歌词和音频控制。

<figure class="doc-screenshot">
  <img :src="libraryScreenshot" alt="浅色模式的音乐列表，左侧是功能导航，底部是迷你播放条" width="2074" height="1351" loading="lazy" decoding="async">
  <figcaption>从左侧浏览曲库，点击底部迷你播放条打开播放页。</figcaption>
</figure>

默认按 `Space` 播放或暂停，按 `←` 或 `→` 切歌，按 `F1` 切换全屏。可在 [快捷键](/guide/hotkeys) 中查看其余按键。

## 3. 显示歌词

已有歌词文件时，把它与歌曲放在同一目录并使用相同的文件名，例如 `歌曲.flac` 配 `歌曲.lrc`。也可以在播放页打开「网络歌词」，手动搜索和选择结果。自动加载和保存行为可在 [歌词指南](/guide/lyrics) 中查看。

## 追加音乐

把新歌曲放入已经添加的文件夹。可以重启播放器，也可以打开「歌曲文件夹 → 管理」并点击「确定」，手动刷新曲库。
