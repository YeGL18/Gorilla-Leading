import { icon } from './icons-v8.mjs';
import { localeBundle17 } from './locales-v17.mjs';

const bundle = await localeBundle17();
const copy = JSON.parse(bundle.slice('window.gorillaLocaleCopy='.length, -1));
const features = [
  { label: '泊車記憶', glyph: 'car', tone: 'parking' },
  { label: '行車資訊', glyph: 'speedometer', tone: 'driving' },
  { label: '行程回看', glyph: 'path', tone: 'replay' },
];
export const compactCardStylesheet = '/gorilla-compact-entry.css';

function localizedLabel(label, language) {
  const index = copy.source.findIndex(([source]) => source === label);
  const value = copy.translations[language]?.[index];
  if (!value) throw new Error(`Missing Gorilla showcase label: ${language}/${label}`);
  return value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}

export function studioGorillaCard(html, language) {
  const cards = [...html.matchAll(/<article\b[^>]*\baria-labelledby="gorilla-title"[^>]*>[\s\S]*?<\/article>/g)];
  if (cards.length !== 1) throw new Error(`Expected one Gorilla homepage card: ${language}`);
  const [current] = cards[0];
  const link = current.match(/<a\b[^>]*>/)?.[0];
  const title = current.match(/<h3 id="gorilla-title">[\s\S]*?<\/h3>/)?.[0];
  const summary = current.match(/<p class="feature-text">[\s\S]*?<\/p>/)?.[0];
  const action = current.match(/<span class="feature-cta">[\s\S]*?<\/span>\s*<\/span>/)?.[0];
  if (![link, title, summary, action].every(Boolean)) throw new Error(`Missing Gorilla card content: ${language}`);

  const tiles = features.map(({ label, glyph, tone }) => `
                <div class="gorilla-preview-tile" data-tone="${tone}">${icon(glyph)}<span>${localizedLabel(label, language)}</span></div>`).join('');
  const replacement = `<article class="feature reveal gorilla-feature gorilla-compact-entry" aria-labelledby="gorilla-title">
          ${link}
            <div class="feature-copy">
              <div class="gorilla-entry-heading">
                <img src="/apps/gorilla-leading/assets/gorilla-icon.png" width="44" height="44" alt="" loading="lazy" decoding="async">
                ${title}
              </div>
              ${summary}
              ${action}
            </div>
            <div class="gorilla-entry-preview" aria-hidden="true">${tiles}
            </div>
          </a>
        </article>`;
  return { current, replacement };
}

export function updateStudioGorillaCard(html, language) {
  const { current, replacement } = studioGorillaCard(html, language);
  return html.replace(current, () => replacement)
    .replace('</head>', `<link rel="stylesheet" href="${compactCardStylesheet}">\n</head>`);
}
