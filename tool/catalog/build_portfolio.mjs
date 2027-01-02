import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const repoRoot = path.resolve(__dirname, '..', '..');

const contentPath = path.join(repoRoot, 'docs', 'portfolio', 'portfolio_content.json');
const screenshotsDir = path.join(repoRoot, 'assets', 'catalog', 'screenshots');
const fontsDir = path.join(repoRoot, 'assets', 'fonts');
const distDir = path.join(repoRoot, 'docs', 'portfolio', 'dist');

const htmlOutPath = path.join(distDir, 'MiniBusinessOS-Portfolio-AR.html');
const pdfOutPath = path.join(distDir, 'MiniBusinessOS-Portfolio-AR.pdf');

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

function loadImagesMap(data) {
  const map = new Map();
  const load = (file) => {
    if (!map.has(file)) {
      map.set(file, `data:image/png;base64,${readBase64(path.join(screenshotsDir, file))}`);
    }
  };
  load('02_home_desktop.png');
  load('03_home_mobile.png');
  for (const s of data.showcases ?? []) {
    for (const shot of s.screenshots ?? []) {
      load(shot.file);
    }
  }
  return map;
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

function cleanWhatsAppDigits(raw) {
  return String(raw ?? '').replace(/[^\d]/g, '');
}

function hasAnyContact(contact = {}) {
  return Boolean(
    contact.companyOrOwnerName?.trim() ||
      contact.phone?.trim() ||
      contact.whatsappNumber?.trim() ||
      contact.email?.trim() ||
      contact.website?.trim()
  );
}

function buildContactChipsHtml(contact = {}, { forPrint = false } = {}) {
  const chips = [];
  if (contact.companyOrOwnerName?.trim()) {
    chips.push(`<span class="contact-chip">🏢 ${escapeHtml(contact.companyOrOwnerName.trim())}</span>`);
  }
  if (contact.phone?.trim()) {
    const val = escapeHtml(contact.phone.trim());
    chips.push(
      forPrint
        ? `<span class="contact-chip" dir="ltr">📞 ${val}</span>`
        : `<a class="contact-chip" href="tel:${escapeHtml(contact.phone.trim())}" dir="ltr">📞 ${val}</a>`
    );
  }
  if (contact.whatsappNumber?.trim()) {
    const digits = cleanWhatsAppDigits(contact.whatsappNumber);
    const val = escapeHtml(contact.whatsappNumber.trim());
    chips.push(
      forPrint || !digits
        ? `<span class="contact-chip contact-wa" dir="ltr">💬 WhatsApp: ${val}</span>`
        : `<a class="contact-chip contact-wa" href="https://wa.me/${digits}?text=${encodeURIComponent('مرحباً، أرغب في تجربة وعرض عملي لتطبيق Mini Business OS')}" target="_blank" rel="noopener">💬 تواصل واتساب مباشر (${val})</a>`
    );
  }
  if (contact.email?.trim()) {
    const val = escapeHtml(contact.email.trim());
    chips.push(
      forPrint
        ? `<span class="contact-chip" dir="ltr">✉️ ${val}</span>`
        : `<a class="contact-chip" href="mailto:${val}" dir="ltr">✉️ ${val}</a>`
    );
  }
  if (contact.website?.trim()) {
    const raw = contact.website.trim();
    const href = /^https?:\/\//i.test(raw) ? raw : `https://${raw}`;
    chips.push(
      forPrint
        ? `<span class="contact-chip" dir="ltr">🌐 ${escapeHtml(raw)}</span>`
        : `<a class="contact-chip" href="${escapeHtml(href)}" target="_blank" rel="noopener" dir="ltr">🌐 ${escapeHtml(raw)}</a>`
    );
  }
  return chips.join('\n');
}

function buildInteractiveHtml(data, fontCss, images) {
  const { brand, contact, painPoints, industries, showcases, comparisonRows, trustPillars, onboardingSteps } = data;
  const waDigits = cleanWhatsAppDigits(contact?.whatsappNumber);

  const heroMetricsHtml = (brand.heroMetrics ?? [])
    .map(
      (m) => `
      <div class="hero-metric">
        <strong>${escapeHtml(m.value)}</strong>
        <span>${escapeHtml(m.label)}</span>
      </div>`
    )
    .join('\n');

  const painHtml = (painPoints ?? [])
    .map(
      (p) => `
      <article class="pain-card">
        <div class="pain-icon">${escapeHtml(p.icon)}</div>
        <div class="pain-problem">${escapeHtml(p.problem)}</div>
        <div class="pain-arrow">✓ الحل في Mini Business OS</div>
        <p class="pain-solution">${escapeHtml(p.solution)}</p>
      </article>`
    )
    .join('\n');

  const industriesHtml = (industries ?? [])
    .map(
      (ind) => `
      <article class="industry-card">
        <div class="ind-icon">${escapeHtml(ind.icon)}</div>
        <h3>${escapeHtml(ind.name)}</h3>
        <p>${escapeHtml(ind.desc)}</p>
      </article>`
    )
    .join('\n');

  const showcasesHtml = (showcases ?? [])
    .map((sc, idx) => {
      const shots = sc.screenshots ?? [];
      const isMulti = shots.length >= 3;
      const shotsHtml = shots
        .map((shot) => {
          const src = images.get(shot.file);
          const isDesktop = shot.frame === 'desktop';
          return isDesktop
            ? `<figure class="shot-card shot-desktop">
                <div class="win-bar">
                  <span class="win-dots"><i></i><i></i><i></i></span>
                  <span class="win-title">${escapeHtml(shot.label)}</span>
                  <span class="win-zoom">تكبير</span>
                </div>
                <button type="button" class="zoom-btn" data-src="${src}" data-caption="${escapeHtml(shot.label)}">
                  <img src="${src}" alt="${escapeHtml(shot.label)}" loading="lazy" />
                </button>
              </figure>`
            : `<figure class="shot-card shot-mobile">
                <div class="phone-bezel">
                  <div class="phone-notch"></div>
                  <button type="button" class="zoom-btn" data-src="${src}" data-caption="${escapeHtml(shot.label)}">
                    <img src="${src}" alt="${escapeHtml(shot.label)}" loading="lazy" />
                  </button>
                  <div class="phone-bar"></div>
                </div>
                <figcaption>${escapeHtml(shot.label)}</figcaption>
              </figure>`;
        })
        .join('\n');

      return `
      <section class="showcase-card ${idx % 2 === 1 ? 'alt' : ''}" id="sc-${escapeHtml(sc.id)}">
        <div class="showcase-head">
          <div class="showcase-copy">
            <span class="gold-badge">${escapeHtml(sc.badge)}</span>
            <h3>${escapeHtml(sc.title)}</h3>
            <p class="showcase-sub">${escapeHtml(sc.subtitle)}</p>
            <div class="roi-box">
              <span>★</span>
              <strong>${escapeHtml(sc.roiHighlight)}</strong>
            </div>
            <ul class="benefit-list">
              ${(sc.bullets ?? []).map((b) => `<li><span class="check-dot">✓</span><span>${escapeHtml(b)}</span></li>`).join('')}
            </ul>
          </div>
          <div class="showcase-visuals ${isMulti ? 'multi' : shots.every((s) => s.frame === 'mobile') ? 'pair-mobile' : shots.every((s) => s.frame === 'desktop') ? 'pair-desktop' : 'desktop-plus-mobile'}">
            ${shotsHtml}
          </div>
        </div>
      </section>`;
    })
    .join('\n');

  const comparisonHtml = (comparisonRows ?? [])
    .map(
      (r) => `
      <tr>
        <td class="col-aspect">${escapeHtml(r.aspect)}</td>
        <td class="col-old"><span class="x-mark">✕</span> ${escapeHtml(r.oldWay)}</td>
        <td class="col-new"><span class="v-mark">✓</span> ${escapeHtml(r.newWay)}</td>
      </tr>`
    )
    .join('\n');

  const trustHtml = (trustPillars ?? [])
    .map(
      (t) => `
      <div class="trust-card">
        <div class="trust-icon">${escapeHtml(t.icon)}</div>
        <h4>${escapeHtml(t.title)}</h4>
        <p>${escapeHtml(t.desc)}</p>
      </div>`
    )
    .join('\n');

  const onboardingHtml = (onboardingSteps ?? [])
    .map(
      (st) => `
      <div class="step-card">
        <div class="step-circle">${escapeHtml(st.number)}</div>
        <h4>${escapeHtml(st.title)}</h4>
        <p>${escapeHtml(st.desc)}</p>
      </div>`
    )
    .join('\n');

  const contactChips = hasAnyContact(contact)
    ? `<div class="contact-chips">${buildContactChipsHtml(contact)}</div>`
    : '';

  return `<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="UTF-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0" />
<title>${escapeHtml(brand.appName)} — البورتفوليو التسويقي</title>
<style>
${fontCss}
:root {
  --em-950: #042D22;
  --em-900: #064E3B;
  --em-700: #0A7A5A;
  --em-500: #129972;
  --em-100: #E6F4EE;
  --em-border: #BFE3D5;
  --gold: #D99B26;
  --gold-bg: #FEF6E4;
  --gold-border: #F3D999;
  --gold-ink: #7A4F01;
  --bg: #F8F6F1;
  --card: #FFFFFF;
  --ink: #12201C;
  --muted: #50615B;
  --line: #E4DFD4;
  --shadow: 0 12px 34px rgba(18, 32, 28, 0.07);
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
.topbar {
  position: sticky;
  top: 0;
  z-index: 40;
  background: rgba(255,255,255,0.92);
  backdrop-filter: blur(10px);
  border-bottom: 1px solid var(--line);
}
.topbar-inner {
  max-width: 1240px;
  margin: 0 auto;
  padding: 10px 20px;
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}
.brand-mark {
  display: inline-flex;
  align-items: center;
  gap: 10px;
  font-weight: 800;
  font-size: 16px;
  color: var(--em-900);
  text-decoration: none;
}
.brand-icon {
  width: 34px;
  height: 34px;
  border-radius: 10px;
  background: linear-gradient(135deg, var(--em-700), var(--em-900));
  color: #fff;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  font-size: 16px;
}
.nav-links {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  align-items: center;
}
.nav-links a {
  text-decoration: none;
  color: var(--muted);
  font-size: 13px;
  font-weight: 700;
  padding: 6px 11px;
  border-radius: 999px;
}
.nav-links a:hover { background: var(--em-100); color: var(--em-900); }
.btn-top {
  appearance: none;
  border: 1px solid var(--em-700);
  background: var(--em-700);
  color: #fff;
  font-family: inherit;
  font-weight: 700;
  font-size: 13px;
  padding: 7px 14px;
  border-radius: 999px;
  cursor: pointer;
  text-decoration: none;
}
.btn-top:hover { background: var(--em-900); }

.hero {
  background: radial-gradient(circle at 18% 20%, rgba(217,155,38,0.20), transparent 36%),
              linear-gradient(145deg, var(--em-950) 0%, var(--em-900) 48%, var(--em-700) 100%);
  color: #fff;
  padding: 46px 20px 56px;
  overflow: hidden;
}
.hero-inner {
  max-width: 1240px;
  margin: 0 auto;
  display: grid;
  grid-template-columns: minmax(0, 1.08fr) minmax(0, 1fr);
  gap: 32px;
  align-items: center;
}
.eyebrow {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  background: rgba(255,255,255,0.12);
  border: 1px solid rgba(255,255,255,0.24);
  padding: 6px 14px;
  border-radius: 999px;
  font-size: 12.5px;
  font-weight: 700;
  margin-bottom: 14px;
}
.hero h1 {
  margin: 0 0 14px;
  font-size: clamp(27px, 3.6vw, 44px);
  font-weight: 800;
  line-height: 1.28;
}
.hero p.lead {
  margin: 0 0 22px;
  font-size: 16px;
  color: rgba(255,255,255,0.9);
  max-width: 580px;
}
.hero-metrics {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 10px;
  margin-bottom: 22px;
  max-width: 520px;
}
.hero-metric {
  background: rgba(255,255,255,0.11);
  border: 1px solid rgba(255,255,255,0.22);
  border-radius: 14px;
  padding: 11px 14px;
}
.hero-metric strong { display: block; font-size: 20px; font-weight: 800; color: #FCD37D; }
.hero-metric span { font-size: 12.5px; color: rgba(255,255,255,0.92); }
.hero-ctas { display: flex; flex-wrap: wrap; gap: 10px; }
.btn-gold {
  background: #E7A935;
  color: #1A1403;
  font-weight: 800;
  font-size: 14.5px;
  padding: 12px 22px;
  border-radius: 12px;
  text-decoration: none;
  border: none;
  cursor: pointer;
  font-family: inherit;
  box-shadow: 0 10px 24px rgba(0,0,0,0.22);
}
.btn-ghost {
  background: rgba(255,255,255,0.12);
  color: #fff;
  border: 1px solid rgba(255,255,255,0.34);
  font-weight: 700;
  font-size: 14px;
  padding: 12px 20px;
  border-radius: 12px;
  text-decoration: none;
}
.hero-mock {
  position: relative;
  padding-bottom: 28px;
}
.mock-desktop {
  border-radius: 14px;
  overflow: hidden;
  border: 2px solid rgba(255,255,255,0.25);
  box-shadow: 0 24px 55px rgba(0,0,0,0.38);
  background: #fff;
}
.mock-desktop img { display: block; width: 100%; height: auto; }
.mock-phone {
  position: absolute;
  bottom: 0;
  left: -8px;
  width: 31%;
  min-width: 120px;
  max-width: 175px;
  background: #12201C;
  padding: 6px;
  border-radius: 22px;
  border: 2px solid rgba(255,255,255,0.28);
  box-shadow: 0 18px 40px rgba(0,0,0,0.45);
}
.mock-phone img { display: block; width: 100%; border-radius: 16px; }

.container { max-width: 1240px; margin: 0 auto; padding: 52px 20px; }
.sec-heading { text-align: center; max-width: 720px; margin: 0 auto 30px; }
.sec-heading .kicker {
  display: inline-block;
  background: var(--em-100);
  color: var(--em-900);
  border: 1px solid var(--em-border);
  font-size: 12px;
  font-weight: 800;
  padding: 4px 12px;
  border-radius: 999px;
  margin-bottom: 8px;
}
.sec-heading h2 { margin: 0 0 8px; font-size: clamp(22px, 2.8vw, 32px); font-weight: 800; }
.sec-heading p { margin: 0; color: var(--muted); font-size: 15px; }

.pain-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 16px;
}
.pain-card {
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: 18px;
  padding: 20px;
  box-shadow: var(--shadow);
}
.pain-icon { font-size: 26px; margin-bottom: 8px; }
.pain-problem { font-weight: 800; font-size: 15.5px; margin-bottom: 6px; color: #7F1D1D; }
.pain-arrow {
  display: inline-block;
  font-size: 11.5px;
  font-weight: 800;
  color: var(--em-900);
  background: var(--em-100);
  padding: 2px 9px;
  border-radius: 999px;
  margin-bottom: 6px;
}
.pain-solution { margin: 0; font-size: 13.8px; color: var(--muted); }

.industries-band { background: #EFECE4; border-top: 1px solid var(--line); border-bottom: 1px solid var(--line); }
.industries-grid {
  display: grid;
  grid-template-columns: repeat(5, minmax(0, 1fr));
  gap: 14px;
}
.industry-card {
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: 16px;
  padding: 18px 16px;
  text-align: center;
  box-shadow: 0 6px 18px rgba(18,32,28,0.04);
}
.ind-icon { font-size: 28px; margin-bottom: 6px; }
.industry-card h3 { margin: 0 0 6px; font-size: 14.5px; font-weight: 800; color: var(--em-900); }
.industry-card p { margin: 0; font-size: 12.5px; color: var(--muted); line-height: 1.55; }

.showcases-wrap { display: flex; flex-direction: column; gap: 26px; }
.showcase-card {
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: 22px;
  padding: 26px;
  box-shadow: var(--shadow);
  scroll-margin-top: 78px;
}
.showcase-card.alt { background: #FCFBF8; }
.showcase-head {
  display: grid;
  grid-template-columns: minmax(0, 0.92fr) minmax(0, 1.2fr);
  gap: 28px;
  align-items: center;
}
.showcase-card.alt .showcase-copy { order: 2; }
.showcase-card.alt .showcase-visuals { order: 1; }
.gold-badge {
  display: inline-block;
  background: var(--gold-bg);
  border: 1px solid var(--gold-border);
  color: var(--gold-ink);
  font-size: 12px;
  font-weight: 800;
  padding: 4px 12px;
  border-radius: 999px;
  margin-bottom: 8px;
}
.showcase-copy h3 { margin: 0 0 8px; font-size: 23px; font-weight: 800; line-height: 1.35; }
.showcase-sub { margin: 0 0 14px; font-size: 14.5px; color: var(--muted); }
.roi-box {
  display: flex;
  gap: 8px;
  align-items: flex-start;
  background: var(--em-100);
  border: 1px solid var(--em-border);
  border-right: 4px solid var(--em-700);
  border-radius: 12px;
  padding: 10px 14px;
  margin-bottom: 14px;
  color: var(--em-900);
  font-size: 13.8px;
}
.roi-box span { color: var(--gold); font-size: 16px; }
.benefit-list { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 8px; }
.benefit-list li { display: flex; gap: 9px; align-items: flex-start; font-size: 14px; }
.check-dot {
  width: 22px;
  height: 22px;
  border-radius: 999px;
  background: var(--em-700);
  color: #fff;
  font-size: 12px;
  font-weight: 800;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  margin-top: 2px;
}

.showcase-visuals {
  background: linear-gradient(180deg, #F1EEE7 0%, #F7F5F0 100%);
  border: 1px solid var(--line);
  border-radius: 18px;
  padding: 16px;
  display: grid;
  gap: 14px;
  align-items: center;
}
.showcase-visuals.desktop-plus-mobile { grid-template-columns: minmax(0, 1.85fr) minmax(0, 0.85fr); }
.showcase-visuals.pair-mobile { grid-template-columns: repeat(2, minmax(0, 1fr)); justify-items: center; }
.showcase-visuals.pair-desktop { grid-template-columns: 1fr; }
.showcase-visuals.multi { grid-template-columns: repeat(2, minmax(0, 1fr)); }
.showcase-visuals.multi .shot-desktop:first-child { grid-column: 1 / -1; }
.shot-card { margin: 0; }
.shot-desktop {
  border-radius: 11px;
  overflow: hidden;
  border: 1px solid #CFC9BC;
  background: #fff;
  box-shadow: 0 10px 26px rgba(18,32,28,0.10);
}
.win-bar {
  background: #ECE8DE;
  border-bottom: 1px solid #DBD5C8;
  padding: 5px 10px;
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 8px;
  font-size: 11px;
  color: var(--muted);
  font-weight: 700;
}
.win-dots { display: inline-flex; gap: 4px; }
.win-dots i { width: 8px; height: 8px; border-radius: 50%; display: inline-block; background: #CCC5B6; }
.win-dots i:nth-child(1) { background: #E57373; }
.win-dots i:nth-child(2) { background: #F5C16C; }
.win-dots i:nth-child(3) { background: #66BB8A; }
.win-zoom { color: var(--em-900); font-size: 10.5px; }
.shot-mobile { text-align: center; }
.phone-bezel {
  max-width: 220px;
  margin: 0 auto;
  background: #17231F;
  padding: 7px 6px 8px;
  border-radius: 22px;
  box-shadow: 0 12px 26px rgba(18,32,28,0.22);
}
.phone-notch { width: 48px; height: 4px; background: #364540; border-radius: 999px; margin: 0 auto 5px; }
.phone-bezel .zoom-btn { border-radius: 14px; overflow: hidden; }
.phone-bar { width: 58px; height: 3px; background: #475852; border-radius: 999px; margin: 5px auto 0; }
.shot-mobile figcaption { margin-top: 6px; font-size: 11.5px; font-weight: 700; color: var(--muted); }
.zoom-btn { display: block; width: 100%; padding: 0; border: none; background: #fff; cursor: zoom-in; }
.zoom-btn img { display: block; width: 100%; height: auto; }

.compare-table-wrap {
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: 18px;
  overflow-x: auto;
  box-shadow: var(--shadow);
}
table.compare { width: 100%; border-collapse: collapse; min-width: 640px; }
table.compare th {
  padding: 14px 16px;
  text-align: right;
  font-size: 14px;
  font-weight: 800;
  border-bottom: 2px solid var(--line);
}
table.compare th.th-new { background: var(--em-900); color: #fff; }
table.compare th.th-old { background: #F5F2EB; color: #7F1D1D; }
table.compare td { padding: 12px 16px; border-bottom: 1px solid var(--line); font-size: 13.8px; }
table.compare tr:last-child td { border-bottom: none; }
td.col-aspect { font-weight: 800; }
td.col-old { color: #7F1D1D; background: #FEF8F7; }
td.col-new { color: var(--em-900); background: #F3FAF6; font-weight: 700; }
.x-mark { color: #B91C1C; font-weight: 800; margin-left: 4px; }
.v-mark { color: var(--em-700); font-weight: 800; margin-left: 4px; }

.trust-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 14px;
  margin-top: 26px;
}
.trust-card {
  background: var(--card);
  border: 1px solid var(--line);
  border-radius: 16px;
  padding: 18px;
}
.trust-icon { font-size: 24px; margin-bottom: 6px; }
.trust-card h4 { margin: 0 0 4px; font-size: 15px; font-weight: 800; color: var(--em-900); }
.trust-card p { margin: 0; font-size: 13px; color: var(--muted); }

.steps-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 18px;
  margin-bottom: 30px;
}
.step-card {
  background: var(--card);
  border: 1px solid var(--line);
  border-top: 4px solid var(--em-700);
  border-radius: 18px;
  padding: 22px;
  text-align: center;
  box-shadow: var(--shadow);
}
.step-circle {
  width: 42px;
  height: 42px;
  border-radius: 999px;
  background: var(--em-700);
  color: #fff;
  font-size: 18px;
  font-weight: 800;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  margin-bottom: 10px;
}
.step-card h4 { margin: 0 0 6px; font-size: 16.5px; font-weight: 800; }
.step-card p { margin: 0; font-size: 13.5px; color: var(--muted); }

.cta-band {
  background: linear-gradient(145deg, var(--em-950) 0%, var(--em-900) 55%, var(--em-700) 100%);
  color: #fff;
  border-radius: 24px;
  padding: 36px 28px;
  text-align: center;
  box-shadow: 0 20px 50px rgba(6,78,59,0.22);
}
.cta-band h2 { margin: 0 0 10px; font-size: clamp(24px, 3vw, 34px); font-weight: 800; }
.cta-band p { margin: 0 auto 18px; max-width: 680px; color: rgba(255,255,255,0.9); font-size: 15.5px; }
.cta-note {
  display: inline-block;
  background: rgba(255,255,255,0.12);
  border: 1px solid rgba(255,255,255,0.24);
  padding: 8px 16px;
  border-radius: 999px;
  font-size: 13px;
  font-weight: 600;
}
.contact-chips {
  display: flex;
  flex-wrap: wrap;
  justify-content: center;
  gap: 10px;
  margin: 18px 0 10px;
}
.contact-chip {
  background: #fff;
  color: var(--em-900);
  text-decoration: none;
  font-weight: 800;
  font-size: 14px;
  padding: 10px 16px;
  border-radius: 12px;
}
.contact-chip.contact-wa { background: #25D366; color: #052E16; }

.footer {
  text-align: center;
  padding: 20px;
  font-size: 12.5px;
  color: var(--muted);
  border-top: 1px solid var(--line);
}

.lightbox {
  display: none;
  position: fixed;
  inset: 0;
  z-index: 100;
  background: rgba(10,18,15,0.92);
  padding: 20px;
  align-items: center;
  justify-content: center;
  flex-direction: column;
  gap: 12px;
}
.lightbox.open { display: flex; }
.lightbox img { max-width: min(96vw, 1360px); max-height: 84vh; border-radius: 12px; background: #fff; }
.lightbox-bar { display: flex; align-items: center; gap: 16px; color: #fff; font-weight: 700; }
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

@media (max-width: 980px) {
  .hero-inner, .showcase-head, .showcase-visuals.desktop-plus-mobile { grid-template-columns: 1fr; }
  .showcase-card.alt .showcase-copy, .showcase-card.alt .showcase-visuals { order: unset; }
  .pain-grid, .trust-grid, .steps-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .industries-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .mock-phone { position: static; width: 150px; margin: 12px auto 0; }
}
@media (max-width: 620px) {
  .pain-grid, .trust-grid, .steps-grid, .industries-grid, .showcase-visuals.multi { grid-template-columns: 1fr; }
  .hero-metrics { grid-template-columns: 1fr; }
}
@media print {
  .topbar, .win-zoom, .lightbox { display: none !important; }
  body { background: #fff; }
  .showcase-card, .pain-card, .industry-card, .step-card { break-inside: avoid; box-shadow: none; }
}
</style>
</head>
<body>
<nav class="topbar">
  <div class="topbar-inner">
    <a href="#top" class="brand-mark"><span class="brand-icon">▣</span><span>${escapeHtml(brand.appName)}</span></a>
    <div class="nav-links">
      <a href="#problems">المشاكل والحلول</a>
      <a href="#industries">القطاعات</a>
      <a href="#features">المزايا بالصور</a>
      <a href="#sc-manufacturing">المصانع</a>
      <a href="#compare">المقارنة</a>
      <a href="#start">ابدأ الآن</a>
      <button type="button" class="btn-top" onclick="window.print()">طباعة / PDF</button>
    </div>
  </div>
</nav>

<header class="hero" id="top">
  <div class="hero-inner">
    <div>
      <div class="eyebrow">✦ ${escapeHtml(brand.eyebrow)}</div>
      <h1>${escapeHtml(brand.headline)}</h1>
      <p class="lead">${escapeHtml(brand.subheadline)}</p>
      <div class="hero-metrics">${heroMetricsHtml}</div>
      <div class="hero-ctas">
        <a href="${waDigits ? `https://wa.me/${waDigits}` : '#start'}" ${waDigits ? 'target="_blank" rel="noopener"' : ''} class="btn-gold">احجز عرضاً عملياً لنشاطك</a>
        <a href="#features" class="btn-ghost">شاهد المزايا بالصور الحقيقية ↓</a>
      </div>
    </div>
    <div class="hero-mock">
      <div class="mock-desktop"><img src="${images.get('02_home_desktop.png')}" alt="لوحة التحكم على الكمبيوتر" /></div>
      <div class="mock-phone"><img src="${images.get('03_home_mobile.png')}" alt="لوحة التحكم على الموبايل" /></div>
    </div>
  </div>
</header>

<main>
  <section class="container" id="problems">
    <div class="sec-heading">
      <span class="kicker">لماذا تحتاجه الآن؟</span>
      <h2>6 مشاكل يومية تُخسّرك مالاً ووقتاً… وكيف ننهيها تماماً</h2>
      <p>كل شاشة في ${escapeHtml(brand.appName)} صُممت لحل وجع حقيقي يعيشه أصحاب المحلات والمصانع كل يوم.</p>
    </div>
    <div class="pain-grid">${painHtml}</div>
  </section>

  <section class="industries-band" id="industries">
    <div class="container">
      <div class="sec-heading">
        <span class="kicker">مناسب لطبيعة شغلك</span>
        <h2>5 قطاعات جاهزة للتشغيل فوراً</h2>
        <p>يُجهّز التطبيق بوحدات القياس والتصنيفات المناسبة لنشاطك من أول دقيقة.</p>
      </div>
      <div class="industries-grid">${industriesHtml}</div>
    </div>
  </section>

  <section class="container" id="features">
    <div class="sec-heading">
      <span class="kicker">صور حقيقية من التطبيق الفعلي</span>
      <h2>جولة سريعة في أقوى مزايا ${escapeHtml(brand.appName)}</h2>
      <p>اضغط على أي صورة لتكبيرها ومعاينة كل التفاصيل بوضوح.</p>
    </div>
    <div class="showcases-wrap">${showcasesHtml}</div>
  </section>

  <section class="industries-band" id="compare">
    <div class="container">
      <div class="sec-heading">
        <span class="kicker">الفرق الواضح</span>
        <h2>الدفاتر أو الإكسل مقابل ${escapeHtml(brand.appName)}</h2>
        <p>قارن بنفسك الفرق في الوقت والدقة والأمان من أول أسبوع تشغيل.</p>
      </div>
      <div class="compare-table-wrap">
        <table class="compare">
          <thead>
            <tr>
              <th>وجه المقارنة</th>
              <th class="th-old">الدفاتر / الإكسل</th>
              <th class="th-new">${escapeHtml(brand.appName)}</th>
            </tr>
          </thead>
          <tbody>${comparisonHtml}</tbody>
        </table>
      </div>
      <div class="trust-grid">${trustHtml}</div>
    </div>
  </section>

  <section class="container" id="start">
    <div class="sec-heading">
      <span class="kicker">خطوات سهلة وواضحة</span>
      <h2>ابدأ التشغيل في 3 خطوات فقط</h2>
    </div>
    <div class="steps-grid">${onboardingHtml}</div>
    <div class="cta-band">
      <h2>${escapeHtml(contact.ctaHeadline)}</h2>
      <p>${escapeHtml(contact.ctaSubtitle)}</p>
      ${contactChips}
      <div class="cta-note">✓ ${escapeHtml(contact.ctaNote)}</div>
    </div>
  </section>
</main>

<footer class="footer">
  ${escapeHtml(brand.appName)} · البورتفوليو التسويقي · الإصدار ${escapeHtml(brand.version)} · محدّث ${escapeHtml(brand.updatedAt)}
</footer>

<div class="lightbox" id="lightbox" role="dialog" aria-modal="true">
  <div class="lightbox-bar">
    <span id="lbCaption"></span>
    <button type="button" class="lightbox-close" id="lbClose">إغلاق ✕</button>
  </div>
  <img id="lbImg" src="" alt="" />
</div>

<script>
(() => {
  const lb = document.getElementById('lightbox');
  const lbImg = document.getElementById('lbImg');
  const lbCap = document.getElementById('lbCaption');
  const lbClose = document.getElementById('lbClose');
  document.querySelectorAll('.zoom-btn').forEach((btn) => {
    btn.addEventListener('click', () => {
      lbImg.src = btn.dataset.src;
      lbCap.textContent = btn.dataset.caption || '';
      lb.classList.add('open');
    });
  });
  function closeLb() { lb.classList.remove('open'); lbImg.src = ''; }
  lbClose.addEventListener('click', closeLb);
  lb.addEventListener('click', (e) => { if (e.target === lb) closeLb(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeLb(); });
})();
</script>
</body>
</html>`;
}

function buildPrintHtml(data, fontCss, images) {
  const { brand, contact, painPoints, industries, showcases, comparisonRows, trustPillars, onboardingSteps } = data;
  const totalPages = 4 + (showcases?.length ?? 0);

  const renderShowcaseMedia = (sc) => {
    const shots = sc.screenshots ?? [];
    if (shots.length === 2 && shots[0].frame === 'desktop' && shots[1].frame === 'mobile') {
      return `<div class="p-media p-dt-mob">
        <div class="p-win"><div class="p-win-bar"><i></i><i></i><i></i><span>${escapeHtml(shots[0].label)}</span></div><img src="${images.get(shots[0].file)}" /></div>
        <div class="p-phone-col"><div class="p-phone"><img src="${images.get(shots[1].file)}" /></div><div class="p-cap">${escapeHtml(shots[1].label)}</div></div>
      </div>`;
    }
    if (shots.length === 2 && shots.every((s) => s.frame === 'mobile')) {
      return `<div class="p-media p-pair-mob">
        ${shots.map((s) => `<div class="p-phone-col"><div class="p-phone lg"><img src="${images.get(s.file)}" /></div><div class="p-cap">${escapeHtml(s.label)}</div></div>`).join('')}
      </div>`;
    }
    if (shots.length === 2 && shots.every((s) => s.frame === 'desktop')) {
      return `<div class="p-media p-pair-dt">
        ${shots.map((s) => `<div class="p-win"><div class="p-win-bar"><i></i><i></i><i></i><span>${escapeHtml(s.label)}</span></div><img class="h-med" src="${images.get(s.file)}" /></div>`).join('')}
      </div>`;
    }
    if (shots.length === 3) {
      return `<div class="p-media p-three-dt">
        <div class="p-win span2"><div class="p-win-bar"><i></i><i></i><i></i><span>${escapeHtml(shots[0].label)}</span></div><img class="h-sm" src="${images.get(shots[0].file)}" /></div>
        <div class="p-win"><div class="p-win-bar"><i></i><i></i><i></i><span>${escapeHtml(shots[1].label)}</span></div><img class="h-sm2" src="${images.get(shots[1].file)}" /></div>
        <div class="p-win"><div class="p-win-bar"><i></i><i></i><i></i><span>${escapeHtml(shots[2].label)}</span></div><img class="h-sm2" src="${images.get(shots[2].file)}" /></div>
      </div>`;
    }
    // 4 shots: 1 desktop hero on top + 3 mobile below
    return `<div class="p-media p-four">
      <div class="p-win"><div class="p-win-bar"><i></i><i></i><i></i><span>${escapeHtml(shots[0].label)}</span></div><img class="h-md" src="${images.get(shots[0].file)}" /></div>
      <div class="p-three-mob">
        ${shots.slice(1).map((s) => `<div class="p-phone-col"><div class="p-phone sm"><img src="${images.get(s.file)}" /></div><div class="p-cap">${escapeHtml(s.label)}</div></div>`).join('')}
      </div>
    </div>`;
  };

  const showcasePagesHtml = (showcases ?? [])
    .map(
      (sc, idx) => `
  <section class="page content-page">
    <div class="page-head">
      <span class="p-brand">${escapeHtml(brand.appName)}</span>
      <span class="p-num" dir="ltr">${idx + 3} / ${totalPages}</span>
    </div>
    <div class="sc-title-block">
      <span class="p-badge">${escapeHtml(sc.badge)}</span>
      <h2>${escapeHtml(sc.title)}</h2>
      <p>${escapeHtml(sc.subtitle)}</p>
    </div>
    ${renderShowcaseMedia(sc)}
    <div class="p-roi"><span>★</span><strong>${escapeHtml(sc.roiHighlight)}</strong></div>
    <div class="p-bullets">
      ${(sc.bullets ?? []).map((b) => `<div class="p-b"><b>✓</b><span>${escapeHtml(b)}</span></div>`).join('')}
    </div>
  </section>`
    )
    .join('\n');

  const contactChips = hasAnyContact(contact)
    ? `<div class="p-contact-chips">${buildContactChipsHtml(contact, { forPrint: true })}</div>`
    : '';

  return `<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
<meta charset="UTF-8" />
<title>${escapeHtml(brand.appName)} — البورتفوليو التسويقي</title>
<style>
${fontCss}
@page { size: A4; margin: 0; }
* { box-sizing: border-box; }
body {
  margin: 0;
  font-family: 'CairoEmbed', Tahoma, Arial, sans-serif;
  color: #12201C;
  background: #FFFFFF;
  line-height: 1.5;
}
.page {
  width: 210mm;
  height: 297mm;
  overflow: hidden;
  page-break-after: always;
  break-after: page;
  position: relative;
}
.page:last-child { page-break-after: auto; break-after: auto; }

/* Cover */
.cover {
  background: radial-gradient(circle at 12% 18%, rgba(231,169,53,0.22), transparent 38%),
              linear-gradient(155deg, #042D22 0%, #064E3B 50%, #0A7A5A 100%);
  color: #fff;
  padding: 18mm 15mm 14mm;
  display: flex;
  flex-direction: column;
  justify-content: space-between;
}
.cov-eyebrow {
  display: inline-block;
  background: rgba(255,255,255,0.12);
  border: 1px solid rgba(255,255,255,0.28);
  padding: 5px 14px;
  border-radius: 999px;
  font-size: 11px;
  font-weight: 700;
}
.cov-title {
  margin: 12px 0 8px;
  font-size: 29px;
  font-weight: 800;
  line-height: 1.28;
}
.cov-sub {
  margin: 0;
  font-size: 13px;
  color: rgba(255,255,255,0.92);
  line-height: 1.65;
  max-width: 165mm;
}
.cov-metrics {
  display: grid;
  grid-template-columns: repeat(4, 1fr);
  gap: 8px;
  margin: 14px 0 18px;
}
.cov-m {
  background: rgba(255,255,255,0.12);
  border: 1px solid rgba(255,255,255,0.24);
  border-radius: 10px;
  padding: 9px 8px;
  text-align: center;
}
.cov-m strong { display: block; font-size: 15.5px; color: #FCD37D; font-weight: 800; }
.cov-m span { font-size: 9.8px; color: rgba(255,255,255,0.92); }
.cov-mock {
  position: relative;
  margin: 4px 0 12px;
  padding-bottom: 10mm;
}
.cov-desktop {
  border-radius: 10px;
  overflow: hidden;
  border: 2px solid rgba(255,255,255,0.28);
  box-shadow: 0 16px 40px rgba(0,0,0,0.40);
  background: #fff;
}
.cov-desktop img { display: block; width: 100%; height: auto; }
.cov-phone {
  position: absolute;
  bottom: 0;
  left: 6mm;
  width: 36mm;
  background: #12201C;
  padding: 3.5px;
  border-radius: 14px;
  border: 1.5px solid rgba(255,255,255,0.34);
  box-shadow: 0 14px 30px rgba(0,0,0,0.45);
}
.cov-phone img { display: block; width: 100%; border-radius: 10px; }
.cov-foot {
  border-top: 1px solid rgba(255,255,255,0.25);
  padding-top: 8px;
  display: flex;
  justify-content: space-between;
  font-size: 10.5px;
  opacity: 0.92;
}

/* Standard content pages */
.content-page {
  padding: 12mm 13mm 12mm;
  background: #FBF9F5;
  display: flex;
  flex-direction: column;
}
.page-head {
  display: flex;
  justify-content: space-between;
  align-items: center;
  border-bottom: 1.5px solid #E2DCD0;
  padding-bottom: 5px;
  margin-bottom: 10px;
  font-size: 10px;
  font-weight: 800;
  color: #064E3B;
}
.p-num {
  background: #E6F4EE;
  padding: 2px 9px;
  border-radius: 999px;
}
.p-badge {
  display: inline-block;
  background: #FEF6E4;
  border: 1px solid #F3D999;
  color: #7A4F01;
  font-size: 9.5px;
  font-weight: 800;
  padding: 2px 10px;
  border-radius: 999px;
  margin-bottom: 4px;
}
.sc-title-block h2 { margin: 2px 0 3px; font-size: 20px; font-weight: 800; color: #064E3B; line-height: 1.3; }
.sc-title-block p { margin: 0 0 10px; font-size: 11.2px; color: #50615B; }

/* Page 2: Pain + Industries */
.p-pain-grid {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 8px;
  margin-bottom: 14px;
}
.p-pain {
  background: #fff;
  border: 1px solid #E4DFD4;
  border-right: 4px solid #0A7A5A;
  border-radius: 10px;
  padding: 9px 11px;
}
.p-pain-t { font-size: 11.5px; font-weight: 800; color: #7F1D1D; margin-bottom: 2px; }
.p-pain-s { font-size: 10px; color: #4A5A54; margin: 0; line-height: 1.48; }
.p-subhead { font-size: 15px; font-weight: 800; color: #064E3B; margin: 6px 0 8px; border-bottom: 2px solid #0A7A5A; padding-bottom: 4px; }
.p-ind-grid {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 8px;
}
.p-ind {
  background: #fff;
  border: 1px solid #E4DFD4;
  border-radius: 10px;
  padding: 10px;
  text-align: center;
}
.p-ind strong { display: block; font-size: 11px; color: #064E3B; margin: 3px 0 2px; }
.p-ind p { margin: 0; font-size: 9.4px; color: #50615B; line-height: 1.42; }
.p-ind.wide { grid-column: span 1; }
.p-ind-note {
  grid-column: span 1;
  background: #064E3B;
  color: #fff;
  border-radius: 10px;
  padding: 10px;
  display: flex;
  flex-direction: column;
  justify-content: center;
  text-align: center;
}
.p-ind-note strong { font-size: 11.5px; color: #FCD37D; margin-bottom: 2px; }
.p-ind-note span { font-size: 9.4px; opacity: 0.92; }

/* Media frames */
.p-media {
  background: #EFECE4;
  border: 1px solid #E0DAD0;
  border-radius: 12px;
  padding: 10px;
  margin-bottom: 10px;
}
.p-win {
  background: #fff;
  border: 1px solid #CFC9BC;
  border-radius: 8px;
  overflow: hidden;
}
.p-win-bar {
  background: #ECE8DE;
  border-bottom: 1px solid #DBD5C8;
  padding: 3px 8px;
  display: flex;
  align-items: center;
  gap: 4px;
  font-size: 8.8px;
  font-weight: 700;
  color: #50615B;
}
.p-win-bar i { width: 5.5px; height: 5.5px; border-radius: 50%; background: #C8C1B3; display: inline-block; }
.p-win-bar span { margin-right: 4px; }
.p-win img { display: block; width: 100%; height: auto; object-fit: contain; background: #fff; }
.p-win img.h-med { max-height: 76mm; }
.p-win img.h-sm { max-height: 74mm; }
.p-win img.h-sm2 { max-height: 62mm; }
.p-win img.h-md { max-height: 78mm; }
.p-dt-mob {
  display: grid;
  grid-template-columns: 1.9fr 0.85fr;
  gap: 10px;
  align-items: center;
}
.p-pair-mob {
  display: flex;
  justify-content: center;
  gap: 18mm;
  padding: 12px;
}
.p-pair-dt { display: flex; flex-direction: column; gap: 8px; }
.p-three-dt {
  display: grid;
  grid-template-columns: repeat(2, 1fr);
  gap: 8px;
}
.p-three-dt .span2 { grid-column: 1 / -1; }
.p-four { display: flex; flex-direction: column; gap: 8px; }
.p-three-mob {
  display: grid;
  grid-template-columns: repeat(3, 1fr);
  gap: 10px;
  justify-items: center;
}
.p-phone-col { text-align: center; }
.p-phone {
  background: #17231F;
  padding: 4px;
  border-radius: 13px;
  margin: 0 auto;
  width: 44mm;
}
.p-phone.lg { width: 62mm; }
.p-phone.sm { width: 34mm; }
.p-phone img { display: block; width: 100%; border-radius: 9px; background: #fff; }
.p-cap { font-size: 9px; font-weight: 700; color: #50615B; margin-top: 3px; }

.p-roi {
  background: #E6F4EE;
  border: 1px solid #BFE3D5;
  border-right: 4px solid #0A7A5A;
  border-radius: 9px;
  padding: 8px 12px;
  margin-bottom: 10px;
  color: #064E3B;
  font-size: 11.2px;
  display: flex;
  gap: 8px;
  align-items: center;
}
.p-roi span { color: #D99B26; font-size: 14px; }
.p-bullets { display: grid; grid-template-columns: repeat(2, 1fr); gap: 7px; }
.p-b {
  background: #fff;
  border: 1px solid #E4DFD4;
  border-radius: 9px;
  padding: 8px 10px;
  display: flex;
  gap: 7px;
  align-items: flex-start;
  font-size: 10.2px;
  line-height: 1.48;
}
.p-b b {
  width: 17px;
  height: 17px;
  border-radius: 999px;
  background: #0A7A5A;
  color: #fff;
  font-size: 10px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  flex-shrink: 0;
  margin-top: 1px;
}

/* Comparison page */
table.p-cmp { width: 100%; border-collapse: collapse; background: #fff; border: 1px solid #E4DFD4; border-radius: 10px; overflow: hidden; margin-bottom: 14px; }
table.p-cmp th { padding: 9px 10px; font-size: 11px; font-weight: 800; text-align: right; border-bottom: 2px solid #E4DFD4; }
table.p-cmp th.c-new { background: #064E3B; color: #fff; }
table.p-cmp th.c-old { background: #F5F2EB; color: #7F1D1D; }
table.p-cmp td { padding: 8px 10px; font-size: 10px; border-bottom: 1px solid #EBE6DC; }
table.p-cmp tr:last-child td { border-bottom: none; }
td.ca { font-weight: 800; width: 28%; }
td.co { color: #7F1D1D; background: #FEF8F7; width: 34%; }
td.cn { color: #064E3B; background: #F3FAF6; font-weight: 700; width: 38%; }

.p-trust-grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 8px; }
.p-trust {
  background: #fff;
  border: 1px solid #E4DFD4;
  border-radius: 10px;
  padding: 10px;
}
.p-trust strong { display: block; font-size: 10.8px; color: #064E3B; margin: 2px 0; }
.p-trust p { margin: 0; font-size: 9.4px; color: #50615B; line-height: 1.45; }

/* Final CTA page */
.p-steps { display: grid; grid-template-columns: repeat(3, 1fr); gap: 10px; margin: 14px 0 22px; }
.p-step {
  background: #fff;
  border: 1px solid #E4DFD4;
  border-top: 4px solid #0A7A5A;
  border-radius: 12px;
  padding: 14px 12px;
  text-align: center;
}
.p-step-n {
  width: 30px;
  height: 30px;
  border-radius: 999px;
  background: #0A7A5A;
  color: #fff;
  font-weight: 800;
  font-size: 14px;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  margin-bottom: 6px;
}
.p-step h4 { margin: 0 0 4px; font-size: 12.5px; color: #064E3B; }
.p-step p { margin: 0; font-size: 10px; color: #50615B; line-height: 1.5; }
.p-cta {
  background: linear-gradient(150deg, #042D22 0%, #064E3B 55%, #0A7A5A 100%);
  color: #fff;
  border-radius: 16px;
  padding: 26px 20px;
  text-align: center;
  margin-top: 10px;
}
.p-cta h2 { margin: 0 0 8px; font-size: 24px; font-weight: 800; }
.p-cta p { margin: 0 auto 14px; font-size: 12.5px; color: rgba(255,255,255,0.92); max-width: 145mm; }
.p-contact-chips { display: flex; flex-wrap: wrap; justify-content: center; gap: 8px; margin-bottom: 12px; }
.contact-chip { background: #fff; color: #064E3B; font-weight: 800; font-size: 11px; padding: 6px 12px; border-radius: 8px; }
.contact-chip.contact-wa { background: #25D366; color: #052E16; }
.p-cta-note { display: inline-block; background: rgba(255,255,255,0.14); border: 1px solid rgba(255,255,255,0.28); padding: 6px 14px; border-radius: 999px; font-size: 10.5px; font-weight: 700; }
.p-final-foot {
  margin-top: auto;
  text-align: center;
  padding-top: 10px;
  border-top: 1px solid #E2DCD0;
  font-size: 9.8px;
  color: #50615B;
}
</style>
</head>
<body>
  <!-- Page 1: Cover -->
  <section class="page cover">
    <div>
      <div class="cov-eyebrow">✦ ${escapeHtml(brand.eyebrow)}</div>
      <h1 class="cov-title">${escapeHtml(brand.headline)}</h1>
      <p class="cov-sub">${escapeHtml(brand.subheadline)}</p>
      <div class="cov-metrics">
        ${(brand.heroMetrics ?? []).map((m) => `<div class="cov-m"><strong>${escapeHtml(m.value)}</strong><span>${escapeHtml(m.label)}</span></div>`).join('')}
      </div>
      <div class="cov-mock">
        <div class="cov-desktop"><img src="${images.get('02_home_desktop.png')}" alt="Mini Business OS Desktop" /></div>
        <div class="cov-phone"><img src="${images.get('03_home_mobile.png')}" alt="Mini Business OS Mobile" /></div>
      </div>
    </div>
    <div class="cov-foot">
      <span><strong>${escapeHtml(brand.appName)}</strong> · ملف العرض التسويقي الرسمي</span>
      <span>الإصدار ${escapeHtml(brand.version)} · محدّث ${escapeHtml(brand.updatedAt)}</span>
    </div>
  </section>

  <!-- Page 2: Pain Points + Industries -->
  <section class="page content-page">
    <div class="page-head">
      <span class="p-brand">${escapeHtml(brand.appName)}</span>
      <span class="p-num" dir="ltr">2 / ${totalPages}</span>
    </div>
    <div class="sc-title-block">
      <span class="p-badge">لماذا تحتاجه الآن؟</span>
      <h2>6 مشاكل يومية تُخسّرك مالاً ووقتاً… وكيف ننهيها تماماً</h2>
      <p>كل شاشة في ${escapeHtml(brand.appName)} مبنية لحل تحدٍ عملي حقيقي داخل المحلات التجارية والمصانع.</p>
    </div>
    <div class="p-pain-grid">
      ${(painPoints ?? []).map((p) => `<div class="p-pain"><div class="p-pain-t">${escapeHtml(p.icon)} ${escapeHtml(p.problem)}</div><p class="p-pain-s">✓ ${escapeHtml(p.solution)}</p></div>`).join('')}
    </div>
    <div class="p-subhead">5 قطاعات جاهزة للتشغيل من أول يوم</div>
    <div class="p-ind-grid">
      ${(industries ?? []).map((i) => `<div class="p-ind"><div style="font-size:20px">${escapeHtml(i.icon)}</div><strong>${escapeHtml(i.name)}</strong><p>${escapeHtml(i.desc)}</p></div>`).join('')}
      <div class="p-ind-note"><strong>✨ جاهز للتخصيص</strong><span>وحدات القياس، التصنيفات، العملة، والضرائب تُضبط حسب نشاطك بدقة.</span></div>
    </div>
  </section>

  <!-- Pages 3..10: Feature Showcases -->
  ${showcasePagesHtml}

  <!-- Page 11: Comparison + Trust -->
  <section class="page content-page">
    <div class="page-head">
      <span class="p-brand">${escapeHtml(brand.appName)}</span>
      <span class="p-num" dir="ltr">${totalPages - 1} / ${totalPages}</span>
    </div>
    <div class="sc-title-block">
      <span class="p-badge">الفرق الواضح</span>
      <h2>الدفاتر أو الإكسل مقابل ${escapeHtml(brand.appName)}</h2>
      <p>نقلة عملية ملموسة في سرعة البيع، دقة المخزون، وحماية الأرباح.</p>
    </div>
    <table class="p-cmp">
      <thead>
        <tr>
          <th>وجه المقارنة</th>
          <th class="c-old">الدفاتر / الإكسل</th>
          <th class="c-new">${escapeHtml(brand.appName)}</th>
        </tr>
      </thead>
      <tbody>
        ${(comparisonRows ?? []).map((r) => `<tr><td class="ca">${escapeHtml(r.aspect)}</td><td class="co">✕ ${escapeHtml(r.oldWay)}</td><td class="cn">✓ ${escapeHtml(r.newWay)}</td></tr>`).join('')}
      </tbody>
    </table>
    <div class="p-subhead">ضمانات التشغيل والثقة</div>
    <div class="p-trust-grid">
      ${(trustPillars ?? []).map((t) => `<div class="p-trust"><div style="font-size:18px">${escapeHtml(t.icon)}</div><strong>${escapeHtml(t.title)}</strong><p>${escapeHtml(t.desc)}</p></div>`).join('')}
    </div>
  </section>

  <!-- Page 12: Onboarding + CTA -->
  <section class="page content-page">
    <div class="page-head">
      <span class="p-brand">${escapeHtml(brand.appName)}</span>
      <span class="p-num" dir="ltr">${totalPages} / ${totalPages}</span>
    </div>
    <div class="sc-title-block">
      <span class="p-badge">خطوات التعاقد والتشغيل</span>
      <h2>ابدأ تشغيل محلك أو مصنعك في 3 خطوات فقط</h2>
      <p>بدون تعقيد فني أو تعطيل لحركة العمل اليومية.</p>
    </div>
    <div class="p-steps">
      ${(onboardingSteps ?? []).map((st) => `<div class="p-step"><div class="p-step-n">${escapeHtml(st.number)}</div><h4>${escapeHtml(st.title)}</h4><p>${escapeHtml(st.desc)}</p></div>`).join('')}
    </div>
    <div class="p-cta">
      <h2>${escapeHtml(contact.ctaHeadline)}</h2>
      <p>${escapeHtml(contact.ctaSubtitle)}</p>
      ${contactChips}
      <div class="p-cta-note">✓ ${escapeHtml(contact.ctaNote)}</div>
    </div>
    <div class="p-final-foot">
      ${escapeHtml(brand.appName)} — البورتفوليو التسويقي الرسمي · الإصدار ${escapeHtml(brand.version)} · جميع الصور المعروضة حقيقية ومأخوذة مباشرة من التطبيق الفعلي
    </div>
  </section>
</body>
</html>`;
}

function main() {
  if (!fs.existsSync(contentPath)) {
    throw new Error(`Missing portfolio content: ${contentPath}`);
  }
  const data = JSON.parse(fs.readFileSync(contentPath, 'utf8'));
  const fontCss = buildFontCss();
  const images = loadImagesMap(data);

  fs.mkdirSync(distDir, { recursive: true });

  const html = buildInteractiveHtml(data, fontCss, images);
  fs.writeFileSync(htmlOutPath, html, 'utf8');
  console.log(`Portfolio HTML written: ${htmlOutPath} (${(fs.statSync(htmlOutPath).size / 1024 / 1024).toFixed(2)} MB)`);

  const browser = findBrowserExecutable();
  if (!browser) {
    throw new Error('Could not find Chrome or Edge executable for headless PDF generation.');
  }

  const tmpPrintHtml = path.join(os.tmpdir(), `mbos-portfolio-print-${Date.now()}.html`);
  try {
    const printHtml = buildPrintHtml(data, fontCss, images);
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
    throw new Error(`Portfolio PDF generation failed or output too small: ${pdfOutPath}`);
  }
  console.log(`Portfolio PDF written: ${pdfOutPath} (${(fs.statSync(pdfOutPath).size / 1024 / 1024).toFixed(2)} MB)`);
}

main();
