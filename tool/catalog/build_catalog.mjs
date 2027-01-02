import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const repoRoot = path.resolve(__dirname, '..', '..');

const guideJsonPath = path.join(repoRoot, 'assets', 'catalog', 'guide_content.json');
const screenshotsDir = path.join(repoRoot, 'assets', 'catalog', 'screenshots');
const fontsDir = path.join(repoRoot, 'assets', 'fonts');
const distDir = path.join(repoRoot, 'docs', 'catalog', 'dist');

const htmlOutPath = path.join(distDir, 'MiniBusinessOS-User-Guide-AR.html');
const pdfOutPath = path.join(distDir, 'MiniBusinessOS-User-Guide-AR.pdf');

function escapeHtml(str) {
  return String(str ?? '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');
}

function readBase64(filePath) {
  if (!fs.existsSync(filePath)) {
    throw new Error(`Missing required file: ${filePath}`);
  }
  return fs.readFileSync(filePath).toString('base64');
}

function buildFontCss() {
  const faces = [
    { file: 'Cairo-Regular.ttf', weight: 400 },
    { file: 'Cairo-SemiBold.ttf', weight: 600 },
    { file: 'Cairo-Bold.ttf', weight: 700 },
    { file: 'Cairo-ExtraBold.ttf', weight: 800 },
  ];
  return faces
    .map(({ file, weight }) => {
      const b64 = readBase64(path.join(fontsDir, file));
      return `@font-face {
  font-family: 'CairoEmbed';
  src: url('data:font/ttf;base64,${b64}') format('truetype');
  font-weight: ${weight};
  font-style: normal;
  font-display: swap;
}`;
    })
    .join('\n');
}

function loadImagesMap(guide) {
  const map = new Map();
  for (const ch of guide.chapters) {
    for (const sec of ch.sections) {
      if (!map.has(sec.screenshot)) {
        const imgPath = path.join(screenshotsDir, sec.screenshot);
        map.set(sec.screenshot, `data:image/png;base64,${readBase64(imgPath)}`);
      }
    }
  }
  return map;
}

function toArabicDigits(n) {
  return String(n).replace(/\d/g, (d) => '٠١٢٣٤٥٦٧٨٩'[Number(d)]);
}

function findBrowserExecutable() {
  const candidates = [
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Google\\Chrome\\Application\\chrome.exe',
    'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe',
    'C:\\Program Files\\Microsoft\\Edge\\Application\\msedge.exe',
  ];
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  return null;
}

