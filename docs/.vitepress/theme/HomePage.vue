<script setup>
import { withBase } from 'vitepress'
import player from './player-preview.webp'
import library from '../../../screenshot/local_music_dark.png'
import lyrics from '../../../screenshot/lyric_search.png'
import statistics from '../../../screenshot/stat_hotmap_light.png'

const previews = [
  {
    title: '本地曲库',
    description: '按歌曲、艺术家、专辑或文件夹浏览，搜索曲目并创建自己的歌单。',
    image: library,
    alt: '深色模式下的曲库列表、侧栏和迷你播放条',
    link: '/guide/library.html',
  },
  {
    title: '歌词搜索',
    description: '搜索并预览在线歌词，将选中的结果保存到歌曲目录或写入音频标签。',
    image: lyrics,
    alt: '播放页的在线歌词搜索、匹配结果和歌词预览',
    link: '/guide/lyrics.html#在线歌词',
  },
  {
    title: '听歌统计',
    description: '通过收听时段、日历热力图和单曲、艺术家排行榜回顾播放记录。',
    image: statistics,
    alt: '统计页面中的日历热力图和每日听歌记录',
    link: '/guide/library.html#听歌统计',
  },
]
</script>

<template>
  <div class="home-page">
    <section class="home-hero" aria-labelledby="home-title">
      <div class="hero-copy">
        <p class="hero-platform">Windows 开源本地音乐播放器</p>
        <h1 id="home-title">ZeroBit Player</h1>
        <p class="hero-description">
          整理本地曲库，播放无损音频，边听边看逐字歌词、翻译和日语假名。
        </p>
        <div class="hero-actions">
          <a class="home-button primary" :href="withBase('/download.html')">下载 Windows 版</a>
          <a class="home-button secondary" :href="withBase('/guide/quickstart.html')">快速上手</a>
        </div>
      </div>
      <div class="hero-visual">
        <img
          class="hero-image"
          :src="player"
          alt="ZeroBit Player 播放页，左侧为专辑封面，右侧为逐字歌词、日语假名和翻译，底部显示音频频谱"
          width="1440"
          height="943"
          fetchpriority="high"
        />
      </div>
    </section>

    <section class="preview-section" aria-labelledby="preview-title">
      <h2 id="preview-title">界面预览</h2>
      <div class="preview-grid">
        <a
          v-for="preview in previews"
          :key="preview.title"
          class="preview-card"
          :href="withBase(preview.link)"
        >
          <img :src="preview.image" :alt="preview.alt" loading="lazy" decoding="async" />
          <div class="preview-copy">
            <h3>{{ preview.title }} <span aria-hidden="true">→</span></h3>
            <p>{{ preview.description }}</p>
          </div>
        </a>
      </div>
    </section>

    <nav class="guide-links" aria-label="更多功能指南">
      <a :href="withBase('/guide/player.html')">
        <h2>播放与音频 <span aria-hidden="true">→</span></h2>
        <p>切换 WASAPI 独占输出，调节十段均衡器、播放速度与 ReplayGain。</p>
      </a>
      <a :href="withBase('/guide/desktop-lyric.html')">
        <h2>桌面歌词 <span aria-hidden="true">→</span></h2>
        <p>将歌词悬浮在其他窗口上方，可选择横排或竖排，并开启鼠标穿透。</p>
      </a>
    </nav>
  </div>
</template>

<style scoped>
.home-page {
  --hero-surface-start: #edf7f8;
  --hero-surface-end: #e2eef1;
  --hero-image-edge: #28494f;
  --hero-image-shadow: rgb(14 50 58 / 22%);
  max-width: 1200px;
  margin: 0 auto;
  padding: 0 40px 72px;
}

.dark .home-page {
  --hero-surface-start: #19323a;
  --hero-surface-end: #13262d;
  --hero-image-edge: #446b73;
  --hero-image-shadow: rgb(0 0 0 / 40%);
}

.home-hero {
  padding-top: clamp(32px, 4vw, 54px);
  text-align: center;
}

