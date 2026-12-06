<script setup>
import horizontalLyricsScreenshot from '../../screenshot/row_lyric.png'
import verticalLyricsScreenshot from '../../screenshot/col_lyric.png'
</script>

# 桌面歌词

桌面歌词在独立的透明窗口中显示，可悬浮在其他应用上方。从播放页可以切换开关，也可以打开「设置 → 桌面歌词 → 开启桌面歌词」。

<div class="desktop-lyric-previews">
  <figure class="doc-screenshot">
    <img :src="horizontalLyricsScreenshot" alt="横排桌面歌词" width="1066" height="382" loading="lazy" decoding="async">
    <figcaption>横排歌词</figcaption>
  </figure>
  <figure class="doc-screenshot">
    <img :src="verticalLyricsScreenshot" alt="竖排桌面歌词" width="388" height="1086" loading="lazy" decoding="async">
    <figcaption>竖排歌词</figcaption>
  </figure>
</div>

## 样式和交互

| 设置 | 用途 |
| --- | --- |
| 字号、字重、歌词字体、不透明度 | 调整文字大小、样式和可见度 |
| 已播放 / 未播放颜色、描边 | 区分播放进度，让歌词在不同背景上更清晰 |
| 已播放颜色跟随主题色 | 使用播放器的主题色高亮已播放的部分 |
| 对齐方式、双行显示、竖排显示 | 调整歌词布局 |
| 歌词切换特效、显示日语假名 | 调整换行效果和假名显示 |
| 忽略鼠标事件 | 让点击穿过歌词窗口，直接操作下方应用 |

## 常见情况

- **看不到歌词窗口**。确认开关已开启，并检查是否被全屏应用遮挡。便携版请确认程序目录中有完整的 `desktop_lyrics` 文件夹。
- **歌词不同步**。先在播放页确认歌词和时间轴，再切换歌曲重新加载。歌词来源与格式见 [歌词指南](/guide/lyrics)。
- **文字看不清**。可以开启「描边」，并选择与背景区别明显的文字颜色。