function buildInteractiveHtml(guide, fontCss, images) {
  const totalSections = guide.chapters.reduce((sum, ch) => sum + ch.sections.length, 0);

  const tocHtml = guide.chapters
    .map(
      (ch) => `
      <div class="toc-group" data-chapter-id="${escapeHtml(ch.id)}">
        <a href="#ch-${escapeHtml(ch.id)}" class="toc-chapter">
          <span class="toc-num">${ch.number}</span>
          <span>${escapeHtml(ch.titleAr)}</span>
        </a>
        <div class="toc-sub">
          ${ch.sections
            .map(
              (sec) => `<a href="#sec-${escapeHtml(sec.id)}" class="toc-link">${escapeHtml(sec.titleAr)}</a>`
            )
            .join('')}
        </div>
      </div>`
    )
    .join('\n');

  const chaptersHtml = guide.chapters
    .map(
      (ch) => `
      <section class="chapter" id="ch-${escapeHtml(ch.id)}" data-chapter="${escapeHtml(ch.id)}">
        <div class="chapter-header">
          <div class="chapter-meta">
            <span class="chapter-badge">الفصل ${ch.number}</span>
            <span class="audience-pill">${escapeHtml(ch.audienceAr)}</span>
          </div>
          <h2>${escapeHtml(ch.titleAr)}</h2>
          <p class="chapter-summary">${escapeHtml(ch.summaryAr)}</p>
        </div>
        <div class="sections-grid">
          ${ch.sections
            .map((sec, idx) => {
              const imgSrc = images.get(sec.screenshot);
              const isDesktop = sec.deviceFrame === 'desktop';
              const searchBlob = [
                ch.titleAr,
                ch.titleEn,
                sec.titleAr,
                sec.titleEn,
                sec.summaryAr,
                sec.summaryEn,
                ...(sec.stepsAr ?? []),
                sec.tipAr ?? '',
                ...(sec.keywords ?? []),
              ]
                .join(' ')
                .toLowerCase();

              return `
          <article class="section-card" id="sec-${escapeHtml(sec.id)}" data-search="${escapeHtml(searchBlob)}" data-chapter="${escapeHtml(ch.id)}">
            <div class="section-head">
              <div>
                <div class="section-kicker">${ch.number}.${idx + 1} · ${isDesktop ? 'واجهة كمبيوتر / تابلت' : 'واجهة موبايل'}</div>
                <h3>${escapeHtml(sec.titleAr)}</h3>
                <p class="section-summary">${escapeHtml(sec.summaryAr)}</p>
              </div>
              <span class="frame-tag ${isDesktop ? 'frame-desktop' : 'frame-mobile'}">${isDesktop ? 'Desktop' : 'Mobile'}</span>
            </div>

            <div class="preview-wrap ${isDesktop ? 'preview-desktop' : 'preview-mobile'}">
              ${
                isDesktop
                  ? `<div class="device-window">
                      <div class="window-bar">
                        <span class="win-dots"><i></i><i></i><i></i></span>
                        <span class="win-title">${escapeHtml(guide.appName)} — ${escapeHtml(sec.titleAr)}</span>
                        <span class="win-hint">اضغط للتكبير</span>
                      </div>
                      <button type="button" class="img-zoom-btn" data-src="${imgSrc}" data-caption="${escapeHtml(sec.titleAr)}" aria-label="تكبير صورة ${escapeHtml(sec.titleAr)}">
                        <img src="${imgSrc}" alt="${escapeHtml(sec.titleAr)}" loading="lazy" />
                      </button>
                    </div>`
                  : `<div class="phone-frame">
                      <div class="phone-notch"></div>
                      <button type="button" class="img-zoom-btn" data-src="${imgSrc}" data-caption="${escapeHtml(sec.titleAr)}" aria-label="تكبير صورة ${escapeHtml(sec.titleAr)}">
                        <img src="${imgSrc}" alt="${escapeHtml(sec.titleAr)}" loading="lazy" />
                      </button>
                      <div class="phone-home-bar"></div>
                    </div>`
              }
            </div>

            <div class="steps-block">
              <h4>طريقة الاستخدام خطوة بخطوة</h4>
              <ol class="steps-list">
                ${(sec.stepsAr ?? [])
                  .map(
                    (step, sIdx) => `<li><span class="step-num">${sIdx + 1}</span><span>${escapeHtml(step)}</span></li>`
                  )
                  .join('')}
              </ol>
            </div>

            ${
              sec.tipAr
                ? `<div class="tip-box">
                    <span class="tip-icon">💡</span>
                    <div><strong>نصيحة عملية:</strong> ${escapeHtml(sec.tipAr)}</div>
                  </div>`
                : ''
            }
          </article>`;
            })
            .join('\n')}
        </div>
      </section>`
    )
    .join('\n');

  const faqHtml = (guide.faq ?? [])
    .map(
      (item, idx) => `
      <details class="faq-item" data-search="${escapeHtml(`${item.questionAr} ${item.answerAr} ${item.questionEn} ${item.answerEn}`.toLowerCase())}" ${idx === 0 ? 'open' : ''}>
        <summary>
          <span>${escapeHtml(item.questionAr)}</span>
          <span class="faq-chevron">⌄</span>
        </summary>
        <div class="faq-answer">${escapeHtml(item.answerAr)}</div>
      </details>`
    )
    .join('\n');

  return `<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>${escapeHtml(guide.titleAr)} — v${escapeHtml(guide.version)}</title>
<style>
${fontCss}
:root {
  --emerald: #0A7A5A;
  --emerald-dark: #065F46;
  --emerald-soft: #E6F4EE;
  --emerald-border: #BFE3D5;
  --bg: #F6F4EF;
  --card: #FFFFFF;
  --ink: #14211D;
  --muted: #52635D;
  --line: #E5E1D8;
  --amber-bg: #FEF6E4;
  --amber-border: #F3D999;
  --amber-ink: #7A4F01;
  --shadow: 0 8px 28px rgba(20, 33, 29, 0.06);
  --radius: 18px;
}
* { box-sizing: border-box; }
html { scroll-behavior: smooth; }
body {
  margin: 0;
  font-family: 'CairoEmbed', 'Segoe UI', Tahoma, Arial, sans-serif;
  background: var(--bg);
  color: var(--ink);
  line-height: 1.65;
}
.hero {
  background: linear-gradient(135deg, #064E3B 0%, #0A7A5A 60%, #10946E 100%);
  color: #fff;
  padding: 40px 24px 36px;
}
.hero-inner {
  max-width: 1320px;
  margin: 0 auto;
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 24px;
}
.brand-row {
  display: inline-flex;
  align-items: center;
  gap: 10px;
  background: rgba(255,255,255,0.14);
  border: 1px solid rgba(255,255,255,0.22);
  padding: 6px 14px;
  border-radius: 999px;
  font-size: 13px;
  font-weight: 700;
  margin-bottom: 12px;
}
.hero h1 {
  margin: 0 0 8px;
  font-size: clamp(26px, 3.6vw, 40px);
  font-weight: 800;
  line-height: 1.25;
}
.hero p {
  margin: 0;
  max-width: 680px;
  color: rgba(255,255,255,0.9);
  font-size: 15.5px;
}
.hero-actions {
  display: flex;
  flex-wrap: wrap;
  gap: 12px;
  align-items: center;
}
.stats-row {
  display: flex;
  gap: 10px;
  flex-wrap: wrap;
}
.stat-pill {
  background: rgba(255,255,255,0.14);
  border: 1px solid rgba(255,255,255,0.22);
  border-radius: 14px;
  padding: 10px 16px;
  text-align: center;
  min-width: 96px;
}
.stat-pill strong {
  display: block;
  font-size: 20px;
  font-weight: 800;
  line-height: 1.2;
}
.stat-pill span { font-size: 12px; opacity: 0.88; }
.btn-print {
  appearance: none;
  border: none;
  cursor: pointer;
  font-family: inherit;
  font-weight: 700;
  font-size: 14px;
  background: #fff;
  color: var(--emerald-dark);
  padding: 12px 20px;
  border-radius: 12px;
  box-shadow: 0 4px 12px rgba(0,0,0,0.14);
}
.btn-print:hover { background: #ECFDF5; }

.search-bar-wrap {
  position: sticky;
  top: 0;
  z-index: 40;
  background: rgba(246, 244, 239, 0.94);
  backdrop-filter: blur(8px);
  border-bottom: 1px solid var(--line);
  padding: 12px 20px;
}
.search-bar-inner {
  max-width: 1320px;
  margin: 0 auto;
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px;
}
.search-box {
  flex: 1 1 280px;
  position: relative;
}
.search-box input {
  width: 100%;
  font-family: inherit;
  font-size: 14.5px;
  padding: 11px 16px 11px 40px;
  border-radius: 12px;
  border: 1.5px solid var(--line);
  background: #fff;
  color: var(--ink);
  outline: none;
}
.search-box input:focus {
  border-color: var(--emerald);
  box-shadow: 0 0 0 3px rgba(10,122,90,0.12);
}
.search-clear {
  position: absolute;
  left: 10px;
  top: 50%;
  transform: translateY(-50%);
  border: none;
  background: transparent;
  cursor: pointer;
  color: var(--muted);
  font-size: 18px;
  display: none;
}
.search-status {
  font-size: 13px;
  font-weight: 600;
  color: var(--muted);
}
.toc-toggle-btn {
  display: none;
  appearance: none;
  border: 1.5px solid var(--line);
  background: #fff;
  color: var(--ink);
  border-radius: 10px;
  padding: 9px 14px;
  font-family: inherit;
  font-weight: 700;
  font-size: 13px;
  cursor: pointer;
}

.layout {
  max-width: 1320px;
  margin: 0 auto;
  display: grid;
  grid-template-columns: 280px minmax(0, 1fr);
  gap: 24px;
  padding: 24px 20px 64px;
  align-items: start;
}
.sidebar {
  position: sticky;
  top: 76px;
  max-height: calc(100vh - 96px);
  overflow-y: auto;
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: var(--radius);
  padding: 14px;
  box-shadow: var(--shadow);
}
.sidebar-title {
  font-size: 13px;
  font-weight: 800;
  color: var(--emerald-dark);
  padding: 4px 8px 10px;
  border-bottom: 1px solid var(--line);
  margin-bottom: 8px;
}
.toc-group { margin-bottom: 8px; }
.toc-chapter {
  display: flex;
  align-items: center;
  gap: 8px;
  padding: 7px 8px;
  border-radius: 10px;
  color: var(--ink);
  text-decoration: none;
  font-weight: 700;
  font-size: 13px;
}
.toc-chapter:hover { background: var(--emerald-soft); color: var(--emerald-dark); }
.toc-num {
  width: 22px;
  height: 22px;
  border-radius: 7px;
  background: var(--emerald-soft);
  color: var(--emerald-dark);
  font-size: 11.5px;
  font-weight: 800;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
}
.toc-sub {
  padding-right: 28px;
  display: flex;
  flex-direction: column;
  gap: 2px;
}
.toc-link {
  color: var(--muted);
  text-decoration: none;
  font-size: 12px;
  padding: 3px 8px;
  border-radius: 8px;
}
.toc-link:hover, .toc-link.active {
  background: var(--emerald-soft);
  color: var(--emerald-dark);
  font-weight: 700;
}

.chapter { margin-bottom: 42px; scroll-margin-top: 84px; }
.chapter-header {
  margin-bottom: 18px;
  padding: 18px 22px;
  background: var(--card);
  border: 1px solid var(--line);
  border-right: 5px solid var(--emerald);
  border-radius: 16px;
}
.chapter-meta {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-bottom: 6px;
}
.chapter-badge {
  background: var(--emerald);
  color: #fff;
  font-size: 11.5px;
  font-weight: 800;
  padding: 2px 10px;
  border-radius: 999px;
}
.audience-pill {
  background: var(--emerald-soft);
  color: var(--emerald-dark);
  border: 1px solid var(--emerald-border);
  font-size: 11.5px;
  font-weight: 700;
  padding: 2px 10px;
  border-radius: 999px;
}
.chapter-header h2 {
  margin: 0 0 4px;
  font-size: 22px;
  font-weight: 800;
}
.chapter-summary {
  margin: 0;
  color: var(--muted);
  font-size: 14px;
}

.sections-grid {
  display: flex;
  flex-direction: column;
  gap: 22px;
}
.section-card {
  scroll-margin-top: 86px;
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: var(--radius);
  padding: 22px;
  box-shadow: var(--shadow);
}
.section-head {
  display: flex;
  justify-content: space-between;
  align-items: flex-start;
  gap: 12px;
  margin-bottom: 16px;
}
.section-kicker {
  font-size: 12px;
  font-weight: 700;
  color: var(--emerald);
  margin-bottom: 2px;
}
.section-head h3 {
  margin: 0 0 4px;
  font-size: 19px;
  font-weight: 800;
}
.section-summary {
  margin: 0;
  color: var(--muted);
  font-size: 14px;
}
.frame-tag {
  font-size: 11px;
  font-weight: 700;
  padding: 4px 10px;
  border-radius: 999px;
  border: 1px solid var(--line);
  color: var(--muted);
  background: var(--bg);
  flex-shrink: 0;
}
.preview-wrap {
  margin: 14px 0 18px;
  padding: 18px;
  border-radius: 16px;
  background: linear-gradient(180deg, #F0EDE5 0%, #F7F5F0 100%);
  border: 1px solid var(--line);
  display: flex;
  justify-content: center;
}
.device-window {
  width: 100%;
  max-width: 920px;
  border-radius: 12px;
  overflow: hidden;
  border: 1px solid #D3CEC2;
  background: #fff;
  box-shadow: 0 12px 30px rgba(20, 33, 29, 0.12);
}
.window-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 7px 12px;
  background: #EFECE5;
  border-bottom: 1px solid #DDD8CC;
  font-size: 11.5px;
  color: var(--muted);
  font-weight: 600;
}
.win-dots { display: inline-flex; gap: 5px; }
.win-dots i {
  width: 9px;
  height: 9px;
  border-radius: 50%;
  background: #D0C9BB;
  display: inline-block;
}
.win-dots i:nth-child(1) { background: #E57373; }
.win-dots i:nth-child(2) { background: #F5C16C; }
.win-dots i:nth-child(3) { background: #66BB8A; }
.win-hint { font-size: 11px; color: var(--emerald-dark); }

.phone-frame {
  width: 100%;
  max-width: 280px;
  background: #1A2421;
  padding: 10px 8px 12px;
  border-radius: 28px;
  box-shadow: 0 16px 34px rgba(20, 33, 29, 0.22);
}
.phone-notch {
  width: 72px;
  height: 5px;
  background: #33423D;
  border-radius: 999px;
  margin: 0 auto 8px;
}
.phone-frame .img-zoom-btn {
  border-radius: 18px;
  overflow: hidden;
}
.phone-home-bar {
  width: 84px;
  height: 4px;
  background: #475852;
  border-radius: 999px;
  margin: 8px auto 0;
}
.img-zoom-btn {
  display: block;
  width: 100%;
  padding: 0;
  border: none;
  background: #fff;
  cursor: zoom-in;
}
.img-zoom-btn img {
  display: block;
  width: 100%;
  height: auto;
}

.steps-block h4 {
  margin: 0 0 10px;
  font-size: 14.5px;
  font-weight: 800;
  color: var(--emerald-dark);
}
.steps-list {
  list-style: none;
  margin: 0;
  padding: 0;
  display: flex;
  flex-direction: column;
  gap: 8px;
}
.steps-list li {
  display: flex;
  align-items: flex-start;
  gap: 10px;
  font-size: 14px;
  line-height: 1.6;
}
.step-num {
  width: 24px;
  height: 24px;
  border-radius: 999px;
  background: var(--emerald-soft);
  color: var(--emerald-dark);
  border: 1px solid var(--emerald-border);
  font-size: 12px;
  font-weight: 800;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  margin-top: 2px;
}
.tip-box {
  margin-top: 14px;
  display: flex;
  gap: 10px;
  align-items: flex-start;
  background: var(--amber-bg);
  border: 1px solid var(--amber-border);
  color: var(--amber-ink);
  border-radius: 12px;
  padding: 11px 14px;
  font-size: 13.5px;
}
.tip-icon { font-size: 16px; line-height: 1.4; }

.faq-section { margin-top: 40px; scroll-margin-top: 84px; }
.faq-list { display: flex; flex-direction: column; gap: 10px; }
.faq-item {
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: 14px;
  overflow: hidden;
}
.faq-item summary {
  list-style: none;
  cursor: pointer;
  padding: 14px 18px;
  font-weight: 700;
  font-size: 15px;
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 10px;
}
.faq-item summary::-webkit-details-marker { display: none; }
.faq-item[open] summary { color: var(--emerald-dark); background: var(--emerald-soft); }
.faq-answer {
  padding: 14px 18px;
  color: var(--ink);
  font-size: 14px;
  border-top: 1px solid var(--line);
}

.empty-state {
  display: none;
  text-align: center;
  padding: 48px 20px;
  background: var(--card);
  border: 1px dashed var(--line);
  border-radius: var(--radius);
}
.empty-state button {
  margin-top: 12px;
  font-family: inherit;
  font-weight: 700;
  background: var(--emerald);
  color: #fff;
  border: none;
  padding: 10px 18px;
  border-radius: 10px;
  cursor: pointer;
}

.lightbox {
  display: none;
  position: fixed;
  inset: 0;
  z-index: 100;
  background: rgba(12, 20, 17, 0.9);
  padding: 20px;
  align-items: center;
  justify-content: center;
  flex-direction: column;
  gap: 12px;
}
.lightbox.open { display: flex; }
.lightbox img {
  max-width: min(96vw, 1400px);
  max-height: 84vh;
  border-radius: 12px;
  box-shadow: 0 20px 60px rgba(0,0,0,0.5);
  background: #fff;
}
.lightbox-bar {
  display: flex;
  align-items: center;
  gap: 16px;
  color: #fff;
  font-weight: 700;
  font-size: 15px;
}
.lightbox-close {
  background: rgba(255,255,255,0.16);
  color: #fff;
  border: 1px solid rgba(255,255,255,0.3);
  border-radius: 10px;
  padding: 6px 14px;
  font-family: inherit;
  font-weight: 700;
  cursor: pointer;
}
.footer {
  text-align: center;
  padding: 24px;
  color: var(--muted);
  font-size: 13px;
  border-top: 1px solid var(--line);
}
.hidden { display: none !important; }

@media (max-width: 960px) {
  .layout { grid-template-columns: 1fr; }
  .toc-toggle-btn { display: inline-flex; align-items: center; gap: 6px; }
  .sidebar {
    display: none;
    position: fixed;
    top: 66px;
    right: 12px;
    left: 12px;
    z-index: 60;
    max-height: 75vh;
  }
  .sidebar.mobile-open { display: block; }
}
@media print {
  .search-bar-wrap, .sidebar, .btn-print, .win-hint, .lightbox { display: none !important; }
  .layout { display: block; padding: 0; }
  .section-card { break-inside: avoid; box-shadow: none; margin-bottom: 16px; }
  body { background: #fff; }
}
</style>
</head>
<body>
<header class="hero">
  <div class="hero-inner">
    <div>
      <div class="brand-row">📘 ${escapeHtml(guide.appName)} · الإصدار ${escapeHtml(guide.version)} · محدّث ${escapeHtml(guide.updatedAt)}</div>
      <h1>${escapeHtml(guide.titleAr)}</h1>
      <p>${escapeHtml(guide.subtitleAr)}</p>
    </div>
    <div class="hero-actions">
      <div class="stats-row">
        <div class="stat-pill"><strong>${toArabicDigits(guide.chapters.length)}</strong><span>فصلاً</span></div>
        <div class="stat-pill"><strong>${toArabicDigits(totalSections)}</strong><span>شاشة موثّقة</span></div>
        <div class="stat-pill"><strong>${toArabicDigits((guide.faq ?? []).length)}</strong><span>سؤالاً شائعاً</span></div>
      </div>
      <button type="button" class="btn-print" onclick="window.print()">🖨️ طباعة / حفظ PDF</button>
    </div>
  </div>
</header>

<div class="search-bar-wrap">
  <div class="search-bar-inner">
    <button type="button" class="toc-toggle-btn" id="tocToggle">☰ الفهرس</button>
    <div class="search-box">
      <input id="searchInput" type="search" placeholder="ابحث في الكتالوج (مثال: بيع، وردية، مرتجع، طباعة، تصنيع، مخازن، شيك)..." aria-label="البحث في الكتالوج" />
      <button type="button" class="search-clear" id="searchClear" aria-label="مسح البحث">×</button>
    </div>
    <div class="search-status" id="searchStatus">عرض الكل (${totalSections} شاشة)</div>
  </div>
</div>

<div class="layout">
  <aside class="sidebar" id="sidebar">
    <div class="sidebar-title">فهرس المحتويات</div>
    ${tocHtml}
    <div class="toc-group">
      <a href="#faq" class="toc-chapter"><span class="toc-num">؟</span><span>الأسئلة الشائعة</span></a>
    </div>
  </aside>

  <main id="contentRoot">
    ${chaptersHtml}

    <section class="faq-section" id="faq">
      <div class="chapter-header">
        <div class="chapter-meta"><span class="chapter-badge">إجابات سريعة</span></div>
        <h2>الأسئلة الشائعة</h2>
        <p class="chapter-summary">أكثر الأسئلة التي يطرحها العملاء عند بداية العمل على التطبيق.</p>
      </div>
      <div class="faq-list">${faqHtml}</div>
    </section>

    <div class="empty-state" id="emptyState">
      <h3>لا توجد نتائج مطابقة للبحث</h3>
      <p>جرّب كلمة أبسط مثل «بيع»، «مخزون»، «مرتجع»، أو «تصنيع».</p>
      <button type="button" id="resetSearchBtn">عرض كل الصفحات</button>
    </div>
  </main>
</div>

<footer class="footer">
  ${escapeHtml(guide.appName)} — دليل الاستخدام الرسمي · الإصدار ${escapeHtml(guide.version)} · يعمل بالكامل بدون إنترنت
</footer>

<div class="lightbox" id="lightbox" role="dialog" aria-modal="true" aria-label="معاينة الصورة">
  <div class="lightbox-bar">
    <span id="lightboxCaption"></span>
    <button type="button" class="lightbox-close" id="lightboxClose">إغلاق ✕</button>
  </div>
  <img id="lightboxImg" src="" alt="" />
</div>

<script>
(() => {
  const input = document.getElementById('searchInput');
  const clearBtn = document.getElementById('searchClear');
  const resetBtn = document.getElementById('resetSearchBtn');
  const status = document.getElementById('searchStatus');
  const emptyState = document.getElementById('emptyState');
  const sidebar = document.getElementById('sidebar');
  const tocToggle = document.getElementById('tocToggle');
  const sections = Array.from(document.querySelectorAll('.section-card'));
  const chapters = Array.from(document.querySelectorAll('.chapter'));
  const faqs = Array.from(document.querySelectorAll('.faq-item'));
  const faqSection = document.getElementById('faq');

  function applyFilter() {
    const q = input.value.trim().toLowerCase();
    clearBtn.style.display = q ? 'block' : 'none';
    let secMatches = 0;
    let faqMatches = 0;

    for (const sec of sections) {
      const ok = !q || (sec.dataset.search || '').includes(q);
      sec.classList.toggle('hidden', !ok);
      if (ok) secMatches++;
    }
    for (const ch of chapters) {
      const hasVisible = ch.querySelector('.section-card:not(.hidden)');
      ch.classList.toggle('hidden', !hasVisible);
    }
    for (const f of faqs) {
      const ok = !q || (f.dataset.search || '').includes(q);
      f.classList.toggle('hidden', !ok);
      if (ok) faqMatches++;
    }
    faqSection.classList.toggle('hidden', Boolean(q) && faqMatches === 0);

    if (!q) {
      status.textContent = 'عرض الكل (' + sections.length + ' شاشة)';
      emptyState.style.display = 'none';
    } else {
      status.textContent = secMatches + ' شاشة · ' + faqMatches + ' سؤال';
      emptyState.style.display = (secMatches === 0 && faqMatches === 0) ? 'block' : 'none';
    }
  }

  input.addEventListener('input', applyFilter);
  clearBtn.addEventListener('click', () => { input.value = ''; applyFilter(); input.focus(); });
  resetBtn.addEventListener('click', () => { input.value = ''; applyFilter(); });

  tocToggle.addEventListener('click', () => sidebar.classList.toggle('mobile-open'));
  sidebar.addEventListener('click', (e) => {
    if (e.target.closest('a')) sidebar.classList.remove('mobile-open');
  });

  const lightbox = document.getElementById('lightbox');
  const lightboxImg = document.getElementById('lightboxImg');
  const lightboxCaption = document.getElementById('lightboxCaption');
  const lightboxClose = document.getElementById('lightboxClose');
  document.querySelectorAll('.img-zoom-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      lightboxImg.src = btn.dataset.src;
      lightboxImg.alt = btn.dataset.caption || '';
      lightboxCaption.textContent = btn.dataset.caption || '';
      lightbox.classList.add('open');
    });
  });
  function closeLightbox() { lightbox.classList.remove('open'); lightboxImg.src = ''; }
  lightboxClose.addEventListener('click', closeLightbox);
  lightbox.addEventListener('click', (e) => { if (e.target === lightbox) closeLightbox(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeLightbox(); });
})();
</script>
</body>
</html>`;
}

