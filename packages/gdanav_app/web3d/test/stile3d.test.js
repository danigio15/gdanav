import assert from 'node:assert/strict';
import test from 'node:test';
import { SORGENTE_OLTRE, STRATI_SOSTITUITI, ZOOM_3D, adattaStile } from '../src/stile3d.js';

const stile = {
  version: 8,
  sources: { openmaptiles: {}, traffico: {} },
  layers: [
    { id: 'sfondo', type: 'background', paint: { 'background-color': '#fff' } },
    { id: 'autostrade', type: 'line', paint: {} },
    { id: 'edifici-3d', type: 'fill-extrusion', layout: { visibility: 'none' }, paint: {} },
    { id: 'percorso', type: 'line', paint: {} },
    { id: 'nomi-strade', type: 'symbol', layout: { 'text-field': ['get', 'name'] }, paint: {} },
    { id: 'segnalazioni', type: 'symbol', layout: {}, paint: {} },
    { id: 'io', type: 'symbol', layout: {}, paint: {} },
  ],
};

test('da vicino il 3D al posto di strade, percorso e segnaposto', () => {
  const s = adattaStile(stile, { notte: false });
  const id = s.layers.map((l) => l.id);
  assert.ok(!id.includes('edifici-3d'), 'gli edifici di MapLibre non servono');
  for (const l of s.layers) if (STRATI_SOSTITUITI.includes(l.id)) assert.equal(l.maxzoom, ZOOM_3D);
  assert.equal(s.layers.find((l) => l.id === 'segnalazioni').maxzoom, undefined, 'le icone restano sempre');
  assert.equal(stile.layers.find((l) => l.id === 'autostrade').maxzoom, undefined, "l'originale non si tocca");
});

test('i nomi in piedi e non sui ponti; i cartelli; il traffico che si scarica', () => {
  const s = adattaStile(stile, { notte: true });
  const nomi = s.layers.find((l) => l.id === 'nomi-strade');
  assert.deepEqual(nomi.filter, ['match', ['coalesce', ['get', 'brunnel'], ''], ['bridge', 'tunnel'], false, true]);
  assert.equal(nomi.layout['text-pitch-alignment'], 'viewport');
  const id = s.layers.map((l) => l.id);
  assert.equal(id[id.indexOf('nomi-strade') + 1], 'scudi');
  assert.ok(id.indexOf('traffico-fonte-3d') < id.indexOf('nomi-strade'));
  assert.equal(s.layers.find((l) => l.id === 'sfondo').paint['background-color'], '#28324A');
});

test('oltre il tratto del 3D il percorso continua, piatto e più stretto, con le code', () => {
  /* «Ad un certo punto la linea si interrompe, non si vede più»: da vicino il
   * percorso lo fa il 3D, ma solo per un tratto davanti all'auto. Oltre, gli
   * stessi strati del percorso su una sorgente che ha solo quel pezzo. */
  const larghezza = ['interpolate', ['exponential', 1.6], ['zoom'], 12, 10, 18, 30];
  const s = adattaStile(
    {
      version: 8,
      sources: { 'gdanav-percorso': {}, 'gdanav-code': {} },
      layers: [
        { id: 'percorso', type: 'line', source: 'gdanav-percorso', paint: { 'line-width': larghezza } },
        { id: 'code', type: 'line', source: 'gdanav-code', paint: { 'line-width': larghezza } },
        { id: 'percorso-frecce', type: 'symbol', source: 'gdanav-percorso', layout: {} },
      ],
    },
    { notte: false },
  );
  assert.deepEqual(s.sources[SORGENTE_OLTRE].data.features, []);
  const oltre = s.layers.filter((l) => l.source === SORGENTE_OLTRE);
  assert.deepEqual(
    oltre.map((l) => l.id),
    ['percorso-oltre', 'code-oltre', 'percorso-frecce-oltre'],
  );
  for (const l of oltre) {
    assert.equal(l.minzoom, ZOOM_3D, 'da vicino, dove il resto lo fa il 3D');
    assert.equal(l.maxzoom, undefined);
  }
  // Più stretto, e le soglie dello zoom restano quelle.
  const w = oltre[0].paint['line-width'];
  assert.deepEqual([w[3], w[5]], [12, 18]);
  assert.ok(w[4] < 10 && w[6] < 30);
  // Le code hanno il livello, il percorso no: ognuno i suoi.
  assert.deepEqual(oltre[1].filter, ['has', 'livello']);
  assert.deepEqual(oltre[0].filter, ['!', ['has', 'livello']]);
});

