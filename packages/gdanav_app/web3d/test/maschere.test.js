import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import test from 'node:test';
import { senzaMaschereDeiNascosti } from '../src/maschere.js';

/** Uno strato come quelli di MapLibre: nascosto fuori dai suoi zoom, o spento. */
const strato = (source, { minzoom, maxzoom, spento = false } = {}) => ({
  source,
  isHidden: (zoom) => (minzoom !== undefined && zoom < minzoom) || (maxzoom !== undefined && zoom >= maxzoom) || spento,
});

/** Un pittore come quello di MapLibre: ridisegna le maschere a ogni sorgente nuova. */
function pittore(zoom) {
  return {
    transform: { zoom },
    currentStencilSource: undefined,
    disegnate: [],
    _renderTileClippingMasks(layer, tessere, sulTessuto) {
      if (this.currentStencilSource === layer.source || !tessere?.length) return;
      this.currentStencilSource = layer.source;
      this.disegnate.push([layer.source, tessere.length, sulTessuto]);
    },
  };
}

/** Un fotogramma: prima di ogni strato le maschere, come fa `Painter.render`. */
function fotogramma(p, strati) {
  p.currentStencilSource = undefined;
  p.disegnate = [];
  for (const s of strati) p._renderTileClippingMasks(s, [1, 2, 3], false);
  return p.disegnate.map((d) => d[0]);
}

// Da vicino: gli strati della mappa di sempre (fino allo zoom 14,5) sono nascosti, mescolati a quelli che si vedono.
const DA_VICINO = [
  strato('mappa'),
  strato('percorso', { maxzoom: 14.5 }),
  strato('mappa'),
  strato('traffico', { maxzoom: 14.5 }),
  strato('mappa'),
  strato('oltre', { minzoom: 14.5 }),
  strato('percorso', { maxzoom: 14.5 }),
  strato('oltre', { minzoom: 14.5 }),
  strato('code', { spento: true }),
  strato('oltre', { minzoom: 14.5 }),
];

test('gli strati nascosti non fanno ridisegnare le maschere: da vicino due sorgenti, non nove', () => {
  const p = pittore(18.5);
  assert.deepEqual(fotogramma(p, DA_VICINO), ['mappa', 'percorso', 'mappa', 'traffico', 'mappa', 'oltre', 'percorso', 'oltre', 'code', 'oltre']);
  assert.equal(senzaMaschereDeiNascosti({ painter: p }), true);
  assert.deepEqual(fotogramma(p, DA_VICINO), ['mappa', 'oltre']);
});

test('uno strato che si vede ha sempre le sue maschere, anche dopo uno nascosto di un’altra sorgente', () => {
  const p = pittore(13);
  senzaMaschereDeiNascosti({ painter: p });
  // Da lontano si vedono gli strati di sempre, e sono nascosti quelli del 3D.
  assert.deepEqual(fotogramma(p, DA_VICINO), ['mappa', 'percorso', 'mappa', 'traffico', 'mappa', 'percorso']);
  // Gli argomenti passano come sono.
  p.currentStencilSource = undefined;
  p.disegnate = [];
  p._renderTileClippingMasks(strato('mappa'), [1, 2], true);
  assert.deepEqual(p.disegnate, [['mappa', 2, true]]);
});

test('la soglia è quella di MapLibre: allo zoom massimo dello strato è già nascosto', () => {
  const p = pittore(14.5);
  senzaMaschereDeiNascosti({ painter: p });
  assert.deepEqual(fotogramma(p, [strato('percorso', { maxzoom: 14.5 }), strato('oltre', { minzoom: 14.5 })]), ['oltre']);
});

test('una volta sola, e niente danni se MapLibre cambia', () => {
  const p = pittore(18);
  assert.equal(senzaMaschereDeiNascosti({ painter: p }), true);
  const messa = p._renderTileClippingMasks;
  assert.equal(senzaMaschereDeiNascosti({ painter: p }), false);
  assert.equal(p._renderTileClippingMasks, messa);
  assert.equal(senzaMaschereDeiNascosti({ painter: {} }), false);
  assert.equal(senzaMaschereDeiNascosti({}), false);
  assert.equal(senzaMaschereDeiNascosti(null), false);
  // Uno strato senza `isHidden` (non dovrebbe esistere): le maschere come sempre.
  const q = pittore(18);
  senzaMaschereDeiNascosti({ painter: q });
  q._renderTileClippingMasks({ source: 'x' }, [1], false);
  assert.deepEqual(q.disegnate, [['x', 1, false]]);
});

test('la MapLibre impacchettata è fatta come ci si aspetta', () => {
  // Quello che la toppa dà per vero: il pittore ha `_renderTileClippingMasks(layer, …)`,
  // lo chiama prima di `renderLayer`, e `renderLayer` di uno strato nascosto esce subito.
  const richiedi = createRequire(import.meta.url);
  const sorgente = fs.readFileSync(richiedi.resolve('maplibre-gl/dist/maplibre-gl-dev.js'), 'utf8');
  assert.match(sorgente, /\n\s+_renderTileClippingMasks\(layer, tileIDs, renderToTexture\) \{\s+if \(this\.currentStencilSource === layer\.source/);
  assert.match(sorgente, /this\._renderTileClippingMasks\(layer, [^;]+;\s+this\.renderLayer\(this, sourceCache, layer, coords/);
  assert.match(sorgente, /\n\s+renderLayer\(painter, sourceCache, layer, coords, renderOptions\) \{\s+if \(layer\.isHidden\(this\.transform\.zoom\)\)\s+return;/);
  // Quella che finisce nel pacchetto è la compressa: i nomi interni ci sono ancora.
  const compressa = fs.readFileSync(richiedi.resolve('maplibre-gl'), 'utf8');
  assert.ok(compressa.includes('_renderTileClippingMasks('), 'il nome interno nella MapLibre compressa');
  assert.ok(compressa.includes('isHidden('), 'isHidden nella MapLibre compressa');
  assert.match(sorgente, /\n\s+isHidden\(zoom\) \{\s+if \(this\.minzoom && zoom < this\.minzoom\)\s+return true;\s+if \(this\.maxzoom && zoom >= this\.maxzoom\)\s+return true;\s+return this\.visibility === 'none';/);
});

test('la pagina la usa appena fatta la mappa', () => {
  const pagina = fs.readFileSync(new URL('../src/principale.js', import.meta.url), 'utf8');
  assert.match(pagina, /import \{ senzaMaschereDeiNascosti \} from '\.\/maschere\.js';/);
  assert.match(pagina, /S\.mappa = mappa;\n\s+senzaMaschereDeiNascosti\(mappa\);/);
});
