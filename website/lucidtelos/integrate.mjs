import { readFile, writeFile, cp, copyFile, access } from 'node:fs/promises';
import { resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';

// Apply only to the verified LucidTelos static source, never to its DNS or domain settings.
const root = process.argv[2] && resolve(process.argv[2]);
if (!root) throw new Error('Usage: node integrate.mjs /absolute/path/to/lucidtelos-static-root');
const here = fileURLToPath(new URL('.', import.meta.url));
const indexPath = join(root, 'index.html');
let html = await readFile(indexPath, 'utf8');
if (!html.includes('LucidTelos') || !html.includes('pp-title')) throw new Error('Not the expected LucidTelos homepage. No files changed.');
await access(join(root, 'style.css'));
await access(join(root, 'assets/printworks-icon.jpg'));
const alreadyIntegrated = html.includes('id="gorilla-title"');
const variant = process.env.GORILLA_DESIGN === 'v8' ? '-v8' : '';
const card = await readFile(join(here, `homepage-card${variant}.html`), 'utf8');
if (!alreadyIntegrated) {
  const anchor = html.indexOf('aria-labelledby="pp-title"');
  const close = html.indexOf('</article>', anchor);
  if (anchor < 0 || close < 0) throw new Error('Pocket Printworks feature not found. No files changed.');
  const placeholder = /<li>\s*<span class="u-num">03<\/span>\s*<span class="u-kind">App<\/span>\s*<span class="u-state">In development · 製作中<\/span>\s*<\/li>/g;
  if ([...html.matchAll(placeholder)].length !== 1) throw new Error('Expected exactly one existing App placeholder. No files changed.');
  html = html.slice(0, close + 10) + '\n' + card + html.slice(close + 10);
  html = html.replace(placeholder, '');
  html = html.replace('</head>', '  <link rel="stylesheet" href="/gorilla-home.css">\n</head>');
} else {
  // Refresh only our existing card when its real screenshots change.
  const existingCard = /<article\b[^>]*\baria-labelledby="gorilla-title"[^>]*>[\s\S]*?<\/article>/g;
  if ([...html.matchAll(existingCard)].length !== 1) throw new Error('Expected exactly one Gorilla card. No files changed.');
  const article = card.slice(card.indexOf('<article'));
  html = html.replace(existingCard, () => article.trimEnd());
}
await cp(join(here, 'dist/apps/gorilla-leading'), join(root, 'apps/gorilla-leading'), {recursive:true});
await copyFile(join(here, `homepage-card${variant}.css`), join(root, 'gorilla-home.css'));
await writeFile(indexPath, html);
const sitemapPath = join(root, 'sitemap.xml');
let sitemap = await readFile(sitemapPath, 'utf8');
if (!sitemap.includes('/apps/gorilla-leading/')) {
  const entries = ['/', '/help/', '/privacy/', '/terms/'].map(path =>
    `<url><loc>https://www.lucidtelos.com/apps/gorilla-leading${path}</loc></url>`).join('');
  sitemap = sitemap.replace('</urlset>', entries + '</urlset>');
  await writeFile(sitemapPath, sitemap);
}
console.log('Integrated Gorilla Leading; Pocket Printworks, the Game placeholder and other site files preserved.');