function buildPrintHtml(guide, fontCss, images) {
  const totalSections = guide.chapters.reduce((sum, ch) => sum + ch.sections.length, 0);

  const tocItems = guide.chapters
    .map(
      (ch) => `
      <div class="toc-row">
        <div class="toc-ch">
          <span class="toc-n">${ch.number}</span>
          <strong>${escapeHtml(ch.titleAr)}</strong>
          <span class="toc-aud">${escapeHtml(ch.audienceAr)}</span>
        </div>
        <div class="toc-subs">${ch.sections.map((s) => escapeHtml(s.titleAr)).join(' · ')}</div>
      </div>`
    )
    .join('\n');

  const chaptersHtml = guide.chapters
    .map(
      (ch) => `
      <div class="pdf-chapter">
        ${ch.sections
          .map((sec, idx) => {
            const imgSrc = images.get(sec.screenshot);
            const isDesktop = sec.deviceFrame === 'desktop';
            const sectionHtml = `
        <div class="pdf-sec ${isDesktop ? 'is-desktop' : 'is-mobile'}">
          <div class="pdf-sec-head">
            <span class="pdf-sec-code">${ch.number}.${idx + 1}</span>
            <div>
              <h3>${escapeHtml(sec.titleAr)}</h3>
              <p>${escapeHtml(sec.summaryAr)}</p>
            </div>
          </div>
          ${
            isDesktop
              ? `<div class="pdf-desktop-shot">
                  <div class="pdf-win-bar"><i></i><i></i><i></i><span>${escapeHtml(guide.appName)} — ${escapeHtml(sec.titleAr)}</span></div>
                  <img src="${imgSrc}" alt="${escapeHtml(sec.titleAr)}" />
                </div>
                <div class="pdf-steps">
                  <h4>الخطوات العملية:</h4>
                  <ol>${(sec.stepsAr ?? []).map((st, i) => `<li><b>${i + 1}</b><span>${escapeHtml(st)}</span></li>`).join('')}</ol>
                  ${sec.tipAr ? `<div class="pdf-tip"><strong>نصيحة:</strong> ${escapeHtml(sec.tipAr)}</div>` : ''}
                </div>`
              : `<div class="pdf-mobile-grid">
                  <div class="pdf-phone-wrap">
                    <div class="pdf-phone">
                      <img src="${imgSrc}" alt="${escapeHtml(sec.titleAr)}" />
                    </div>
                  </div>
                  <div class="pdf-steps">
                    <h4>الخطوات العملية:</h4>
                    <ol>${(sec.stepsAr ?? []).map((st, i) => `<li><b>${i + 1}</b><span>${escapeHtml(st)}</span></li>`).join('')}</ol>
                    ${sec.tipAr ? `<div class="pdf-tip"><strong>نصيحة:</strong> ${escapeHtml(sec.tipAr)}</div>` : ''}
                  </div>
                </div>`
          }
        </div>`;
            if (idx === 0) {
              return `<div class="pdf-ch-lead">
          <div class="pdf-ch-head">
            <span class="pdf-ch-num">الفصل ${ch.number}</span>
            <span class="pdf-ch-aud">${escapeHtml(ch.audienceAr)}</span>
            <h2>${escapeHtml(ch.titleAr)}</h2>
            <p>${escapeHtml(ch.summaryAr)}</p>
          </div>
          ${sectionHtml}
        </div>`;
            }
            return sectionHtml;
          })
          .join('\n')}
      </div>`
    )
    .join('\n');

  const faqHtml = (guide.faq ?? [])
    .map(
      (item, idx) => `
      <div class="pdf-faq-item">
        <div class="pdf-faq-q"><span>${idx + 1}</span>${escapeHtml(item.questionAr)}</div>
        <div class="pdf-faq-a">${escapeHtml(item.answerAr)}</div>
      </div>`
    )
    .join('\n');

  return `<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="UTF-8" />
<title>${escapeHtml(guide.titleAr)}</title>
<style>
${fontCss}
@page { size: A4; margin: 11mm 12mm; }
* { box-sizing: border-box; }
body {
  margin: 0;
  font-family: 'CairoEmbed', Tahoma, Arial, sans-serif;
  color: #14211D;
  background: #FFFFFF;
  line-height: 1.5;
  font-size: 11.5px;
}
.cover {
  height: 270mm;
  background: linear-gradient(160deg, #053B2C 0%, #0A7A5A 58%, #0E936D 100%);
  color: #FFFFFF;
  border-radius: 14px;
  padding: 26mm 18mm;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
  page-break-after: always;
}
.cover-badge {
  display: inline-block;
  border: 1px solid rgba(255,255,255,0.35);
  background: rgba(255,255,255,0.12);
  padding: 6px 16px;
  border-radius: 999px;
  font-size: 12px;
  font-weight: 700;
}
.cover h1 {
  margin: 18px 0 12px;
  font-size: 36px;
  font-weight: 800;
  line-height: 1.25;
}
.cover .sub {
  font-size: 15px;
  color: rgba(255,255,255,0.92);
  max-width: 145mm;
  line-height: 1.75;
}
.cover-grid {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 10px;
  margin-top: 24px;
}
.cover-stat {
  background: rgba(255,255,255,0.14);
  border: 1px solid rgba(255,255,255,0.22);
  border-radius: 12px;
  padding: 12px;
  text-align: center;
}
.cover-stat strong { display: block; font-size: 24px; font-weight: 800; }
.cover-stat span { font-size: 11px; opacity: 0.9; }
.cover-features {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 8px;
  margin-top: 16px;
}
.cover-feat {
  background: rgba(0,0,0,0.16);
  border-radius: 9px;
  padding: 8px 12px;
  font-size: 11.5px;
  font-weight: 600;
}
.cover-foot {
  border-top: 1px solid rgba(255,255,255,0.25);
  padding-top: 12px;
  display: flex;
  justify-content: space-between;
  font-size: 11.5px;
  opacity: 0.92;
}

.toc-page { page-break-after: always; }
.page-title {
  font-size: 20px;
  font-weight: 800;
  color: #065F46;
  border-bottom: 2px solid #0A7A5A;
  padding-bottom: 6px;
  margin: 0 0 12px;
}
.toc-row {
  padding: 7px 10px;
  border-bottom: 1px solid #E8E3D9;
  break-inside: avoid;
}
.toc-ch {
  display: flex;
  align-items: center;
  gap: 8px;
  font-size: 12.5px;
}
.toc-n {
  width: 20px;
  height: 20px;
  border-radius: 6px;
  background: #0A7A5A;
  color: #fff;
  font-weight: 800;
  font-size: 10.5px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}
.toc-aud {
  margin-right: auto;
  font-size: 10px;
  color: #065F46;
  background: #E6F4EE;
  padding: 1px 8px;
  border-radius: 999px;
  font-weight: 700;
}
.toc-subs {
  font-size: 10.5px;
  color: #52635D;
  padding-right: 28px;
  margin-top: 2px;
}

.pdf-ch-lead {
  break-inside: avoid;
  page-break-inside: avoid;
}
.pdf-ch-head {
  background: #E6F4EE;
  border: 1px solid #BFE3D5;
  border-right: 5px solid #0A7A5A;
  border-radius: 10px;
  padding: 10px 14px;
  margin: 8px 0 10px;
  break-inside: avoid;
  page-break-inside: avoid;
  break-after: avoid;
  page-break-after: avoid;
}
.pdf-ch-num {
  display: inline-block;
  background: #0A7A5A;
  color: #fff;
  font-size: 9.5px;
  font-weight: 800;
  padding: 1px 8px;
  border-radius: 999px;
  margin-left: 6px;
}
.pdf-ch-aud {
  display: inline-block;
  background: #fff;
  color: #065F46;
  border: 1px solid #BFE3D5;
  font-size: 9.5px;
  font-weight: 700;
  padding: 1px 8px;
  border-radius: 999px;
}
.pdf-ch-head h2 { margin: 4px 0 2px; font-size: 16.5px; font-weight: 800; color: #064E3B; }
.pdf-ch-head p { margin: 0; font-size: 10.8px; color: #3A544A; }

.pdf-sec {
  border: 1px solid #E2DDD2;
  border-radius: 12px;
  padding: 10px 12px;
  margin-bottom: 10px;
  background: #fff;
  break-inside: avoid;
  page-break-inside: avoid;
}
.pdf-sec-head {
  display: flex;
  gap: 8px;
  align-items: flex-start;
  margin-bottom: 8px;
}
.pdf-sec-code {
  background: #14211D;
  color: #fff;
  font-size: 10px;
  font-weight: 800;
  padding: 2px 7px;
  border-radius: 6px;
  flex-shrink: 0;
  margin-top: 2px;
}
.pdf-sec-head h3 { margin: 0 0 1px; font-size: 13.5px; font-weight: 800; }
.pdf-sec-head p { margin: 0; font-size: 10.5px; color: #52635D; }

.pdf-desktop-shot {
  border: 1px solid #CFC9BC;
  border-radius: 8px;
  overflow: hidden;
  margin-bottom: 8px;
  background: #F6F4EF;
}
.pdf-win-bar {
  background: #ECE8DE;
  border-bottom: 1px solid #DDD8CC;
  padding: 3px 8px;
  display: flex;
  align-items: center;
  gap: 4px;
  font-size: 9px;
  color: #52635D;
}
.pdf-win-bar i { width: 6px; height: 6px; border-radius: 50%; background: #C8C1B3; display: inline-block; }
.pdf-win-bar span { margin-right: 4px; font-weight: 600; }
.pdf-desktop-shot img {
  display: block;
  width: 100%;
  max-height: 92mm;
  object-fit: contain;
  background: #fff;
}

.pdf-mobile-grid {
  display: grid;
  grid-template-columns: 46mm minmax(0, 1fr);
  gap: 12px;
  align-items: start;
}
.pdf-phone {
  background: #1B2622;
  padding: 5px;
  border-radius: 14px;
}
.pdf-phone img {
  display: block;
  width: 100%;
  max-height: 88mm;
  object-fit: contain;
  border-radius: 10px;
  background: #fff;
}

.pdf-steps h4 {
  margin: 0 0 5px;
  font-size: 11px;
  font-weight: 800;
  color: #065F46;
}
.pdf-steps ol {
  margin: 0;
  padding: 0;
  list-style: none;
  display: flex;
  flex-direction: column;
  gap: 4px;
}
.pdf-steps li {
  display: flex;
  gap: 6px;
  align-items: flex-start;
  font-size: 10.6px;
  line-height: 1.48;
}
.pdf-steps li b {
  width: 16px;
  height: 16px;
  border-radius: 999px;
  background: #E6F4EE;
  color: #065F46;
  font-size: 9.5px;
  font-weight: 800;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  margin-top: 2px;
}
.pdf-tip {
  margin-top: 6px;
  background: #FEF6E4;
  border: 1px solid #F3D999;
  color: #7A4F01;
  padding: 5px 8px;
  border-radius: 7px;
  font-size: 10px;
  line-height: 1.45;
}

.pdf-faq-page { page-break-before: always; }
.pdf-faq-item {
  border: 1px solid #E5E1D8;
  border-radius: 9px;
  padding: 8px 12px;
  margin-bottom: 7px;
  break-inside: avoid;
}
.pdf-faq-q {
  display: flex;
  gap: 8px;
  align-items: center;
  font-weight: 800;
  font-size: 11.5px;
  color: #065F46;
  margin-bottom: 3px;
}
.pdf-faq-q span {
  width: 18px;
  height: 18px;
  border-radius: 6px;
  background: #E6F4EE;
  color: #065F46;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  font-size: 10px;
  flex-shrink: 0;
}
.pdf-faq-a { font-size: 10.6px; color: #24332E; line-height: 1.5; padding-right: 26px; }
</style>
</head>
<body>
  <section class="cover">
    <div>
      <div class="cover-badge">${escapeHtml(guide.appName)} · دليل العميل الرسمي</div>
      <h1>${escapeHtml(guide.titleAr)}</h1>
      <p class="sub">${escapeHtml(guide.subtitleAr)}</p>
      <div class="cover-grid">
        <div class="cover-stat"><strong>${toArabicDigits(guide.chapters.length)}</strong><span>فصلاً شاملاً</span></div>
        <div class="cover-stat"><strong>${toArabicDigits(totalSections)}</strong><span>شاشة بصورة حقيقية</span></div>
        <div class="cover-stat"><strong>${toArabicDigits((guide.faq ?? []).length)}</strong><span>سؤالاً وإجابة</span></div>
      </div>
      <div class="cover-features">
        <div class="cover-feat">✓ نقطة البيع (POS) والطباعة الحرارية وPDF</div>
        <div class="cover-feat">✓ العملاء والموردون والخزائن والشيكات</div>
        <div class="cover-feat">✓ المخزون والجرد وتعدد المخازن</div>
        <div class="cover-feat">✓ التصنيع (BOM · أوامر التشغيل · MRP)</div>
        <div class="cover-feat">✓ 7 تقارير مالية وتشغيلية وتصدير CSV/PDF</div>
        <div class="cover-feat">✓ الصلاحيات والنسخ المشفّر ولوحة المالك</div>
      </div>
    </div>
    <div class="cover-foot">
      <span>الإصدار ${escapeHtml(guide.version)}</span>
      <span>آخر تحديث: ${escapeHtml(guide.updatedAt)}</span>
    </div>
  </section>

  <section class="toc-page">
    <h1 class="page-title">فهرس المحتويات</h1>
    ${tocItems}
    <div class="toc-row">
      <div class="toc-ch">
        <span class="toc-n">؟</span>
        <strong>الأسئلة الشائعة</strong>
        <span class="toc-aud">إجابات سريعة</span>
      </div>
      <div class="toc-subs">العمل بدون إنترنت · الطباعة · التصنيع · PIN · النسخ الاحتياطي · اللغة · الباركود</div>
    </div>
  </section>

  ${chaptersHtml}

  <section class="pdf-faq-page">
    <h1 class="page-title">الأسئلة الشائعة</h1>
    ${faqHtml}
  </section>
</body>
</html>`;
}