.hero-platform {
  color: var(--vp-c-brand-1);
  font-size: 14px;
  font-weight: 600;
}

.hero-copy h1 {
  margin: 9px 0 12px;
  color: var(--vp-c-text-1);
  font-size: clamp(40px, 6.4vw, 82px);
  font-weight: 720;
  line-height: 1.06;
  letter-spacing: -0.055em;
}

.hero-description {
  max-width: 42em;
  margin: 0 auto;
  color: var(--vp-c-text-2);
  font-size: 16px;
  line-height: 1.7;
  text-wrap: balance;
}

.hero-actions {
  display: flex;
  flex-wrap: wrap;
  justify-content: center;
  gap: 10px;
  margin-top: 22px;
}

.home-button {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-height: 44px;
  padding: 0 17px;
  border: 1px solid transparent;
  border-radius: 9px;
  font-size: 14px;
  font-weight: 650;
}

.primary {
  background: var(--vp-button-brand-bg);
  color: var(--vp-button-brand-text);
}

.primary:hover {
  background: var(--vp-button-brand-hover-bg);
  color: var(--vp-button-brand-hover-text);
}

.secondary {
  border-color: var(--vp-c-divider);
  color: var(--vp-c-text-1);
}

.secondary:hover {
  background: var(--vp-c-bg-soft);
}

.home-button:focus-visible {
  outline: 2px solid var(--vp-c-brand-1);
  outline-offset: 4px;
}

.hero-visual {
  margin-top: 36px;
  padding: clamp(12px, 2.6vw, 32px);
  border-radius: 24px;
  background: linear-gradient(120deg, var(--hero-surface-start), var(--hero-surface-end));
}

.hero-image {
  display: block;
  width: min(100%, 880px);
  height: auto;
  margin: 0 auto;
  border: 1px solid var(--hero-image-edge);
  border-radius: 13px;
  box-shadow: 0 14px 32px var(--hero-image-shadow);
}

.preview-section {
  margin-top: 42px;
}

.preview-section > h2 {
  margin-bottom: 16px;
  font-size: 24px;
  font-weight: 700;
  line-height: 1.4;
}

.preview-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 18px;
}

.preview-card {
  overflow: hidden;
  border: 1px solid var(--vp-c-divider);
  border-radius: 16px;
  background: var(--vp-c-bg-soft);
}

.preview-card img {
  display: block;
  width: 100%;
  aspect-ratio: 1.65;
  object-fit: cover;
  object-position: top;
  border-bottom: 1px solid var(--vp-c-divider);
}

.preview-copy {
  padding: 16px 18px 18px;
}

.preview-copy h3,
.guide-links h2 {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 8px;
  color: var(--vp-c-text-1);
  font-size: 16px;
  font-weight: 700;
}

.preview-copy span,
.guide-links span {
  color: var(--vp-c-brand-1);
}

.preview-copy p,
.guide-links p {
  margin-top: 5px;
  color: var(--vp-c-text-2);
  font-size: 14px;
  line-height: 1.7;
}

.guide-links {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 18px;
  margin-top: 18px;
}

.guide-links a {
  padding: 16px 18px;
  border: 1px solid var(--vp-c-divider);
  border-radius: 12px;
}

.preview-card:hover,
.guide-links a:hover {
  border-color: var(--vp-c-brand-1);
}

.preview-card:focus-visible,
.guide-links a:focus-visible {
  outline: 2px solid var(--vp-c-brand-1);
  outline-offset: 3px;
}

@media (max-width: 959px) {
  .home-page {
    padding: 0 24px 56px;
  }
}

@media (max-width: 719px) {
  .home-page {
    padding: 0 16px 48px;
  }

  .hero-visual {
    margin-top: 26px;
    border-radius: 16px;
  }

  .hero-image {
    border-radius: 8px;
  }

  .preview-section {
    margin-top: 30px;
  }

  .preview-grid,
  .guide-links {
    grid-template-columns: minmax(0, 1fr);
    gap: 12px;
  }
}
</style>