test('nella vista «Corsie» il traffico di TomTom non oltre lo zoom 18; nel 3D aumentato come prima', () => {
  const base = { version: 8, sources: { traffico: { type: 'vector', maxzoom: 22 }, eventi: { type: 'vector', maxzoom: 22 } }, layers: [] };
  const corsie = adattaStile(base, { corsie: true });
  assert.equal(corsie.sources.traffico.maxzoom, 18);
  assert.equal(corsie.sources.eventi.maxzoom, 18);
  const aumentato = adattaStile(base);
  assert.equal(aumentato.sources.traffico.maxzoom, 22);
  assert.equal(aumentato.sources.eventi.maxzoom, 22);
  assert.equal(base.sources.traffico.maxzoom, 22, 'lo stile dell’app resta com’è');
});

test('la strada di ripiego: una striscia d’asfalto sotto il percorso, solo da vicino', async () => {
  const { SORGENTE_RIPIEGO, SORGENTE_OLTRE: OLTRE, ZOOM_3D: ZOOM, adattaStile: adatta } = await import('../src/stile3d.js');
  const stile = {
    sources: { 'gdanav-percorso': { type: 'geojson', data: null } },
    layers: [
      { id: 'sfondo', type: 'background', paint: {} },
      { id: 'percorso-bordo', type: 'line', source: 'gdanav-percorso', paint: { 'line-width': 9 } },
      { id: 'percorso', type: 'line', source: 'gdanav-percorso', paint: { 'line-width': 6 } },
    ],
  };
  for (const notte of [false, true]) {
    const s = adatta(stile, { notte });
    assert.ok(s.sources[SORGENTE_RIPIEGO], 'la sorgente c’è');
    const strati = s.layers.filter((l) => l.source === SORGENTE_RIPIEGO);
    assert.equal(strati.length, 1, 'uno strato solo, anche con più strati del percorso');
    assert.equal(strati[0].minzoom, ZOOM, 'da lontano le strade le disegna la mappa');
    assert.match(strati[0].paint['line-color'], /^#[0-9a-f]{6}$/i);
    const i = s.layers.indexOf(strati[0]);
    const primoOltre = s.layers.findIndex((l) => l.source === OLTRE);
    assert.ok(i < primoOltre, 'sotto il percorso, non sopra');
  }
  // Coi nomi delle strade nello stile, la striscia sta subito prima: lo
  // strato 3D si infila lì, e il nastro del percorso (che è suo) le passa
  // sopra. Messa fra gli strati del percorso lo copriva: una strada grigia
  // senza la linea da seguire.
  const coiNomi = adatta({
    ...stile,
    layers: [stile.layers[0], { id: 'nomi-strade', type: 'symbol', source: 'gdanav-percorso', layout: {}, paint: {} }, ...stile.layers.slice(1)],
  });
  const ordine = coiNomi.layers.map((l) => l.id);
  assert.equal(ordine.indexOf('strada-ripiego') + 1, ordine.indexOf('nomi-strade'), 'subito sotto i nomi, dove entra il 3D');
  assert.equal(ordine.filter((id) => id === 'strada-ripiego').length, 1);
  // Senza il percorso nello stile, niente striscia.
  assert.equal(adatta({ sources: {}, layers: [] }).sources[SORGENTE_RIPIEGO], undefined);
});