function main() {
  if (!fs.existsSync(guideJsonPath)) {
    throw new Error(`Missing guide content: ${guideJsonPath}`);
  }
  const guide = JSON.parse(fs.readFileSync(guideJsonPath, 'utf8'));
  const fontCss = buildFontCss();
  const images = loadImagesMap(guide);

  fs.mkdirSync(distDir, { recursive: true });

  const html = buildInteractiveHtml(guide, fontCss, images);
  fs.writeFileSync(htmlOutPath, html, 'utf8');
  console.log(`Interactive HTML written: ${htmlOutPath} (${(fs.statSync(htmlOutPath).size / 1024 / 1024).toFixed(2)} MB)`);

  const browser = findBrowserExecutable();
  if (!browser) {
    throw new Error('Could not find Chrome or Edge executable for headless PDF generation.');
  }

  const tmpPrintHtml = path.join(os.tmpdir(), `mbos-catalog-print-${Date.now()}.html`);
  try {
    const printHtml = buildPrintHtml(guide, fontCss, images);
    fs.writeFileSync(tmpPrintHtml, printHtml, 'utf8');

    const fileUrl = `file:///${tmpPrintHtml.replaceAll('\\', '/')}`;
    execFileSync(
      browser,
      [
        '--headless=new',
        '--disable-gpu',
        '--no-first-run',
        '--no-default-browser-check',
        '--disable-extensions',
        `--print-to-pdf=${pdfOutPath}`,
        '--no-pdf-header-footer',
        '--print-to-pdf-no-header',
        fileUrl,
      ],
      { stdio: 'pipe', timeout: 120000 }
    );
  } finally {
    if (fs.existsSync(tmpPrintHtml)) {
      fs.unlinkSync(tmpPrintHtml);
    }
  }

  if (!fs.existsSync(pdfOutPath) || fs.statSync(pdfOutPath).size < 20000) {
    throw new Error(`PDF generation failed or output too small: ${pdfOutPath}`);
  }
  console.log(`PDF written: ${pdfOutPath} (${(fs.statSync(pdfOutPath).size / 1024 / 1024).toFixed(2)} MB)`);
}

main();
