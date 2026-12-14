// La scena three.js: materiali, trame, le tessere costruite, il percorso
// all'altezza delle strade e l'auto rossa. Il disegno lo chiama lo strato
// di MapLibre (`principale.js`), con la sua telecamera.

import * as THREE from 'three';
import { mergeVertices } from 'three/examples/jsm/utils/BufferGeometryUtils.js';
import { generatore } from './caso.js';
import { pezziDelNastro } from './percorso.js';
import { Condivise } from './scorte.js';
import { CORDOLO_M } from './segnaletica.js';
import { CAMPATA, NASTRI, PERIODO_STRADA, PIANO, STILI_FACCIATA } from './tessera.js';
import { GIORNO, SOLE, glslColoreCoda, tavolozza } from './tavolozza.js';
import { CELLA_M, PASSO_M, celleVicine, copiaVicine, daRifare, perCelle, raggioVicino } from './vicino.js';


/**
 * La chioma di una latifoglia: una sfera un poco bitorzoluta (80 triangoli,
 * 20 quella piccola accanto) con le normali morbide; non l'icosaedro a facce piatte di prima.
 */
function chiomaMorbida(dettaglio = 1) {
  const g = new THREE.IcosahedronGeometry(1, dettaglio);
  g.deleteAttribute('normal');
  g.deleteAttribute('uv');
  const p = g.getAttribute('position');
  const v = new THREE.Vector3();
  for (let i = 0; i < p.count; i++) {
    v.fromBufferAttribute(p, i);
    // Bitorzoli fissi (dalla posizione, uguali per i vertici in comune).
    const k = 1 + 0.09 * Math.sin(v.x * 5.3 + v.y * 2.1) * Math.cos(v.z * 4.7 - v.x * 1.3);
    v.multiplyScalar(k);
    p.setXYZ(i, v.x, v.y, v.z);
  }
  // Le facce sono separate: si uniscono i vertici per avere le normali morbide.
  const unita = mergeVertices(g);
  unita.computeVertexNormals();
  return unita;
}

const tela = (w, h) => {
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  return c;
};

function trama(c, ripeti = true) {
  const t = new THREE.CanvasTexture(c);
  t.wrapS = t.wrapT = ripeti ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
  t.colorSpace = THREE.SRGBColorSpace;
  t.anisotropy = 4;
  t.generateMipmaps = true;
  return t;
}

// ─── Gli alberi dipinti ───────────────────────────────────────────────────
//
// «Lo vedo sempre a cartone, lo voglio realistico: gli alberi non sono
// così.» Le chiome erano solidi (icosaedri, poi sfere): da vicino sempre
// palline. Adesso ogni albero è un'immagine dipinta qui, una volta sola —
// migliaia di foglie a piccoli tocchi, la luce da sinistra in alto, l'ombra
// dentro e sotto la chioma, il tronco coi rami — su un rettangolo che guarda
// sempre la telecamera (ruota solo attorno al suo asse, come un albero vero).
// Quattro alberi diversi: tre latifoglie e un abete. Due triangoli l'uno.

/** Le celle dell'atlante: larghe e alte, in pixel. */
const CELLA_L = 256;
const CELLA_A = 344;

/** L'atlante degli alberi: tre latifoglie e un abete, uno accanto all'altro. */
function atlanteAlberi() {
  const c = tela(CELLA_L * 4, CELLA_A);
  const g = c.getContext('2d');
  dipingiLatifoglia(g, 0, generatore(11), ['#2c4a22', '#4c7034', '#7da24c', '#a9c56a'], 0.46, 0.4);
  dipingiLatifoglia(g, CELLA_L, generatore(23), ['#29431f', '#43682e', '#6f9442', '#9cba5c'], 0.42, 0.44);
  dipingiLatifoglia(g, CELLA_L * 2, generatore(37), ['#33461f', '#57702f', '#87a046', '#b7c66c'], 0.36, 0.5);
  dipingiAbete(g, CELLA_L * 3, generatore(51));
  const t = trama(c, false);
  t.anisotropy = 1;
  return t;
}

/** Un colore fra quelli di [scala] (dal più scuro al più chiaro), con [l] fra 0 e 1. */
function tono(scala, l, r) {
  const x = Math.max(0, Math.min(0.999, l)) * (scala.length - 1);
  const i = Math.floor(x);
  const a = rgbDi(scala[i]);
  const b = rgbDi(scala[i + 1]);
  const t = x - i;
  const n = (r() - 0.5) * 18;
  return `rgb(${[0, 1, 2].map((k) => Math.round(a[k] + (b[k] - a[k]) * t + n)).join(',')})`;
}

function rgbDi(esa) {
  const v = parseInt(esa.slice(1), 16);
  return [(v >> 16) & 255, (v >> 8) & 255, v & 255];
}

/** Il tronco e due rami, dal basso al [fino] (frazione dell'altezza dall'alto). */
function tronco(g, cx, r, fino, largo) {
  const base = CELLA_A - 2;
  const cima = CELLA_A * fino;
  const grad = g.createLinearGradient(cx - largo, 0, cx + largo, 0);
  grad.addColorStop(0, '#5a4636');
  grad.addColorStop(0.45, '#46372b');
  grad.addColorStop(1, '#2a211a');
  g.fillStyle = grad;
  g.beginPath();
  g.moveTo(cx - largo, base);
  g.lineTo(cx - largo * 0.45, cima);
  g.lineTo(cx + largo * 0.45, cima);
  g.lineTo(cx + largo, base);
  g.closePath();
  g.fill();
  g.strokeStyle = '#3a2d22';
  for (const lato of [-1, 1]) {
    g.lineWidth = largo * 0.5;
    g.beginPath();
    const y0 = cima + (base - cima) * (0.25 + r() * 0.15);
    g.moveTo(cx, y0);
    g.quadraticCurveTo(cx + lato * largo * 2, y0 - 20, cx + lato * largo * (3 + r() * 2), y0 - 45 - r() * 20);
    g.stroke();
  }
}

/**
 * Una latifoglia nella cella che parte da [x0]: la chioma fatta di grappoli
 * ([raggio] e [alto]: quanto è larga e dove sta il centro, in frazioni).
 */
function dipingiLatifoglia(g, x0, r, scala, raggio, alto) {
  const cx = x0 + CELLA_L / 2;
  tronco(g, cx, r, alto + 0.12, CELLA_L * 0.035);
  const cy = CELLA_A * alto;
  const rx = CELLA_L * raggio;
  const ry = CELLA_A * (alto - 0.03);
  // I grappoli: cerchi dentro l'ellisse della chioma.
  const grappoli = [];
  for (let i = 0; i < 26; i++) {
    const a = r() * Math.PI * 2;
    const d = Math.sqrt(r()) * 0.72;
    const gr = (0.22 + r() * 0.18) * rx;
    grappoli.push({ x: cx + Math.cos(a) * d * (rx - gr * 0.6), y: cy + Math.sin(a) * d * (ry - gr * 0.6), r: gr });
  }
  // Prima l'ombra dentro la chioma, poi le foglie: le più scure dietro.
  const tocchi = [];
  for (let i = 0; i < 2600; i++) {
    const q = grappoli[Math.floor(r() * grappoli.length)];
    const a = r() * Math.PI * 2;
    const d = Math.sqrt(r());
    const x = q.x + Math.cos(a) * d * q.r;
    const y = q.y + Math.sin(a) * d * q.r;
    // Luce: dal grappolo (sinistra in alto) e dalla chioma (in alto più luce).
    const lg = -((x - q.x) * 0.6 + (y - q.y) * 0.8) / q.r;
    const lc = 1 - (y - (cy - ry)) / (2 * ry);
    const l = 0.18 + 0.38 * (lg * 0.5 + 0.5) * d + 0.4 * lc + (r() - 0.5) * 0.18;
    tocchi.push({ x, y, l, s: 2.2 + r() * 3.6, a: r() * Math.PI });
  }
  tocchi.sort((p, q) => p.l - q.l);
  for (const t of tocchi) {
    g.fillStyle = tono(scala, t.l, r);
    g.beginPath();
    g.ellipse(t.x, t.y, t.s, t.s * 0.62, t.a, 0, Math.PI * 2);
    g.fill();
  }
}

/** Un abete: palchi di rami dal basso alla punta, più scuri dentro. */
function dipingiAbete(g, x0, r) {
  const cx = x0 + CELLA_L / 2;
  tronco(g, cx, r, 0.9, CELLA_L * 0.03);
  const scala = ['#1d3420', '#2c4a2c', '#3f6337', '#5f8148'];
  const cima = 6;
  const base = CELLA_A * 0.9;
  const tocchi = [];
  for (let i = 0; i < 2600; i++) {
    const t = Math.pow(r(), 0.8);
    const y = cima + t * (base - cima);
    // I palchi: la larghezza va a dente di sega, più larga in basso.
    const palco = (t * 7) % 1;
    const largo = CELLA_L * 0.44 * t * (0.72 + 0.28 * palco);
    const x = cx + (r() * 2 - 1) * largo;
    const lato = (cx - x) / Math.max(1, largo);
    const l = 0.15 + 0.35 * (1 - t) + 0.25 * (lato * 0.5 + 0.5) + 0.3 * palco + (r() - 0.5) * 0.15;
    tocchi.push({ x, y, l, s: 2 + r() * 3, a: r() * 0.6 - 0.3 });
  }
  tocchi.sort((p, q) => p.l - q.l);
  for (const t of tocchi) {
    g.fillStyle = tono(scala, t.l, r);
    g.beginPath();
    g.ellipse(t.x, t.y, t.s * 1.4, t.s * 0.55, t.a, 0, Math.PI * 2);
    g.fill();
  }
}

const VERTICE_ALBERO = `
#include <common>
#include <fog_pars_vertex>
uniform float uPrima;
uniform float uQuante;
varying vec2 vUv;
varying vec3 vTinta;
void main() {
  mat4 m = modelMatrix * instanceMatrix;
  vec3 base = (m * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
  float largo = length((m * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
  float alto = length((m * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
  // La destra della telecamera, in pianta: l'albero gira solo attorno al suo asse.
  vec2 d = vec2(viewMatrix[0][0], viewMatrix[1][0]);
  vec3 destra = vec3(d / max(length(d), 1e-6), 0.0);
  vec3 mondo = base + destra * position.x * largo + vec3(0.0, 0.0, position.y * alto);
  vec4 mvPosition = viewMatrix * vec4(mondo, 1.0);
  gl_Position = projectionMatrix * mvPosition;
  // Quale albero dell'atlante, e girato o no: dal posto, sempre lo stesso.
  float h = fract(sin(dot(floor(base.xy * 0.7), vec2(12.9898, 78.233))) * 43758.5453);
  float cella = uPrima + floor(h * uQuante);
  float u = fract(h * 7.0) < 0.5 ? uv.x : 1.0 - uv.x;
  vUv = vec2((cella + u) / 4.0, uv.y);
  #ifdef USE_INSTANCING_COLOR
    vTinta = instanceColor;
  #else
    vTinta = vec3(1.0);
  #endif
  #include <fog_vertex>
}`;

const FRAMMENTO_ALBERO = `
#include <common>
#include <fog_pars_fragment>
uniform sampler2D uAtlante;
uniform float uNotte;
varying vec2 vUv;
varying vec3 vTinta;
void main() {
  vec4 t = texture2D(uAtlante, vUv);
  if (t.a < 0.5) discard;
  vec3 c = t.rgb * vTinta * mix(1.0, 0.5, uNotte);
  gl_FragColor = vec4(c, 1.0);
  #include <colorspace_fragment>
  #include <fog_fragment>
}`;

/** Il materiale degli alberi dipinti: [prima] la prima cella, [quante] fra cui scegliere. */
function materialeAlberi(atlante, notte, prima, quante) {
  return new THREE.ShaderMaterial({
    uniforms: THREE.UniformsUtils.merge([
      THREE.UniformsLib.fog,
      { uAtlante: { value: null }, uNotte: { value: notte ? 1 : 0 }, uPrima: { value: prima }, uQuante: { value: quante } },
    ]),
    vertexShader: VERTICE_ALBERO,
    fragmentShader: FRAMMENTO_ALBERO,
    side: THREE.DoubleSide,
    fog: true,
  });
}

/** La trama d'asfalto di un tipo di strada, con le righe. */
function tramaStrada(nome, P, notte) {
  const ponte = nome.endsWith('-ponte');
  const tipo = nome === 'galleria' ? 'plain' : nome.replace('-ponte', '');
  const W = 128;
  const H = 512;
  const c = tela(W, H);
  const g = c.getContext('2d');
  const grande = tipo === 'motorway' || tipo === 'trunk' || tipo === 'ramp';
  g.fillStyle = ponte ? (grande ? P.asfaltoPonteGrande : P.asfaltoPonte) : grande ? P.asfaltoGrande : P.asfalto;
  // Le strade di servizio della vista «Corsie»: chiare (vedi `tipoDi` in tessera.js).
  if (tipo === 'servizio' && P.asfaltoServizio) g.fillStyle = P.asfaltoServizio;
  g.fillRect(0, 0, W, H);
  const r = generatore(tipo.length * 977);
  for (let i = 0; i < 2600; i++) {
    const v = (r() - 0.5) * (notte ? 14 : 22);
    const b = v > 0 ? 255 : 0;
    g.fillStyle = `rgba(${b},${b},${b},${Math.abs(v) / 255})`;
    g.fillRect(r() * W, r() * H, 1 + r() * 2, 1 + r() * 2);
  }
  if (tipo !== 'rail') {
    g.fillStyle = notte ? 'rgba(0,0,0,0.06)' : 'rgba(0,0,0,0.05)';
    for (const x of [0.25, 0.42, 0.58, 0.75]) g.fillRect(x * W - 4, 0, 8, H);
  }
  g.fillStyle = P.righe;
  const riga = (x, tratteggio, wpx = 3, pieno = 4.5, periodo = 12) => {
    if (!tratteggio) {
      g.fillRect(x * W - wpx / 2, 0, wpx, H);
      return;
    }
    for (let k = 0; k < PERIODO_STRADA / periodo; k++) {
      g.fillRect(x * W - wpx / 2, ((k * periodo) / PERIODO_STRADA) * H, wpx, (pieno / PERIODO_STRADA) * H);
    }
  };
  if (tipo === 'motorway') {
    riga(0.05, false);
    riga(0.95, false);
    riga(0.35, true);
    riga(0.65, true);
  } else if (tipo === 'trunk') {
    riga(0.05, false);
    riga(0.95, false);
    riga(0.5, true);
  } else if (tipo === 'ramp') {
    riga(0.07, false);
    riga(0.93, false);
  } else if (tipo === 'primary2') {
    riga(0.04, false, 2);
    riga(0.96, false, 2);
    riga(0.5, true, 3, 3, 6);
  } else if (tipo === 'primary1') {
    riga(0.05, false, 2);
    riga(0.95, false, 2);
    riga(0.5, true, 3, 3, 6);
  } else if (tipo === 'tertiary') {
    riga(0.5, true, 2, 3, 6);
  } else if (tipo === 'rail') {
    g.fillStyle = notte ? '#3b3a3d' : '#8e8781';
    g.fillRect(0, 0, W, H);
    for (let i = 0; i < 1600; i++) {
      g.fillStyle = `rgba(${r() < 0.5 ? '255,255,255' : '0,0,0'},${r() * 0.12})`;
      g.fillRect(r() * W, r() * H, 2, 2);
    }
    g.fillStyle = notte ? '#3d3530' : '#6e5c4e';
    for (let k = 0; k < 20; k++) g.fillRect(14, (k * H) / 20, W - 28, (H / 20) * 0.35);
    g.fillStyle = notte ? '#9aa0aa' : '#c8ccd2';
    g.fillRect(W * 0.3 - 2, 0, 4, H);
    g.fillRect(W * 0.7 - 2, 0, 4, H);
  }
  return trama(c);
}

/**
 * Le facciate: quattro campate per quattro piani; il giorno e le finestre
 * accese di notte. «Vedo gli edifici sempre uguali»: una sola trama per
 * tipo faceva una città di fotocopie. Ora ogni tipo ha i suoi modelli
 * ([variante], vedi `VARIANTI_FACCIATA`):
 *
 *  - residenziale 0: finestre con le persiane verdi aperte;
 *  - residenziale 1: portefinestre con i balconi e la ringhiera, persiane marroni;
 *  - residenziale 2: palazzo d'epoca, finestre con la cornice e il timpano,
 *    una fascia a ogni piano;
 *  - residenziale 3: anni '70, finestre a nastro e balconi continui;
 *  - uffici 0: vetrata a griglia; uffici 1: nastri di vetro e marcapiani;
 *  - industria: finestre alte a nastro.
 *
 * La trama è bianca dove c'è il muro: il colore lo dà l'edificio.
 */
function trameFacciata(stile, seme, variante = 0) {
  const N = 4;
  const CW = 64;
  const Wp = N * CW;
  const c = tela(Wp, Wp);
  const e = tela(Wp, Wp);
  const g = c.getContext('2d');
  const h = e.getContext('2d');
  g.fillStyle = '#ffffff';
  g.fillRect(0, 0, Wp, Wp);
  h.fillStyle = '#000';
  h.fillRect(0, 0, Wp, Wp);
  const r = generatore(seme + variante * 101);
  // L'intonaco: macchie leggere, più fitte in basso (lo sporco della strada).
  for (let i = 0; i < 3500; i++) {
    g.fillStyle = `rgba(0,0,0,${r() * 0.05})`;
    g.fillRect(r() * Wp, r() * Wp, 2 + r() * 3, 2 + r() * 3);
  }
  const caldi = ['#ffd27a', '#ffe0a3', '#fff1cf', '#ffc46b', '#cfe1ff'];
  const persiane = variante === 1 ? ['#6e4a33', '#7a5236', '#654330'] : ['#4d7550', '#557d57', '#466c4a'];
  const vetro = (x, y, w, hh, freddo = false) => {
    const tono = 40 + Math.floor(r() * 30);
    g.fillStyle = freddo ? `rgb(${tono + 95},${tono + 115},${tono + 135})` : `rgb(${tono},${tono + 8},${tono + 20})`;
    g.fillRect(x, y, w, hh);
    const gr = g.createLinearGradient(0, y, 0, y + hh);
    gr.addColorStop(0, 'rgba(255,255,255,0.28)');
    gr.addColorStop(1, 'rgba(255,255,255,0)');
    g.fillStyle = gr;
    g.fillRect(x, y, w, hh);
  };
  const anta = (x, y, w, hh) => {
    g.fillStyle = persiane[Math.floor(r() * persiane.length)];
    g.fillRect(x, y, w, hh);
    g.fillStyle = 'rgba(0,0,0,0.22)';
    for (let k = y + 3; k < y + hh - 1; k += 4) g.fillRect(x + 1, k, w - 2, 1);
  };
  for (let fy = 0; fy < N; fy++) {
    for (let bx = 0; bx < N; bx++) {
      const x0 = bx * CW;
      const y0 = fy * CW;
      let wx0;
      let wx1;
      let wy0;
      let wy1;
      if (stile === 'uffici' && variante === 1) {
        [wx0, wx1, wy0, wy1] = [0, 64, 8, 42];
        vetro(x0, y0 + wy0, CW, wy1 - wy0, true);
        g.fillStyle = 'rgba(210,218,226,0.95)';
        g.fillRect(x0 + 31, y0 + wy0, 2, wy1 - wy0);
        g.fillStyle = 'rgba(0,0,0,0.16)';
        g.fillRect(x0, y0 + wy1, CW, 3);
      } else if (stile === 'uffici') {
        [wx0, wx1, wy0, wy1] = [3, 61, 10, 52];
        vetro(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0, true);
        g.strokeStyle = 'rgba(255,255,255,0.9)';
        g.lineWidth = 2;
        g.strokeRect(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0);
        g.fillStyle = 'rgba(220,225,230,0.9)';
        g.fillRect(x0 + 31, y0 + wy0, 2, wy1 - wy0);
      } else if (stile === 'industria') {
        [wx0, wx1, wy0, wy1] = [0, 64, 14, 30];
        if (fy % 2) {
          g.fillStyle = 'rgba(0,0,0,0.10)';
          g.fillRect(x0 + 31, y0, 2, CW);
          continue;
        }
        vetro(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0);
      } else if (variante === 1) {
        // Portafinestra, balcone e ringhiera.
        [wx0, wx1, wy0, wy1] = [23, 41, 8, 58];
        vetro(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0);
        anta(x0 + wx0 - 9, y0 + wy0, 8, wy1 - wy0);
        anta(x0 + wx1 + 1, y0 + wy0, 8, wy1 - wy0);
        g.fillStyle = 'rgba(0,0,0,0.38)';
        g.fillRect(x0 + 8, y0 + 59, 48, 4);
        g.fillStyle = 'rgba(40,40,40,0.75)';
        g.fillRect(x0 + 8, y0 + 44, 48, 2);
        for (let k = x0 + 9; k < x0 + 56; k += 4) g.fillRect(k, y0 + 44, 1, 15);
      } else if (variante === 2) {
        // Palazzo d'epoca: cornice, timpano, fascia al piano.
        [wx0, wx1, wy0, wy1] = [21, 43, 16, 52];
        g.fillStyle = 'rgba(0,0,0,0.13)';
        g.fillRect(x0 + wx0 - 4, y0 + wy0 - 4, wx1 - wx0 + 8, wy1 - wy0 + 8);
        g.fillStyle = '#ffffff';
        g.fillRect(x0 + wx0 - 2, y0 + wy0 - 2, wx1 - wx0 + 4, wy1 - wy0 + 4);
        vetro(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0);
        g.fillStyle = 'rgba(0,0,0,0.3)';
        g.fillRect(x0 + wx0 - 5, y0 + wy0 - 8, wx1 - wx0 + 10, 3);
        g.fillRect(x0 + wx0 - 3, y0 + wy1 + 3, wx1 - wx0 + 6, 3);
        g.fillStyle = 'rgba(0,0,0,0.12)';
        g.fillRect(x0, y0 + 61, CW, 3);
      } else if (variante === 3) {
        // Anni '70: finestra larga e balcone continuo col parapetto pieno.
        [wx0, wx1, wy0, wy1] = [6, 58, 12, 38];
        vetro(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0);
        g.fillStyle = 'rgba(255,255,255,0.85)';
        g.fillRect(x0 + 31, y0 + wy0, 2, wy1 - wy0);
        g.fillStyle = 'rgba(0,0,0,0.2)';
        g.fillRect(x0, y0 + 42, CW, 18);
        g.fillStyle = 'rgba(0,0,0,0.4)';
        g.fillRect(x0, y0 + 60, CW, 4);
      } else {
        // Finestre con le persiane aperte e il davanzale.
        [wx0, wx1, wy0, wy1] = [22, 42, 12, 50];
        vetro(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0);
        if (r() < 0.85) {
          anta(x0 + wx0 - 10, y0 + wy0, 9, wy1 - wy0);
          anta(x0 + wx1 + 1, y0 + wy0, 9, wy1 - wy0);
        } else anta(x0 + wx0, y0 + wy0, wx1 - wx0, wy1 - wy0);
        g.fillStyle = 'rgba(0,0,0,0.3)';
        g.fillRect(x0 + wx0 - 3, y0 + wy1, wx1 - wx0 + 6, 3);
      }
      const accesa = r() < (stile === 'industria' ? 0.25 : stile === 'uffici' ? 0.45 : 0.42);
      if (accesa) {
        h.fillStyle = caldi[Math.floor(r() * caldi.length)];
        h.globalAlpha = 0.55 + r() * 0.45;
        h.fillRect(x0 + wx0 + 1, y0 + wy0 + 1, wx1 - wx0 - 2, wy1 - wy0 - 2);
        h.globalAlpha = 1;
        if (stile === 'residenziale' && r() < 0.5) {
          h.fillStyle = 'rgba(0,0,0,0.6)';
          h.fillRect(x0 + wx0 + 1, y0 + wy0 + 1, wx1 - wx0 - 2, (wy1 - wy0) * (0.2 + r() * 0.5));
        }
      }
    }
  }
  g.fillStyle = 'rgba(0,0,0,0.06)';
  for (let fy = 0; fy < N; fy++) g.fillRect(0, fy * CW, Wp, 3);
  return [trama(c), trama(e)];
}

/** Il bit dello stencil delle ombre a terra (vedi `Scena.materiali`). */
export const BIT_OMBRA = 0x80;
/** E quello del buio in più sotto i ponti. */
export const BIT_OMBRA_PONTE = 0x40;
/**
 * La spinta in profondità che cresce con l'inclinazione
 * (`polygonOffsetFactor`), per l'asfalto e per le linee che gli stanno sopra:
 * nessuna (vedi `materiali`).
 */
const SPINTA_DI_SBIECO = 0;
/**
 * Quanto si vede di un ponte (o di un pilone) fra la telecamera e l'auto
 * (anche nella vista di sempre): tre pixel su sedici (vedi [Scena.tagliaSopra]).
 * Erano cinque: sopra la strada restava una fascia chiara che si leggeva
 * come un'altra strada.
 */
export const COPERTURA_FANTASMA = 0.15;
/**
 * Il tubo del fantasma attorno alla linea fra la telecamera e l'auto: il
 * raggio (questa parte della distanza fra le due, fra un minimo e un massimo
 * in metri) e fin dove, oltre il raggio, il ponte torna pieno.
 *
 * Era largo fino a venticinque metri: diventavano fantasmi anche il
 * viadotto accanto e i parapetti delle rampe vicine, che non coprono né
 * l'auto né la strada davanti, e accanto alla corsia correvano fasce di
 * puntini. Fantasma è solo quello che sta davvero fra l'occhio e l'auto (la
 * sua carreggiata, più o meno); il resto del ponte resta un ponte.
 */
export const TUBO_FANTASMA = { parte: 0.12, minimo: 5, massimo: 8, sfumato: 1.25 };
/**
 * Fin dove un parapetto, una spalla o un muro stanno «alla quota dell'auto»
 * (metri sopra di lei): fin lì restano pieni, più in alto sono fantasmi.
 */
const ALTO_COME_L_AUTO_M = 1.6;

/** Una geometria three.js dai dati del lavoratore. */
function geometria(d, notte) {
  const g = new THREE.BufferGeometry();
  g.setAttribute('position', new THREE.BufferAttribute(d.posizioni, 3));
  g.setAttribute('normal', new THREE.BufferAttribute(d.normali, 3, true));
  if (d.uv) g.setAttribute('uv', new THREE.BufferAttribute(d.uv, 2));
  if (d.colori) {
    g.userData.colori = [new THREE.BufferAttribute(d.colori, 3, true), new THREE.BufferAttribute(d.coloriNotte, 3, true)];
    g.setAttribute('color', g.userData.colori[notte ? 1 : 0]);
  }
  g.setIndex(new THREE.BufferAttribute(d.indici, 1));
  g.computeBoundingSphere();
  return g;
}

/**
 * Una geometria che si disegna solo vicino (righe e frecce delle corsie,
 * vedi `vicino.js`): i triangoli ordinati per celle, e un indice che si
 * riscrive con quelli delle celle vicine ([Scena.segnaleticaVicina]). Finché
 * non si sa dov'è l'auto non disegna niente. [k]: i metri di un'unità della
 * geometria (la scala della tessera).
 */
function soloVicino(g, k) {
  const ordinata = perCelle(g.attributes.position.array, g.index.array, CELLA_M / k);
  const indice = new THREE.BufferAttribute(new g.index.array.constructor(ordinata.indici.length), 1);
  indice.setUsage(THREE.DynamicDrawUsage);
  g.setIndex(indice);
  g.setDrawRange(0, 0);
  return { geometria: g, ordinata, firma: null };
}

/**
 * Le lastre dei marciapiedi, disegnate dalla scheda grafica con le uv (`u`
 * i metri dal bordo della strada, `v` quelli lungo la via): la fascia chiara
 * del cordolo con lo spigolo scuro verso l'asfalto, poi le lastre di
 * [LASTRA_M] con le fughe sottili e il tono che cambia appena dall'una
 * all'altra. Da lontano le fughe e i toni sfumano (sotto qualche pixel per
 * lastra farebbero solo sfarfallio). Poi i colori dei vertici: la faccia
 * in ombra, gli scivoli.
 */
const LASTRA_M = 1.0;
const FRAMMENTO_LASTRE = `
{
  vec2 q = vLastre;
  float fx = max(fwidth(q.x), 1e-4);
  float cordolo = 1.0 - smoothstep(${CORDOLO_M.toFixed(2)} - fx, ${CORDOLO_M.toFixed(2)} + fx, q.x);
  diffuseColor.rgb = mix(diffuseColor.rgb, uCordolo, cordolo);
  vec2 l = vec2((q.x - ${CORDOLO_M.toFixed(2)}) / ${LASTRA_M.toFixed(2)}, q.y / ${LASTRA_M.toFixed(2)});
  vec2 fl = max(fwidth(l), vec2(1e-4));
  vec2 d = abs(fract(l + 0.5) - 0.5);
  vec2 sp = vec2(0.03 / ${LASTRA_M.toFixed(2)});
  vec2 vicino = clamp(1.0 - (fl - 0.1) * 5.0, 0.0, 1.0);
  vec2 linee = (1.0 - smoothstep(sp, sp + fl, d)) * vicino;
  // Le fughe lungo la via solo fra le lastre (dal cordolo in là).
  float fuga = max(linee.y, linee.x * step(${CORDOLO_M.toFixed(2)} - fx, q.x));
  vec2 h2 = fract(floor(l) * vec2(0.1031, 0.1030));
  h2 += dot(h2, h2.yx + 33.33);
  float tono = 1.0 + (fract((h2.x + h2.y) * h2.x) - 0.5) * 0.08 * vicino.x * vicino.y * (1.0 - cordolo);
  // Lo spigolo del cordolo, verso la strada.
  float spigolo = 1.0 - smoothstep(0.0, 0.05 + fx, q.x);
  diffuseColor.rgb *= tono * (1.0 - 0.13 * fuga) * (1.0 - 0.4 * spigolo);
}
#include <color_fragment>`;

function materialeMarciapiedi(P, notte) {
  // Un poco di luce propria: di notte (le luci sono basse) il marciapiede
  // resterebbe del colore del suolo, e la sera non si vedrebbe.
  const luce = notte ? 0.55 : 0.12;
  const m = new THREE.MeshLambertMaterial({ color: P.marciapiede, vertexColors: true, side: THREE.DoubleSide, polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -2 });
  const cordolo = colore(P.cordolo);
  m.onBeforeCompile = (sh) => {
    sh.uniforms.uCordolo = { value: cordolo };
    sh.vertexShader = sh.vertexShader
      .replace('#include <common>', `#include <common>
        varying vec2 vLastre;`)
      .replace('#include <begin_vertex>', `#include <begin_vertex>
        vLastre = uv;`);
    sh.fragmentShader = sh.fragmentShader
      .replace('#include <common>', `#include <common>
        uniform vec3 uCordolo;
        varying vec2 vLastre;`)
      .replace('#include <color_fragment>', FRAMMENTO_LASTRE)
      .replace('#include <emissivemap_fragment>', `#include <emissivemap_fragment>
        totalEmissiveRadiance += diffuseColor.rgb * ${luce.toFixed(2)};`);
  };
  m.customProgramCacheKey = () => 'marciapiedi-lastre-' + luce;
  return m;
}

function istanze(geo, materiale, matrici, colori) {
  const n = matrici.length / 16;
  const m = new THREE.InstancedMesh(geo, materiale, n);
  m.instanceMatrix = new THREE.InstancedBufferAttribute(matrici, 16);
  if (colori) m.instanceColor = new THREE.InstancedBufferAttribute(Float32Array.from(colori, (v) => v / 255), 3);
  m.computeBoundingSphere();
  return m;
}

const VERTICE_NASTRO = `
attribute float livello;
uniform float uAlza;
varying vec2 vUv;
varying float vLivello;
void main() {
  vUv = uv;
  vLivello = livello;
  // Prima la vista, poi la prospettiva (come i materiali di three.js): il
  // prodotto delle due matrici, fatto qui con sette cifre, perdeva precisione.
  gl_Position = projectionMatrix * (modelViewMatrix * vec4(position.xy, position.z + uAlza, 1.0));
}`;

/** Il nastro del percorso: celeste, bordo blu, frecce bianche, la coda in mezzo. */
const FRAMMENTO_NASTRO = `
uniform vec3 uCore;
uniform vec3 uBordo;
uniform float uLargo;
uniform float uPasso;
uniform float uNotte;
uniform float uInizio;
uniform float uFrecce;
uniform float uOpacita;
uniform float uSotto;
uniform float uFine;
uniform float uScala;
varying vec2 vUv;
varying float vLivello;
void main() {
  // [uScala] stringe il nastro (la strada fatta, più stretta, sul nastro del percorso).
  float e = abs(vUv.x - 0.5) * 2.0 * uScala;
  // In galleria (+10): il percorso si vede «dentro», più tenue e tratteggiato.
  float galleria = vLivello > 9.5 ? 1.0 : 0.0;
  float livello = vLivello - galleria * 10.0;
  vec3 c = mix(uCore, uBordo, smoothstep(0.70, 0.80, e));
  c = mix(c, vec3(1.0), 0.18 * (1.0 - smoothstep(0.0, 0.45, e)));
  // La coda: una striscia in mezzo, il celeste ai lati (come in stile.dart).
  if (livello > 0.5) {
    vec3 coda = livello < 1.5 ? vec3(0.976, 0.659, 0.145) : livello < 2.5 ? vec3(0.937, 0.424, 0.0) : livello < 3.5 ? vec3(0.827, 0.184, 0.184) : vec3(0.482, 0.122, 0.122);
    c = mix(c, coda, 1.0 - smoothstep(0.46, 0.52, e));
  }
  float w = abs(vUv.x - 0.5) * uLargo;
  // La punta in avanti: in mezzo più avanti, ai lati più indietro («le frecce
  // sul percorso sono al contrario»: era la punta indietro).
  float t = fract((vUv.y + w * 1.1) / uPasso);
  float chev = (1.0 - smoothstep(0.0, 0.06, abs(t - 0.06) - 0.03)) * (1.0 - smoothstep(0.50, 0.56, e)) * uFrecce * (1.0 - uSotto);
  c = mix(c, vec3(1.0), chev * 0.92);
  float a = 1.0 - smoothstep(0.93, 1.0, e);
  a *= smoothstep(uInizio, uInizio + 6.0, vUv.y);
  a *= 1.0 - smoothstep(uFine - 3.0, uFine, vUv.y);
  // In galleria quasi piena, con un tratteggio leggero: «rendi più visibile la
  // linea nelle gallerie» (prima metà tenue, a strisce).
  a *= mix(1.0, 0.82 + 0.18 * step(0.5, fract(vUv.y / 8.0)), galleria);
  // Il tratto coperto (sotto un cavalcavia, dietro un palazzo): tratteggiato
  // e senza frecce, così si capisce che passa sotto e non sopra.
  a *= mix(1.0, 0.1 + 0.9 * step(0.5, fract(vUv.y / 6.0)), uSotto);
  gl_FragColor = vec4(c * (1.0 + 0.35 * uNotte), a * 0.97 * uOpacita);
  #include <colorspace_fragment>
}`;

/**
 * La vista «Corsie»: il percorso è una fascia verde sulla corsia da tenere,
 * trasparente perché sotto si vedano le righe e le frecce dipinte, più
 * chiara nel mezzo, con delle punte tenui che dicono il verso.
 */
const FRAMMENTO_CORSIA = `
uniform vec3 uCore;
uniform vec3 uBordo;
uniform float uNotte;
uniform float uInizio;
uniform float uFine;
uniform float uOpacita;
varying vec2 vUv;
varying float vLivello;
void main() {
  float e = abs(vUv.x - 0.5) * 2.0;
  // Il traffico sulla corsia, come le mappe delle corsie: dove c'è coda la
  // fascia prende il colore della coda (1 rallenta, 2 lento, 3 fermo, 4
  // chiuso), coi colori della linea del traffico; +10 in galleria.
  float livello = vLivello > 9.5 ? vLivello - 10.0 : vLivello;
  vec3 core = uCore;
  vec3 bordo = uBordo;
  if (livello > 0.5) {
    core = ${glslColoreCoda()};
    bordo = core * 0.7;
  }
  /* «Sulla strada nera la traccia della navigazione è poco visibile, sarebbe
   * meglio più chiara.» Il verde mezzo trasparente, col bordo verde scuro,
   * sull'asfalto blu notte diventava un verde spento, e in mezzo (schiarito
   * col bianco) grigio. Adesso il verde è più acceso e più pieno, e lungo i
   * due lati corre una riga chiara e luminosa che la stacca dall'asfalto; in
   * mezzo resta trasparente quanto basta per leggere le frecce dipinte, e la
   * riga sta dentro la corsia, lontana dalle righe bianche. */
  vec3 c = mix(mix(core, vec3(1.0), 0.18), core, smoothstep(0.0, 0.7, e));
  float riga = smoothstep(0.7, 0.78, e) * (1.0 - smoothstep(0.9, 0.97, e));
  c = mix(c, mix(core, vec3(1.0), 0.55), riga);
  c = mix(c, bordo, smoothstep(0.95, 1.0, e) * 0.5);
  // Trasparente in mezzo: sotto si leggono le frecce dipinte sulla corsia.
  float a = mix(0.6, 0.74, smoothstep(0.2, 0.7, e));
  a = mix(a, 0.95, riga) * (1.0 - smoothstep(0.95, 1.0, e));
  // Le punte in avanti: in mezzo più avanti, ai lati più indietro.
  float t = fract((vUv.y + abs(vUv.x - 0.5) * 2.4) / 13.0);
  float chev = (1.0 - smoothstep(0.0, 0.03, abs(t - 0.06) - 0.022)) * (1.0 - smoothstep(0.55, 0.72, e));
  c = mix(c, vec3(1.0), chev * 0.6);
  a = mix(a, 0.9, chev * 0.5);
  a *= smoothstep(uInizio, uInizio + 5.0, vUv.y);
  a *= 1.0 - smoothstep(uFine - 3.0, uFine, vUv.y);
  // In galleria (un sottopasso) la strada non si vede: piena, la fascia
  // correva sul prato e sui tornanti del sottopasso, a zig zag («ancora tutto
  // sbagliato»). Come nella vista di sempre: tenue e tratteggiata, senza punte,
  // così si capisce che passa sotto.
  // (Non troppo tenue: adesso sotto ha la strada del sottopasso, scura, e
  // su quella a un quarto di opacità non si leggeva più.)
  float sotto = step(9.5, vLivello);
  c = mix(c, mix(core, vec3(1.0), 0.2), sotto * chev);
  a *= mix(1.0, (0.5 + 0.5 * step(0.5, fract(vUv.y / 6.0))) * 0.8, sotto);
  gl_FragColor = vec4(c * (1.06 + 0.25 * uNotte), a * uOpacita);
  #include <colorspace_fragment>
}`;

const FRAMMENTO_ALONE = `
uniform vec3 uCore;
uniform float uNotte;
uniform float uInizio;
varying vec2 vUv;
varying float vLivello;
void main() {
  float e = abs(vUv.x - 0.5) * 2.0;
  float a = exp(-e * e * 5.0) * (uNotte > 0.5 ? 0.55 : 0.28);
  a *= smoothstep(uInizio, uInizio + 10.0, vUv.y);
  gl_FragColor = vec4(uCore * (uNotte > 0.5 ? 1.2 : 1.0), a);
  #include <colorspace_fragment>
}`;

const FRAMMENTO_FRECCIA = `
varying vec2 vUv;
varying float vLivello;
void main() {
  float e = abs(vUv.x - 0.5) * 2.0;
  vec3 c = mix(vec3(1.0), vec3(0.043, 0.235, 0.47), step(0.62, e));
  gl_FragColor = vec4(c, 1.0);
  #include <colorspace_fragment>
}`;

const FRAMMENTO_CODA = `
uniform float uNotte;
varying vec2 vUv;
varying float vLivello;
void main() {
  float e = abs(vUv.x - 0.5) * 2.0;
  // 1 rallenta, 2-3 fermo; 4 strada chiusa (bordeaux) e 5 lavori (arancio),
  // gli eventi di TomTom: a tratti col bianco, come una transenna.
  vec3 c = vLivello < 1.5 ? vec3(0.961, 0.651, 0.137) : vLivello < 3.5 ? vec3(0.898, 0.188, 0.165) : vLivello < 4.5 ? vec3(0.600, 0.090, 0.090) : vec3(0.976, 0.451, 0.086);
  if (vLivello > 3.5) c = mix(vec3(1.0), c, step(0.42, fract(vUv.y / 5.0)));
  float a = (1.0 - smoothstep(0.75, 1.0, e)) * 0.92;
  gl_FragColor = vec4(c * (1.0 + 0.2 * uNotte), a);
  #include <colorspace_fragment>
}`;

/**
 * Il traffico della vista «Corsie»: una tinta della corsia, sull'asfalto,
 * come la fascia del percorso (vedi `traffico.js`). «Le linee del traffico
 * non mi piacciono»: erano strisce strette e piene, scure ai lati
 * sull'asfalto blu notte, da mappa piatta. Adesso la metà della carreggiata
 * col colore della coda, trasparente quanto basta per leggere le righe e
 * le frecce dipinte, con una riga chiara lungo i due lati (dentro le righe
 * bianche) e i capi sfumati. [vUv.y]: i metri dal capo più vicino (più
 * mille dove la tinta continua nella via dopo: lì non sfuma).
 * 1 rallenta, 2-3 fermo, 4 strada chiusa, 5 lavori: questi due a tratti
 * col bianco, come una transenna.
 */
const FRAMMENTO_TRAFFICO_CORSIA = `
uniform float uNotte;
varying vec2 vUv;
varying float vLivello;
void main() {
  float e = abs(vUv.x - 0.5) * 2.0;
  float livello = vLivello;
  vec3 core = livello > 4.5 ? vec3(0.976, 0.451, 0.086) : ${glslColoreCoda()};
  vec3 c = mix(mix(core, vec3(1.0), 0.14), core, smoothstep(0.0, 0.7, e));
  float riga = smoothstep(0.74, 0.82, e) * (1.0 - smoothstep(0.9, 0.97, e));
  c = mix(c, mix(core, vec3(1.0), 0.45), riga);
  float transenna = step(3.5, livello) * (1.0 - step(0.45, fract(vUv.y / 4.0)));
  c = mix(c, vec3(1.0), transenna * 0.8);
  float a = mix(0.52, 0.64, smoothstep(0.2, 0.7, e));
  a = mix(a, 0.9, riga) * (1.0 - smoothstep(0.95, 1.0, e));
  a *= smoothstep(0.0, 3.0, vUv.y);
  gl_FragColor = vec4(c * (1.04 + 0.22 * uNotte), a);
  #include <colorspace_fragment>
}`;

/** Il colore da «#rrggbb» per three.js. */
const colore = (h) => new THREE.Color(h);

export class Scena {
  constructor() {
    this.scena = new THREE.Scene();
    this.mondo = new THREE.Group();
    this.scena.add(this.mondo);
    this.tessere = new Map();
    this.notte = null;
    /** La vista «Corsie» (vedi [impostaCorsie]). */
    this.corsie = false;
    this.emisferica = new THREE.HemisphereLight(0xdbe8ff, 0x8d917f, 1.35);
    this.sole = new THREE.DirectionalLight(0xfff0d8, 2.3);
    const az = (SOLE.azimut * Math.PI) / 180;
    const el = (SOLE.altezza * Math.PI) / 180;
    this.sole.position.set(Math.sin(az) * Math.cos(el), Math.cos(az) * Math.cos(el), Math.sin(el));
    // Le luci valgono anche per lo strato dell'auto (livello 1, sopra i nomi).
    this.emisferica.layers.enableAll();
    this.sole.layers.enableAll();
    this.scena.add(this.emisferica, this.sole);
    this.scena.fog = new THREE.Fog(0xe2eaf1, 400, 3000);
    // La foschia lontana sopra il suolo di MapLibre.
    this.materialeFoschia = new THREE.ShaderMaterial({
      uniforms: { uColor: { value: colore('#e2eaf1') }, uNear: { value: 1 }, uFar: { value: 2 } },
      transparent: true,
      depthWrite: false,
      vertexShader: 'varying float vD; void main(){ vec4 mv = modelViewMatrix*vec4(position,1.0); vD = -mv.z; gl_Position = projectionMatrix*mv; }',
      fragmentShader: `uniform vec3 uColor; uniform float uNear; uniform float uFar; varying float vD; void main(){ float f = smoothstep(uNear,uFar,vD); gl_FragColor = vec4(uColor, f*0.95);
#include <colorspace_fragment>
}`,
    });
    this.foschia = new THREE.Mesh(new THREE.PlaneGeometry(60000, 60000), this.materialeFoschia);
    this.foschia.position.z = 0.01;
    this.foschia.renderOrder = -10;
    this.foschia.frustumCulled = false;
    this.scena.add(this.foschia);
    // Le geometrie delle istanze, uguali per tutte le tessere.
    const fusto = new THREE.CylinderGeometry(0.75, 0.85, 1, 12, 1, true);
    fusto.rotateX(Math.PI / 2);
    fusto.translate(0, 0, 0.5);
    const capitello = new THREE.BoxGeometry(1, 1, 1);
    capitello.translate(0, 0, 0.5);
    const tronco = new THREE.CylinderGeometry(0.13, 0.2, 1, 5, 1, true);
    tronco.rotateX(Math.PI / 2);
    tronco.translate(0, 0, 0.5);
    const cono = new THREE.ConeGeometry(1, 1, 7, 1, true);
    cono.rotateX(Math.PI / 2);
    cono.translate(0, 0, 0.5);
    const palo = new THREE.CylinderGeometry(0.09, 0.13, 1, 6, 1, true);
    palo.rotateX(Math.PI / 2);
    palo.translate(0, 0, 0.5);
    this.geo = {
      fusto,
      capitello,
      tronco,
      // Il rettangolo di un albero dipinto: largo 1, da terra (0) alla cima (1).
      albero: (() => {
        const q = new THREE.PlaneGeometry(1, 1);
        q.translate(0, 0.5, 0);
        return q;
      })(),
      chioma: chiomaMorbida(),
      // La chioma piccola accanto: meno triangoli, morbida uguale.
      chioma2: chiomaMorbida(0),
      cono,
      palo,
      testa: new THREE.BoxGeometry(1, 1, 1),
      pozza: new THREE.PlaneGeometry(1, 1),
    };
    this.uniformiPercorso = {
      uCore: { value: colore(GIORNO.percorso) },
      uBordo: { value: colore(GIORNO.percorsoBordo) },
      uLargo: { value: 4.6 },
      uPasso: { value: 16 },
      uNotte: { value: 0 },
      uInizio: { value: -1e9 },
      uFrecce: { value: 1 },
      uOpacita: { value: 1 },
      uSotto: { value: 0 },
      uFine: { value: 1e9 },
      uScala: { value: 1 },
    };
    // Il «fantasma» del percorso: lo stesso nastro, disegnato solo dove
    // qualcosa ci sta davanti (un cavalcavia, un edificio), tenue e
    // tratteggiato. Quasi pieno (85%) sembrava passare sopra il ponte: «la
    // linea non può salire sul ponte se la strada è sotto».
    this.uniformiFantasma = { ...this.uniformiPercorso, uInizio: { value: -1e9 }, uOpacita: { value: 0.32 }, uSotto: { value: 1 } };
    // Le strade e i ponti sopra l'auto, fra lei e la telecamera (vedi [tagliaSopra]).
    // [uRaggioAuto]: quanto è grande l'auto sullo schermo (come `uAutoSchermo`).
    this.uniformiTaglio = { uAutoTaglio: { value: new THREE.Vector3(0, 0, 1e9) }, uOcchioTaglio: { value: new THREE.Vector3() }, uRaggioAuto: { value: 0.12 } };
    // Gli edifici di vetro attorno all'auto (vedi [vetroVicino]).
    this.uniformiEdifici = {
      uAuto: { value: new THREE.Vector2(1e9, 1e9) },
      uDir: { value: new THREE.Vector2(1, 0) },
      // Dov'è l'auto sullo schermo (coordinate -1..1 e profondità), e lo schermo in pixel.
      uAutoSchermo: { value: new THREE.Vector3(0, -2, -1) },
      uSchermo: { value: new THREE.Vector2(1, 1) },
      uFinestreTenui: { value: 0.45 },
      // Un po' di luce propria sui tetti di giorno: chiari come da sopra.
      uLuceTetti: { value: 0.12 },
    };
    this.uniformiRisparmio = {
      uCore: { value: colore('#4ADE80') },
      uBordo: { value: colore('#166534') },
      uLargo: { value: 4 },
      uPasso: { value: 16 },
      uNotte: { value: 0 },
      uInizio: { value: -1e9 },
      uFrecce: { value: 0 },
      uOpacita: { value: 1 },
      uSotto: { value: 0 },
      uFine: { value: 1e9 },
      uScala: { value: 1 },
    };
    this.uniformiFatto = {
      uCore: { value: colore('#7f9fc9') },
      uBordo: { value: colore('#4f6f99') },
      uLargo: { value: 3.6 },
      uPasso: { value: 16 },
      uNotte: { value: 0 },
      uInizio: { value: -1e9 },
      uFrecce: { value: 0 },
      uOpacita: { value: 0.85 },
      uSotto: { value: 0 },
      uFine: { value: 1e9 },
      uScala: { value: 1 },
    };
    // La strada fatta fino all'auto: il nastro del percorso, dietro l'auto,
    // coi colori della strada fatta. «La striscia del percorso passato si
    // ridisegna dopo e non è continua»: la traccia arriva dall'app ogni tre
    // secondi (in autostrada cento metri), e fra la sua fine e l'auto restava
    // un vuoto che si chiudeva a salti. Qui [uInizio] è dove finisce la
    // traccia e [uFine] l'auto, a ogni fotogramma.
    this.uniformiFattoVicino = { ...this.uniformiFatto, uInizio: { value: 1e9 }, uFine: { value: -1e9 }, uScala: { value: 4.6 / 3.6 } };
    this.nastri = {};
    /* Di quanto i nastri (percorso, strada fatta, code, freccia) stanno più
     * su del solito, in metri: zero da vicino, di più guardando da lontano
     * (vedi [alzataDeiNastri]). Lo decide `principale.js` a ogni fotogramma. */
    this.uAlza = { value: 0 };
    this.colorAuto = '#d62a26';
    this.impostaNotte(false);
  }

  /** Giorno o notte: luci, nebbia, materiali, colori degli edifici. */
  impostaNotte(notte) {
    if (this.notte === notte) return;
    this.notte = notte;
    this.aggiornaAspetto();
  }

  /**
   * La vista «Corsie» (sì o no): i colori chiari, gli edifici bianchi,
   * l'asfalto blu notte, la fascia verde del percorso. Spenta, tutto torna
   * com'era nel 3D aumentato.
   */
  impostaCorsie(si) {
    if (this.corsie === si) return;
    this.corsie = si;
    if (this.notte !== null) this.aggiornaAspetto();
  }

  /** Luci, nebbia, materiali e colori, per la notte e la vista di adesso. */
  aggiornaAspetto() {
    const notte = this.notte;
    const corsie = this.corsie;
    const P = tavolozza(notte, corsie);
    this.P = P;
    // Di notte le finestre accese restano tutte; nella vista «Corsie» di
    // giorno quasi niente finestre (gli edifici sono forme bianche).
    this.uniformiEdifici.uFinestreTenui.value = notte ? 0 : corsie ? 0.9 : 0.45;
    this.uniformiEdifici.uLuceTetti.value = notte ? 0 : corsie ? 0.3 : 0.12;
    this.emisferica.color.set(notte ? 0x4a5d8c : 0xdbe8ff);
    this.emisferica.groundColor.set(notte ? 0x141a26 : corsie ? 0xd6d9de : 0xc4bcae);
    this.emisferica.intensity = notte ? 0.75 : corsie ? 1.7 : 1.35;
    this.sole.color.set(notte ? 0x9db2ff : corsie ? 0xffffff : 0xfff0d8);
    this.sole.intensity = notte ? 0.5 : corsie ? 1.7 : 2.3;
    this.scena.fog.color.set(P.nebbia);
    this.materialeFoschia.uniforms.uColor.value.set(P.nebbia);
    for (const u of [this.uniformiPercorso, this.uniformiRisparmio]) u.uNotte.value = notte ? 1 : 0;
    this.uniformiPercorso.uCore.value.set(P.percorso);
    this.uniformiPercorso.uBordo.value.set(P.percorsoBordo);
    const vecchi = this.mat;
    this.mat = this.materiali(notte, P);
    this.rivestiNastri();
    // Le tessere già costruite: materiali nuovi, colori della notte o del giorno.
    for (const t of this.tessere.values()) this.vestiTessera(t);
    // I materiali di prima e le loro trame (asfalto, facciate, ombre, luci):
    // `dispose()` del materiale non libera le trame, che restavano nella
    // scheda grafica a ogni giorno ↔ notte. L'atlante degli alberi no: è lo
    // stesso per giorno e notte.
    if (vecchi) {
      for (const m of Object.values(vecchi)) {
        for (const t of [m.map, m.emissiveMap, m.alphaMap]) if (t && t !== this.atlanteAlberi) t.dispose();
        m.dispose?.();
      }
    }
    if (this.auto) this.creaAuto(this.colorAuto);
  }

  materiali(notte, P) {
    const m = {};
    for (const tipo of NASTRI) {
      m['strada-' + tipo] = new THREE.MeshLambertMaterial({ map: tramaStrada(tipo, P, notte), polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -2 });
    }
    // La galleria: la strada che passa sotto, scura e un poco trasparente.
    Object.assign(m['strada-galleria'], { transparent: true, opacity: notte ? 0.5 : 0.55, depthWrite: false });
    m['strada-galleria'].color.set(notte ? 0x3a3f4a : 0x5d636c);
    m.opere = new THREE.MeshLambertMaterial({ vertexColors: true, side: THREE.DoubleSide });
    // La terra attorno alla trincea dei binari: scrive solo la profondità.
    m.maschera = new THREE.MeshBasicMaterial({ colorWrite: false, side: THREE.DoubleSide });
    // Un poco di luce propria, nel colore del cemento: anche il fianco in
    // ombra di un ponte tiene il cordolo chiaro e la trave scura.
    const lucePropria = notte ? 0.12 : 0.24;
    m.opere.onBeforeCompile = (sh) => {
      sh.fragmentShader = sh.fragmentShader.replace(
        '#include <emissivemap_fragment>',
        `#include <emissivemap_fragment>
        totalEmissiveRadiance += diffuseColor.rgb * ${lucePropria.toFixed(2)};`,
      );
    };
    m.opere.customProgramCacheKey = () => 'opere-' + lucePropria;
    // Le ombre vincono sull'asfalto (che ha il suo polygonOffset), non sul resto.
    // Ogni punto del suolo si scurisce una volta sola: l'ombra di un muro e
    // quella del tetto si sovrappongono, e col solo depth test litigavano a
    // righe («palazzi trasparenti»). Un bit dello stencil segna i punti già
    // in ombra; `principale.js` lo pulisce prima e dopo la scena.
    //
    // L'ombra in più sotto i ponti ha il suo bit: sotto un impalcato il suolo
    // si scurisce due volte (l'ombra, e il buio del ponte), ma i pezzi del
    // ponte che si sovrappongono (due carreggiate, un segmento e il seguente)
    // una sola. Era una copia dell'ombra fatta prima dello stencil, e non
    // l'aveva mai avuto: «guarda l'effetto sotto al ponte», chiazze a righe
    // che cambiavano muovendo la mappa.
    const ombra = (opacita, bit) =>
      new THREE.MeshBasicMaterial({
        color: 0x0c1220,
        transparent: true,
        opacity: opacita,
        depthWrite: false,
        depthFunc: THREE.LessDepth,
        fog: true,
        polygonOffset: true,
        polygonOffsetFactor: -3,
        polygonOffsetUnits: -6,
        stencilWrite: true,
        stencilRef: bit,
        stencilFuncMask: bit,
        stencilWriteMask: bit,
        stencilFunc: THREE.NotEqualStencilFunc,
        stencilZPass: THREE.ReplaceStencilOp,
      });
    m.ombre = ombra(P.ombra, BIT_OMBRA);
    m.ombrePonti = ombra(P.ombraPonte, BIT_OMBRA_PONTE);
    // Sotto gli alberi una macchia tonda e sfumata: più scura al centro.
    const to = tela(64, 64);
    const tg = to.getContext('2d');
    const go = tg.createRadialGradient(32, 32, 0, 32, 32, 32);
    go.addColorStop(0, 'rgba(255,255,255,1)');
    go.addColorStop(0.3, 'rgba(255,255,255,0.75)');
    go.addColorStop(0.65, 'rgba(255,255,255,0.25)');
    go.addColorStop(1, 'rgba(255,255,255,0)');
    tg.fillStyle = go;
    tg.fillRect(0, 0, 64, 64);
    m.ombreAlberi = new THREE.MeshBasicMaterial({ color: 0x0c1220, alphaMap: trama(to, false), transparent: true, opacity: P.ombra, depthWrite: false, fog: true, polygonOffset: true, polygonOffsetFactor: -3, polygonOffsetUnits: -6 });
    STILI_FACCIATA.forEach((s) => {
      const [stile, variante] = s.split('-');
      const [mappa, luci] = trameFacciata(stile, 11 + ['residenziale', 'uffici', 'industria'].indexOf(stile) * 7, Number(variante));
      m['facciata-' + s] = new THREE.MeshLambertMaterial({
        map: mappa,
        vertexColors: true,
        emissiveMap: luci,
        emissive: notte ? 0xffffff : 0x000000,
        emissiveIntensity: notte ? 1.25 : 0,
      });
      // Per la scala delle trame: una campata e un piano.
      m['facciata-' + s].userData = { campata: CAMPATA, piano: PIANO };
      this.vetroVicino(m['facciata-' + s], 'facciata-' + s);
    });
    m.tetti = new THREE.MeshLambertMaterial({ vertexColors: true });
    this.vetroVicino(m.tetti, 'tetti');
    // Anche gli edifici fra la telecamera e l'auto, più in alto di lei, nel
    // tubo del fantasma (vedi [tagliaSopra]): verso un sottopasso, nella vista
    // «Corsie», la telecamera finiva dentro un palazzo alto lungo la strada, e
    // il suo tetto copriva tutto lo schermo, bianco, con solo l'auto nel
    // cerchio libero.
    for (const nome of [...STILI_FACCIATA.map((s) => 'facciata-' + s), 'tetti']) this.tagliaSopra(m[nome], nome);
    // Nella vista «Corsie» gli edifici hanno i colori della vista (bianchi,
    // grigi chiari, il bordo del tetto più scuro): li mette il lavoratore.
    if (this.corsie) {
      // I marciapiedi: le lastre, il cordolo chiaro, la faccia in ombra (vedi
      // [FRAMMENTO_LASTRE] e `segnaletica.js`).
      m['corsie-marciapiedi'] = materialeMarciapiedi(P, notte);
      // L'asfalto delle corsie, la vernice bianca (righe, frecce, strisce) e
      // i semafori: una geometria l'uno per tessera (vedi `segnaletica.js`).
      m['corsie-asfalto'] = new THREE.MeshLambertMaterial({ color: P.asfalto, vertexColors: true, side: THREE.DoubleSide, polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -2 });
      // Le banchine e la corsia d'emergenza delle autostrade col loro tono: il
      // colore nei vertici dice quanto asfalto (bianco) e quanta banchina
      // (nero), vedi `BANCHINA` in segnaletica.js.
      const banchina = new THREE.Color(P.banchina ?? P.asfalto);
      m['corsie-asfalto'].onBeforeCompile = (sh) => {
        sh.uniforms.uBanchina = { value: banchina };
        sh.fragmentShader = sh.fragmentShader
          .replace('#include <common>', `#include <common>
          uniform vec3 uBanchina;`)
          .replace('#include <color_fragment>', `#ifdef USE_COLOR
            diffuseColor.rgb = mix(uBanchina, diffuseColor.rgb, vColor.r);
          #endif`);
      };
      m['corsie-asfalto'].customProgramCacheKey = () => 'corsie-asfalto-banchina';
      m['corsie-vernice'] = new THREE.MeshLambertMaterial({ color: P.righe, emissive: P.righe, emissiveIntensity: notte ? 0.55 : 0.35, side: THREE.DoubleSide, polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -3 });
      m['corsie-segnali'] = new THREE.MeshLambertMaterial({ vertexColors: true });
    }
    m.fusto = new THREE.MeshLambertMaterial({ color: P.pilone });
    m.capitello = new THREE.MeshLambertMaterial({ color: P.trave });
    m.tronco = new THREE.MeshLambertMaterial({ color: notte ? '#2e2823' : '#4f4238' });
    // Le chiome morbide (niente facce piatte), più scure sotto e dentro: la
    // luce del cielo arriva dall'alto, sotto la chioma c'è ombra.
    m.chioma = new THREE.MeshLambertMaterial({ color: notte ? 0xd8d8d8 : 0xffffff });
    m.chioma.onBeforeCompile = (sh) => {
      sh.vertexShader = sh.vertexShader
        .replace('#include <common>', `#include <common>
          varying float vAltoChioma;`)
        .replace('#include <begin_vertex>', `#include <begin_vertex>
          vAltoChioma = position.z;`);
      sh.fragmentShader = sh.fragmentShader
        .replace('#include <common>', `#include <common>
          varying float vAltoChioma;`)
        .replace('#include <color_fragment>', `#include <color_fragment>
          diffuseColor.rgb *= mix(0.55, 1.08, smoothstep(-1.0, 0.9, vAltoChioma));`);
    };
    m.chioma.customProgramCacheKey = () => 'chioma-ombra';
    this.atlanteAlberi ??= atlanteAlberi();
    m.foglie = materialeAlberi(this.atlanteAlberi, notte, 0, 3);
    m.foglie.uniforms.uAtlante.value = this.atlanteAlberi;
    m.abeti = materialeAlberi(this.atlanteAlberi, notte, 3, 1);
    m.abeti.uniforms.uAtlante.value = this.atlanteAlberi;
    m.palo = new THREE.MeshLambertMaterial({ color: notte ? 0x3b4250 : 0x8d949e });
    m.testa = notte ? new THREE.MeshBasicMaterial({ color: 0xffd9a0 }) : new THREE.MeshLambertMaterial({ color: 0x9aa1aa });
    if (notte) {
      const gc = tela(64, 64);
      const gg = gc.getContext('2d');
      const gr = gg.createRadialGradient(32, 32, 0, 32, 32, 32);
      gr.addColorStop(0, 'rgba(255,225,170,1)');
      gr.addColorStop(0.25, 'rgba(255,190,110,0.45)');
      gr.addColorStop(1, 'rgba(255,170,90,0)');
      gg.fillStyle = gr;
      gg.fillRect(0, 0, 64, 64);
      m.bagliore = new THREE.PointsMaterial({ size: 1, map: trama(gc, false), transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, sizeAttenuation: true, fog: false });
      const pc = tela(128, 128);
      const pg = pc.getContext('2d');
      const g2 = pg.createRadialGradient(64, 64, 0, 64, 64, 64);
      g2.addColorStop(0, 'rgba(255,200,130,0.42)');
      g2.addColorStop(0.6, 'rgba(255,190,120,0.12)');
      g2.addColorStop(1, 'rgba(255,180,110,0)');
      pg.fillStyle = g2;
      pg.fillRect(0, 0, 128, 128);
      m.pozza = new THREE.MeshBasicMaterial({ map: trama(pc, false), transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, polygonOffset: true, polygonOffsetFactor: -2, polygonOffsetUnits: -4 });
    }
    const nastro = (frammento, uniformi, extra = {}) =>
      new THREE.ShaderMaterial({ uniforms: { ...uniformi, uAlza: this.uAlza }, vertexShader: VERTICE_NASTRO, fragmentShader: frammento, transparent: true, depthWrite: false, ...extra });
    /* L'asfalto e le linee che gli stanno sopra (il percorso, la strada
     * fatta, le code) hanno solo una spinta fissa verso la telecamera
     * (`polygonOffsetUnits`), mai quella che cresce con l'inclinazione
     * (`polygonOffsetFactor`): le linee stanno già sessanta centimetri sopra
     * la strada, e la profondità vera basta.
     *
     * La spinta di sbieco si calcola triangolo per triangolo, e sui
     * triangoli piccoli e lontani è un numero ballerino. Con più spinta alle
     * linee («Guarda sotto il ponte, continua il glitch») il percorso passava
     * davanti a un ponte basso che gli sta sopra. Tolta alle linee ma non
     * all'asfalto (dalla 1.18.17) era l'asfalto a passare davanti al
     * percorso: «agli svincoli i punti non sono corretti», la linea usciva a
     * pezzi sulle rampe in quota, un triangolo sì e uno no, e in lontananza
     * spariva. */
    m.percorso = nastro(FRAMMENTO_NASTRO, this.uniformiPercorso, { polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -4 });
    // Spinto verso la telecamera: compare solo dove qualcosa sta davvero
    // davanti (un ponte, un palazzo). A pari con l'asfalto lì sotto il
    // confronto di profondità vinceva e perdeva a chiazze: l'«effetto glitch»
    // sotto i ponti.
    m.percorsoFantasma = nastro(FRAMMENTO_NASTRO, this.uniformiFantasma, {
      depthFunc: THREE.GreaterDepth,
      polygonOffset: true,
      polygonOffsetFactor: -6,
      polygonOffsetUnits: -40,
    });
    // L'auto sotto un ponte: la sua sagoma rossa, sempre in vista.
    m.autoFantasma = new THREE.MeshBasicMaterial({ color: notte ? 0xff5a4f : 0xe0392f, transparent: true, opacity: 0.62, depthWrite: false, depthFunc: THREE.GreaterDepth, fog: false, polygonOffset: true, polygonOffsetFactor: -6, polygonOffsetUnits: -40 });
    m.alone = nastro(FRAMMENTO_ALONE, this.uniformiPercorso, { blending: notte ? THREE.AdditiveBlending : THREE.NormalBlending });
    m.freccia = nastro(FRAMMENTO_FRECCIA, {}, { polygonOffset: true, polygonOffsetFactor: -3, polygonOffsetUnits: -6 });
    m.punta = new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, depthWrite: false });
    // La fascia della corsia: gli stessi tempi del percorso (dove comincia,
    // dove finisce), il suo verde.
    m.percorsoCorsia = nastro(
      FRAMMENTO_CORSIA,
      { uCore: this.uniformiPercorso.uCore, uBordo: this.uniformiPercorso.uBordo, uNotte: this.uniformiPercorso.uNotte, uInizio: this.uniformiPercorso.uInizio, uFine: this.uniformiPercorso.uFine, uOpacita: { value: 1 } },
      { polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -5 },
    );
    m.risparmio = nastro(FRAMMENTO_NASTRO, this.uniformiRisparmio, { polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -3 });
    // La strada già fatta: un blu più tenue e stretto, senza frecce, sotto il
    // percorso (come `percorso-fatto` sulla mappa piatta).
    m.fatto = nastro(FRAMMENTO_NASTRO, this.uniformiFatto, { polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -2 });
    m.fattoVicino = nastro(FRAMMENTO_NASTRO, this.uniformiFattoVicino, { polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -2 });
    m.traffico = nastro(FRAMMENTO_CODA, { uNotte: { value: notte ? 1 : 0 } }, { polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -2 });
    m.trafficoCorsia = nastro(FRAMMENTO_TRAFFICO_CORSIA, { uNotte: { value: notte ? 1 : 0 } }, { polygonOffset: true, polygonOffsetFactor: SPINTA_DI_SBIECO, polygonOffsetUnits: -2 });
    // Strade, ponti, piloni, corsie e marciapiedi: niente sopra l'auto fra lei
    // e la telecamera (vedi [tagliaSopra]).
    //
    // Prima solo nella vista «Corsie»: in quella di sempre l'auto sotto un
    // ponte si disegnava dentro la scena, coperta dal ponte, e se ne vedeva
    // la sagoma. «Il ponte che sta sopra fa vedere male dove sono io che sto
    // sotto»: in coda sulla rampa, sotto il viadotto, dell'auto restava
    // un'ombra rossa. Adesso anche lì il ponte fra la telecamera e l'auto è
    // un fantasma a puntini, con la finestra libera attorno all'auto, e
    // l'auto sta sempre sopra a tutto. Il fantasma è un tubo stretto (al più
    // otto metri, vedi [TUBO_FANTASMA]): il resto del ponte, e i piloni
    // fuori dal tubo, restano pieni.
    for (const [nome, mat] of Object.entries(m)) {
      if (nome === 'opere' || nome === 'fusto' || nome === 'capitello' || (nome.startsWith('strada-') && nome !== 'strada-galleria') || nome.startsWith('corsie-')) {
        this.tagliaSopra(mat, nome);
      }
    }
    return m;
  }

  /**
   * «Ancora tutto sbagliato»: sotto il viadotto di uno svincolo, nella vista
   * «Corsie», lo schermo era tutto grigio con la linea verde a pezzi. La
   * telecamera sta dietro e sopra l'auto: con l'auto sotto un ponte, la
   * telecamera finiva dentro l'impalcato di sopra (o appena sopra), e il ponte
   * copriva tutto. I navigatori lo tolgono di mezzo: qui strade, ponti e
   * piloni **più alti dell'auto di tre metri e fra lei e la telecamera** si
   * disegnano appena, in trasparenza (un fantasma a puntini fissi, col bordo
   * sfumato). Quello che sta oltre l'auto, o alla sua quota, o sotto, resta
   * com'è: i ponti davanti si vedono pieni, quello sopra la testa in
   * trasparenza.
   *
   * Si aggiunge a quello che il materiale fa già nello shader (luce propria,
   * lastre dei marciapiedi): non lo sostituisce.
   */
  tagliaSopra(materiale, nome) {
    // I piloni e il cemento dei ponti (spalle, parapetti, travi) fra la
    // telecamera e l'auto, tutti: da sotto un viadotto un pilone riempiva lo
    // schermo, e la spalla della rampa copriva mezza strada. Dietro l'auto
    // non dicono niente a chi guida.
    //
    // «Sopraelevate dove non ci sono strade, con incroci sbagliati»: il
    // fantasma del ponte di sopra portava con sé le sue righe bianche, e una
    // riga a puntini di traverso sulla propria corsia si legge come una
    // strada che la incrocia. La vernice e i segnali del ponte di sopra nel
    // tubo non si disegnano affatto: del ponte resta l'ombra dell'asfalto.
    // E i parapetti della strada su cui si sta (alti quanto l'auto, non di
    // più) restano pieni: a puntini facevano una fascia grigia sbavata lungo
    // tutta la corsia, e non coprivano niente.
    const sopra = nome === 'fusto' || nome === 'capitello' ? -1e6 : nome === 'opere' ? ALTO_COME_L_AUTO_M : 3.0;
    const copertura = nome === 'corsie-vernice' || nome === 'corsie-segnali' ? 0 : COPERTURA_FANTASMA;
    const prima = materiale.onBeforeCompile;
    const chiave = materiale.customProgramCacheKey;
    const u = this.uniformiTaglio;
    const ue = this.uniformiEdifici;
    materiale.onBeforeCompile = (sh, renderer) => {
      if (prima && prima !== THREE.Material.prototype.onBeforeCompile) prima.call(materiale, sh, renderer);
      sh.uniforms.uAutoTaglio = u.uAutoTaglio;
      sh.uniforms.uOcchioTaglio = u.uOcchioTaglio;
      sh.uniforms.uRaggioAuto = u.uRaggioAuto;
      sh.uniforms.uAutoSchermo = ue.uAutoSchermo;
      sh.uniforms.uSchermo = ue.uSchermo;
      sh.vertexShader = sh.vertexShader
        .replace('#include <common>', `#include <common>
          varying vec3 vMondoTaglio;`)
        .replace(
          '#include <begin_vertex>',
          `#include <begin_vertex>
          #ifdef USE_INSTANCING
            vMondoTaglio = (modelMatrix * instanceMatrix * vec4(transformed, 1.0)).xyz;
          #else
            vMondoTaglio = (modelMatrix * vec4(transformed, 1.0)).xyz;
          #endif`,
        );
      // Solo in un tubo attorno alla linea fra la telecamera e l'auto: da
      // dietro l'auto è quello che copre la vista (sotto un viadotto che
      // corre sopra la rampa, tutto lo schermo), da più in alto è un buco
      // attorno all'auto nel ponte che le passa sopra. Il resto della scena,
      // anche più in alto dell'auto, resta: prima, con la telecamera alta,
      // spariva mezza città.
      //
      // «Quando passo sotto al ponte lo taglia»: il tubo era un taglio netto,
      // e il cavalcavia finiva di colpo sopra la strada. Adesso dentro il tubo
      // il ponte è un fantasma: se ne disegna un pixel su tre o quattro
      // ([COPERTURA_FANTASMA]), a una trama fissa sullo schermo (Bayer 4×4:
      // niente rumore che sfarfalla muovendosi), e sul bordo del tubo la trama
      // si riempie fino al ponte pieno (fra r e 1,25 r, e oltre l'auto in
      // 0,4 r; il raggio in [TUBO_FANTASMA]). Davanti all'auto sullo schermo resta una finestra libera
      // ([uRaggioAuto]): l'auto si legge tutta, e la sua sagoma rossa non
      // compare fra i puntini. Costa poco: qualche conto in più, solo per i
      // pezzi nel tubo, e il `discard` c'era già.
      // (Gli edifici le due dello schermo le hanno già, da [vetroVicino].)
      const giaSchermo = sh.fragmentShader.includes('uniform vec3 uAutoSchermo;');
      sh.fragmentShader = sh.fragmentShader
        .replace('#include <common>', `#include <common>
          varying vec3 vMondoTaglio;
          uniform vec3 uAutoTaglio;
          uniform vec3 uOcchioTaglio;
          uniform float uRaggioAuto;
          ${giaSchermo ? '' : 'uniform vec3 uAutoSchermo;\n          uniform vec2 uSchermo;'}
          float bayerTaglio(vec2 q) {
            // La matrice di Bayer 4×4 (0, 1/16 … 15/16) dal pixel.
            vec2 a = mod(floor(q), 4.0);
            vec2 b = floor(a * 0.5);
            return fract(b.x * 0.5 + b.y * b.y * 0.75) * 0.25 + fract(a.x * 0.5 + a.y * a.y * 0.75);
          }`)
        .replace(
          '#include <clipping_planes_fragment>',
          `#include <clipping_planes_fragment>
          if (vMondoTaglio.z > uAutoTaglio.z + ${sopra.toFixed(1)}) {
            vec3 ba = uAutoTaglio - uOcchioTaglio;
            float lba = length(ba);
            float k = dot(vMondoTaglio - uOcchioTaglio, ba) / max(lba * lba, 1e-6);
            float r = clamp(${TUBO_FANTASMA.parte.toFixed(2)} * lba, ${TUBO_FANTASMA.minimo.toFixed(1)}, ${TUBO_FANTASMA.massimo.toFixed(1)});
            float d = length(vMondoTaglio - uOcchioTaglio - ba * clamp(k, 0.0, 1.0));
            float pieno = max(smoothstep(r, ${TUBO_FANTASMA.sfumato.toFixed(2)} * r, d), smoothstep(0.0, 0.4 * r, (k - 1.0) * lba));
            if (pieno < 1.0) {
              vec2 ndc = gl_FragCoord.xy / uSchermo * 2.0 - 1.0;
              vec2 p = vec2((ndc.x - uAutoSchermo.x) * uSchermo.x / uSchermo.y, ndc.y - uAutoSchermo.y);
              float finestra = smoothstep(uRaggioAuto, 1.5 * uRaggioAuto, length(p));
              float copre = mix(${copertura.toFixed(2)} * finestra, 1.0, pieno);
              if (copre <= bayerTaglio(gl_FragCoord.xy)) discard;
            }
          }`,
        );
    };
    materiale.customProgramCacheKey = () => (chiave && chiave !== THREE.Material.prototype.customProgramCacheKey ? chiave.call(materiale) : nome) + '-taglio-' + sopra + '-' + copertura;
  }

  /**
   * Gli edifici per la guida: «deve essere bello da vedere e utile; viene
   * usato guidando, quindi informazioni e strada sempre ben visibili».
   *
   *  - Di giorno le finestre appena accennate: la facciata resta una
   *    superficie pulita, il disegno delle finestre non fa rumore (di notte
   *    restano, accese).
   *  - Più scure verso terra, un poco più chiare in alto: la luce del cielo e
   *    l'ombra della strada danno volume senza effetto «cartone».
   *  - Pieni dappertutto, tranne dove coprono l'auto sullo schermo: lì, e
   *    solo nelle parti davanti a lei, diventano trasparenti, come nei giochi
   *    di guida. Prima erano di vetro (a puntini, poi liscio) tutti quelli
   *    attorno all'auto, e la città sembrava un acquario.
   */
  vetroVicino(materiale, nome) {
    const u = this.uniformiEdifici;
    const facciata = nome.startsWith('facciata');
    materiale.onBeforeCompile = (sh) => {
      Object.assign(sh.uniforms, u);
      sh.vertexShader = sh.vertexShader
        .replace(
          '#include <common>',
          `#include <common>
          varying float vQuota;
          varying vec2 vPiano;`,
        )
        .replace(
          '#include <worldpos_vertex>',
          `#include <worldpos_vertex>
          vQuota = transformed.z;
          vPiano = transformed.xy;`,
        );
      sh.fragmentShader = sh.fragmentShader
        .replace(
          '#include <common>',
          `#include <common>
          varying float vQuota;
          varying vec2 vPiano;
          uniform vec3 uAutoSchermo;
          uniform vec2 uSchermo;
          uniform float uFinestreTenui;`,
        )
        .replace(
          '#include <map_fragment>',
          facciata
            ? `#ifdef USE_MAP
              vec4 finestre = texture2D(map, vMapUv);
              diffuseColor *= mix(finestre, vec4(1.0), uFinestreTenui);
            #endif`
            : '#include <map_fragment>',
        )
        .replace(
          '#include <color_fragment>',
          facciata
            ? `#include <color_fragment>
          // Il piano terra (negozi, portoni) più scuro e netto, poi la luce
          // che sale piano: la casa poggia a terra.
          diffuseColor.rgb *= mix(0.8, 1.0, smoothstep(3.3, 3.6, vQuota)) * mix(0.86, 1.0, smoothstep(0.0, 14.0, vQuota)) * mix(1.0, 1.05, smoothstep(14.0, 60.0, vQuota));`
            : `#include <color_fragment>
          // I tetti: a chiazze leggere (guaine, ghiaia, coppi rifatti), non
          // una lastra liscia che sembra un buco nella mappa.
          {
            vec2 q = floor(vPiano * 0.35);
            float n = fract(sin(dot(q, vec2(12.9898, 78.233))) * 43758.5453);
            vec2 q2 = floor(vPiano * 1.3);
            float n2 = fract(sin(dot(q2, vec2(39.346, 11.135))) * 24634.6345);
            diffuseColor.rgb *= 0.97 + 0.04 * n + 0.02 * n2;
          }`,
        )
        .replace(
          '#include <opaque_fragment>',
          `{
            // Solo dove copre davvero l'auto sullo schermo (un cerchio
            // attorno a lei) e solo le parti davanti a lei. Prima la zona
            // scendeva fino al bordo e sbavava i palazzi di lato.
            vec2 ndc = gl_FragCoord.xy / uSchermo * 2.0 - 1.0;
            vec2 p = vec2((ndc.x - uAutoSchermo.x) * uSchermo.x / uSchermo.y, ndc.y - uAutoSchermo.y);
            float d = length(p);
            float davanti = step(gl_FragCoord.z, uAutoSchermo.z * 0.5 + 0.5 - 0.00002);
            diffuseColor.a *= 1.0 - 0.7 * davanti * (1.0 - smoothstep(0.09, 0.15, d));
          }
          #include <opaque_fragment>`,
        )
        .replace(
          '#include <emissivemap_fragment>',
          facciata
            ? '#include <emissivemap_fragment>'
            : `#include <emissivemap_fragment>
          totalEmissiveRadiance += diffuseColor.rgb * uLuceTetti;`,
        )
        .replace('uniform float uFinestreTenui;', 'uniform float uFinestreTenui;\n          uniform float uLuceTetti;');
    };
    materiale.transparent = true;
    materiale.depthWrite = true;
    // Le pareti da tutte e due le parti: nelle tessere qualche contorno è
    // girato al contrario (o un cortile è scritto come un edificio), e la
    // parete girata spariva: il tetto restava sospeso sul vuoto.
    materiale.side = THREE.DoubleSide;
    materiale.customProgramCacheKey = () => 'guida-' + nome;
  }

  /** Una tessera fatta dal lavoratore, messa al suo posto nella scena. */
  aggiungiTessera(t, x, y, k) {
    this.togliTessera(t.chiave);
    const gruppo = new THREE.Group();
    gruppo.position.set(x, y, 0);
    gruppo.scale.set(k, k, 1);
    const voce = { chiave: t.chiave, gruppo, dati: t, mesh: [], vicine: [] };
    const notte = this.notte;
    const aggiungi = (nome, oggetto, ordine = 0) => {
      oggetto.userData.nome = nome;
      oggetto.renderOrder = ordine;
      oggetto.matrixAutoUpdate = false;
      oggetto.updateMatrix();
      gruppo.add(oggetto);
      voce.mesh.push(oggetto);
    };
    for (const [tipo, d] of Object.entries(t.strade)) aggiungi('strada-' + tipo, new THREE.Mesh(geometria(d, notte)), 1);
    if (t.ombre) {
      const o = new THREE.Mesh(geometria(t.ombre, notte));
      o.position.z = 0.4;
      aggiungi('ombre', o, 2);
    }
    if (t.ombrePonti) {
      const o = new THREE.Mesh(geometria(t.ombrePonti, notte));
      o.position.z = 0.46;
      aggiungi('ombrePonti', o, 2);
    }
    if (t.ombreAlberi) {
      const o = new THREE.Mesh(geometria(t.ombreAlberi, notte));
      o.position.z = 0.42;
      aggiungi('ombreAlberi', o, 2);
    }
    // Prima di tutto il resto: i muri della trincea visti da fuori nascondono
    // i binari laggiù (sotto terra), senza colore.
    if (t.maschera) aggiungi('maschera', new THREE.Mesh(geometria(t.maschera, notte)), 0);
    if (t.opere) aggiungi('opere', new THREE.Mesh(geometria(t.opere, notte)), 3);
    for (const [s, d] of Object.entries(t.facciate)) aggiungi('facciata-' + s, new THREE.Mesh(geometria(d, notte)), 3);
    if (t.tetti) aggiungi('tetti', new THREE.Mesh(geometria(t.tetti, notte)), 3);
    // La vista «Corsie»: sopra l'asfalto la vernice, nello stesso giro delle strade.
    if (t.corsie?.asfalto) aggiungi('corsie-asfalto', new THREE.Mesh(geometria(t.corsie.asfalto, notte)), 1);
    // Righe e frecce solo vicino all'auto: oltre sono più sottili di un pixel.
    const vicina = (d) => {
      const v = soloVicino(geometria(d, notte), k);
      voce.vicine.push(v);
      return v.geometria;
    };
    if (t.corsie?.vernice) aggiungi('corsie-vernice', new THREE.Mesh(vicina(t.corsie.vernice)), 1);
    if (t.corsie?.segnali) aggiungi('corsie-segnali', new THREE.Mesh(vicina(t.corsie.segnali)), 3);
    if (t.corsie?.marciapiedi) aggiungi('corsie-marciapiedi', new THREE.Mesh(geometria(t.corsie.marciapiedi, notte)), 1);
    const g = this.geo;
    if (t.fusti.length) aggiungi('fusto', istanze(g.fusto, null, t.fusti), 3);
    if (t.capitelli.length) aggiungi('capitello', istanze(g.capitello, null, t.capitelli), 3);
    // Gli alberi dipinti: un'immagine per albero (vedi [atlanteAlberi]).
    const a = t.alberi;
    // Girano nella GPU: la sfera dei confini di three.js non li contiene, e
    // la tessera intera è già nel campo quando si disegna.
    const dipinti = (dati, colori) => {
      const i = istanze(g.albero, null, dati, colori);
      i.frustumCulled = false;
      return i;
    };
    if (a.foglie?.length) aggiungi('foglie', dipinti(a.foglie, a.coloriFoglie), 3);
    if (a.abeti?.length) aggiungi('abeti', dipinti(a.abeti, a.coloriAbeti), 3);
    if (t.pali.length) {
      aggiungi('palo', istanze(g.palo, null, t.pali), 3);
      aggiungi('testa', istanze(g.testa, null, t.teste), 3);
    }
    this.tessere.set(t.chiave, voce);
    this.vestiTessera(voce);
    this.mondo.add(gruppo);
    if (voce.vicine.length) this.vicineDaRifare = true;
    return voce;
  }

  /**
   * Righe e frecce delle corsie solo vicino ai [punti] (`[x, y]` nella
   * scena: l'auto, e il punto che la mappa guarda): entro il raggio di
   * questo [zoom] ([raggioVicino]) ci sono sempre. Da chiamare a ogni
   * fotogramma: il conto si rifà solo quando un punto si è spostato di
   * [PASSO_M], il raggio è cambiato di altrettanto o è arrivata una
   * tessera, e l'indice si riscrive solo se le celle vicine sono cambiate.
   */
  segnaleticaVicina(punti, zoom) {
    const raggio = raggioVicino(zoom);
    if (!this.vicineDaRifare && Math.abs(raggio - this.vicineRaggio) < PASSO_M && !daRifare(this.vicinePunti, punti)) return;
    this.vicineDaRifare = false;
    this.vicineRaggio = raggio;
    this.vicinePunti = punti.map((p) => [p[0], p[1]]);
    let disegnati = 0;
    for (const t of this.tessere.values()) {
      if (!t.vicine.length) continue;
      const k = t.gruppo.scale.x;
      const locali = punti.map(([x, y]) => [(x - t.gruppo.position.x) / k, (y - t.gruppo.position.y) / k]);
      for (const v of t.vicine) {
        // Un passo di margine: fra un conto e l'altro niente manca entro il raggio.
        const vicine = celleVicine(v.ordinata.celle, locali, (raggio + PASSO_M) / k);
        const firma = vicine.join(',');
        if (firma !== v.firma) {
          v.firma = firma;
          const indice = v.geometria.index;
          const n = copiaVicine(v.ordinata, vicine, indice.array);
          v.geometria.setDrawRange(0, n);
          if (n > 0) {
            indice.clearUpdateRanges();
            indice.addUpdateRange(0, n);
            indice.needsUpdate = true;
          }
        }
        disegnati += v.geometria.drawRange.count / 3;
      }
    }
    /** Quanti triangoli di righe e frecce si disegnano adesso (per le prove e la diagnosi). */
    this.segnaleticaDisegnata = disegnati;
  }

  /** I materiali (e le luci della notte) di una tessera. */
  vestiTessera(voce) {
    const m = this.mat;
    for (const o of voce.mesh) {
      o.material = m[o.userData.nome] ?? m.opere;
      const c = o.geometry.userData.colori;
      if (c) o.geometry.setAttribute('color', c[this.notte ? 1 : 0]);
    }
    // Di notte i lampioni si accendono: il bagliore e la pozza di luce.
    for (const o of voce.luci ?? []) {
      voce.gruppo.remove(o);
      if (o.isPoints) o.geometry.dispose();
      // Le pozze: la geometria è in comune, le matrici sono loro.
      else if (o.isInstancedMesh) o.dispose();
    }
    voce.luci = [];
    const l = voce.dati.luci;
    if (this.notte && l.length) {
      const pg = new THREE.BufferGeometry();
      pg.setAttribute('position', new THREE.BufferAttribute(l, 3));
      const punti = new THREE.Points(pg, m.bagliore);
      punti.renderOrder = 20;
      const n = l.length / 3;
      const pozze = new THREE.InstancedMesh(this.geo.pozza, m.pozza, n);
      const M = new THREE.Matrix4();
      for (let i = 0; i < n; i++) {
        M.makeScale(30, 30, 1).setPosition(l[3 * i], l[3 * i + 1], l[3 * i + 2] - 9.77);
        pozze.setMatrixAt(i, M);
      }
      pozze.computeBoundingSphere();
      pozze.renderOrder = 4;
      for (const o of [punti, pozze]) {
        voce.gruppo.add(o);
        voce.luci.push(o);
      }
    }
  }

  togliTessera(chiave) {
    const v = this.tessere.get(chiave);
    if (!v) return;
    this.mondo.remove(v.gruppo);
    for (const o of [...v.mesh, ...(v.luci ?? [])]) {
      // Le geometrie delle istanze sono in comune: si buttano solo le matrici.
      if (o.isInstancedMesh) o.dispose();
      else {
        // I colori dell'altra ora del giorno (vedi [geometria]): se sono già
        // stati nella scheda grafica, si buttano con gli altri.
        const c = o.geometry.userData.colori;
        if (c) o.geometry.setAttribute('coloreAltro', c[o.geometry.getAttribute('color') === c[0] ? 1 : 0]);
        o.geometry.dispose();
      }
    }
    this.tessere.delete(chiave);
  }

  /** Accende o spegne una tessera (il budget dei triangoli). */
  mostraTessera(chiave, si) {
    const v = this.tessere.get(chiave);
    if (v) v.gruppo.visible = si;
  }

  /** Sposta le tessere quando cambia l'origine della scena. */
  spostaTessera(chiave, x, y, k) {
    const v = this.tessere.get(chiave);
    if (!v) return;
    v.gruppo.position.set(x, y, 0);
    v.gruppo.scale.set(k, k, 1);
  }

  /**
   * Un nastro (percorso, alone, freccia, risparmio, traffico) dai dati di
   * `nastro()`; null lo toglie. Nella scena è un gruppo di pezzi corti, ognuno
   * al suo posto (vedi [pezziDelNastro]).
   */
  impostaNastro(nome, dati, materiale, ordine) {
    const togli = (n, sue) => {
      const vecchio = this.nastri[n];
      if (!vecchio) return;
      this.mondo.remove(vecchio);
      // Il fantasma e la strada fatta vicina usano le geometrie del percorso.
      if (sue) for (const m of vecchio.children) m.geometry.dispose();
      delete this.nastri[n];
    };
    togli(nome, true);
    if (nome === 'percorso') for (const n of ['fantasma', 'fattoVicino']) togli(n, false);
    if (!dati || !dati.indici.length) return;
    const geometrie = pezziDelNastro(dati).map((pezzo) => {
      const g = new THREE.BufferGeometry();
      g.setAttribute('position', new THREE.BufferAttribute(pezzo.posizioni, 3));
      g.setAttribute('uv', new THREE.BufferAttribute(pezzo.uv, 2));
      g.setAttribute('livello', new THREE.BufferAttribute(pezzo.livelli, 1));
      g.setIndex(new THREE.BufferAttribute(pezzo.indici, 1));
      g.computeBoundingSphere();
      g.userData.ancora = pezzo.ancora;
      return g;
    });
    const metti = (n, mat, ord) => {
      const gruppo = new THREE.Group();
      gruppo.userData.materiale = mat;
      for (const g of geometrie) {
        const mesh = new THREE.Mesh(g, this.mat[mat]);
        mesh.position.set(g.userData.ancora[0], g.userData.ancora[1], 0);
        mesh.renderOrder = ord;
        mesh.matrixAutoUpdate = false;
        mesh.updateMatrix();
        gruppo.add(mesh);
      }
      this.nastri[n] = gruppo;
      this.mondo.add(gruppo);
    };
    metti(nome, materiale, ordine);
    if (nome === 'percorso') {
      metti('fantasma', 'percorsoFantasma', 40);
      // E la strada fatta fino all'auto (vedi `uniformiFattoVicino`); non
      // nella vista «Corsie».
      if (!this.corsie) metti('fattoVicino', 'fattoVicino', 3);
    }
  }

  /**
   * La punta della freccia di manovra in [x, y, z], girata come [dir];
   * [scala] la rimpicciolisce (nella vista «Corsie» sta sulla corsia).
   */
  impostaPunta(p, scala = 1) {
    if (this.punta) {
      this.mondo.remove(this.punta);
      this.punta.geometry.dispose();
      this.punta = null;
    }
    if (!p) return;
    const [x, y, z, dir] = p;
    const nx = -Math.sin(dir);
    const ny = Math.cos(dir);
    const tx = Math.cos(dir);
    const ty = Math.sin(dir);
    const g = new THREE.BufferGeometry();
    // Contata dal suo posto, non dall'origine della scena (vedi [pezziDelNastro]).
    const m = 3.6 * scala;
    const l = 7 * scala;
    g.setAttribute('position', new THREE.Float32BufferAttribute([nx * m, ny * m, 0, -nx * m, -ny * m, 0, tx * l, ty * l, 0], 3));
    g.setIndex([0, 1, 2]);
    this.punta = new THREE.Mesh(g, this.mat.punta);
    this.punta.position.set(x, y, z);
    this.punta.renderOrder = 7;
    this.mondo.add(this.punta);
  }

  /** I materiali nuovi anche per i nastri (dopo giorno ↔ notte). */
  rivestiNastri() {
    for (const gruppo of Object.values(this.nastri)) for (const m of gruppo.children) m.material = this.mat[gruppo.userData.materiale];
    if (this.punta) this.punta.material = this.mat.punta;
  }

  /**
   * L'auto: rossa (o del colore scelto), che sul percorso blu si vede. Con
   * [simbolo] `freccia` è la freccia arancione scelta fra i simboli: «quando
   * parte il percorso continua a uscire l'auto, invece ho impostato la
   * freccia».
   */
  creaAuto(colore = '#d62a26', simbolo = this.formaAuto ?? 'auto') {
    this.colorAuto = colore;
    this.formaAuto = simbolo;
    if (simbolo === 'freccia') return this.creaFreccia();
    const vecchia = this.auto;
    const g = new THREE.Group();
    const notte = this.notte;
    const tinta = new THREE.Color(colore);
    if (notte) tinta.multiplyScalar(0.84);
    const corpo = new THREE.MeshPhongMaterial({ color: tinta, shininess: 90, specular: 0x666666 });
    const vetro = new THREE.MeshPhongMaterial({ color: 0x1a2230, shininess: 120, specular: 0x8899aa });
    const scuro = new THREE.MeshLambertMaterial({ color: 0x15171b });
    const L = 4.6;
    const W = 1.9;
    const forma = (pts) => {
      const s = new THREE.Shape();
      pts.forEach(([px, py], i) => (i ? s.lineTo(px, py) : s.moveTo(px, py)));
      return s;
    };
    const sotto = new THREE.ExtrudeGeometry(
      forma([[2.3, 0.32], [2.35, 0.62], [2.18, 0.86], [0.95, 0.98], [-1.95, 1.02], [-2.3, 0.92], [-2.33, 0.36]]),
      { depth: W - 0.16, bevelEnabled: true, bevelThickness: 0.08, bevelSize: 0.06, bevelSegments: 2, steps: 1 },
    );
    sotto.translate(0, 0, -(W - 0.16) / 2);
    const abitacolo = new THREE.ExtrudeGeometry(forma([[1.0, 0.95], [0.32, 1.44], [-1.15, 1.46], [-1.9, 1.0]]), {
      depth: W * 0.84,
      bevelEnabled: true,
      bevelThickness: 0.04,
      bevelSize: 0.04,
      bevelSegments: 1,
    });
    abitacolo.translate(0, 0, -W * 0.42);
    const tetto = new THREE.ExtrudeGeometry(forma([[0.25, 1.43], [0.3, 1.5], [-1.1, 1.52], [-1.18, 1.44]]), { depth: W * 0.8, bevelEnabled: false });
    tetto.translate(0, 0, -W * 0.4);
    const dentro = new THREE.Group();
    dentro.add(new THREE.Mesh(sotto, corpo), new THREE.Mesh(abitacolo, vetro), new THREE.Mesh(tetto, corpo));
    const ruota = new THREE.CylinderGeometry(0.36, 0.36, 0.28, 18);
    ruota.rotateX(Math.PI / 2);
    const cerchio = new THREE.CylinderGeometry(0.22, 0.22, 0.3, 12);
    cerchio.rotateX(Math.PI / 2);
    const cerchi = new THREE.MeshPhongMaterial({ color: 0xc9ced6, shininess: 60 });
    for (const [px, pz] of [[1.45, W / 2 - 0.12], [1.45, -W / 2 + 0.12], [-1.45, W / 2 - 0.12], [-1.45, -W / 2 + 0.12]]) {
      const w = new THREE.Mesh(ruota, scuro);
      w.position.set(px, 0.36, pz);
      dentro.add(w);
      const rr = new THREE.Mesh(cerchio, cerchi);
      rr.position.set(px, 0.36, pz * 1.02);
      dentro.add(rr);
    }
    const fari = new THREE.MeshBasicMaterial({ color: 0xfff6e0 });
    const stop = new THREE.MeshBasicMaterial({ color: notte ? 0xff2a2a : 0xd01818 });
    for (const pz of [0.62, -0.62]) {
      const h = new THREE.Mesh(new THREE.BoxGeometry(0.08, 0.12, 0.38), fari);
      h.position.set(2.33, 0.72, pz);
      dentro.add(h);
    }
    const coda = new THREE.Mesh(new THREE.BoxGeometry(0.06, 0.1, W * 0.86), stop);
    coda.position.set(-2.34, 0.8, 0);
    dentro.add(coda);
    dentro.rotation.x = Math.PI / 2;
    g.add(dentro);
    // La sagoma: le stesse forme, disegnate solo dove qualcosa copre l'auto.
    const sagoma = new THREE.Group();
    sagoma.rotation.x = Math.PI / 2;
    for (const geo of [sotto, abitacolo, tetto]) {
      const ms = new THREE.Mesh(geo, this.mat.autoFantasma);
      ms.renderOrder = 41;
      sagoma.add(ms);
    }
    g.add(sagoma);
    // L'ombra sotto l'auto, morbida.
    g.add(this.ombraAuto(L * 1.25, W * 1.6));
    if (notte) {
      const lc = tela(128, 128);
      const lg = lc.getContext('2d');
      const g2 = lg.createRadialGradient(64, 64, 2, 64, 64, 64);
      g2.addColorStop(0, 'rgba(255,236,190,0.55)');
      g2.addColorStop(1, 'rgba(255,236,190,0)');
      lg.fillStyle = g2;
      lg.fillRect(0, 0, 128, 128);
      const pozza = new THREE.Mesh(new THREE.PlaneGeometry(26, 9), new THREE.MeshBasicMaterial({ map: trama(lc, false), transparent: true, depthWrite: false, blending: THREE.AdditiveBlending }));
      pozza.position.set(15, 0, 0.12);
      pozza.renderOrder = 9;
      g.add(pozza);
    }
    // Grande il doppio, che da lontano si veda; nella vista «Corsie» grande
    // com'è, dentro la sua corsia.
    g.scale.setScalar(this.corsie ? 1.0 : 2.0);
    this.sostituisciAuto(g, vecchia);
  }

  /** L'ombra morbida sotto l'auto o la freccia, lunga [l] e larga [w]. */
  ombraAuto(l, w) {
    const sh = tela(64, 64);
    const sg = sh.getContext('2d');
    const gr = sg.createRadialGradient(32, 32, 4, 32, 32, 32);
    gr.addColorStop(0, 'rgba(0,0,0,0.55)');
    gr.addColorStop(1, 'rgba(0,0,0,0)');
    sg.fillStyle = gr;
    sg.fillRect(0, 0, 64, 64);
    const ombra = new THREE.Mesh(new THREE.PlaneGeometry(l, w), new THREE.MeshBasicMaterial({ map: trama(sh, false), transparent: true, depthWrite: false }));
    ombra.position.z = 0.05;
    ombra.renderOrder = 8;
    return ombra;
  }

  /**
   * La freccia, come il simbolo della mappa di sempre (`freccia.png`): la
   * metà sinistra arancio chiaro, la destra arancio scuro, il bordo bianco.
   * Sta appena sopra la strada, girata dove si va, grande come l'auto.
   */
  creaFreccia() {
    const vecchia = this.auto;
    const g = new THREE.Group();
    const scura = this.notte ? 0.86 : 1;
    const piatto = (pts, alto, basso = 0) => {
      const s = new THREE.Shape();
      pts.forEach(([px, py], i) => (i ? s.lineTo(px, py) : s.moveTo(px, py)));
      const geo = new THREE.ExtrudeGeometry(s, { depth: alto - basso, bevelEnabled: false });
      geo.translate(0, 0, basso);
      return geo;
    };
    const tinta = (hex) => {
      const c = new THREE.Color(hex);
      c.multiplyScalar(scura);
      return new THREE.MeshPhongMaterial({ color: c, shininess: 70, specular: 0x553322 });
    };
    // In avanti è +x, come l'auto; la punta davanti, la tacca dietro.
    const punta = [2.5, 0];
    const sinistra = [-2.0, 1.55];
    const tacca = [-0.95, 0];
    const destra = [-2.0, -1.55];
    const bordo = piatto([[2.95, 0], [-2.38, 1.9], [-1.0, 0.36], [-1.0, -0.36], [-2.38, -1.9]], 0.34);
    const chiara = piatto([punta, sinistra, tacca], 0.52, 0.1);
    const scuraMeta = piatto([punta, tacca, destra], 0.52, 0.1);
    const dentro = new THREE.Group();
    dentro.add(
      new THREE.Mesh(bordo, new THREE.MeshPhongMaterial({ color: 0xffffff, shininess: 40 })),
      new THREE.Mesh(chiara, tinta('#ff8a2a')),
      new THREE.Mesh(scuraMeta, tinta('#e8470e')),
    );
    dentro.position.z = 0.25;
    g.add(dentro);
    // La sagoma, dove qualcosa la copre: come per l'auto.
    const sagoma = new THREE.Group();
    sagoma.position.z = 0.25;
    for (const geo of [bordo]) {
      const ms = new THREE.Mesh(geo, this.mat.autoFantasma);
      ms.renderOrder = 41;
      sagoma.add(ms);
    }
    g.add(sagoma);
    g.add(this.ombraAuto(6.2, 4.6));
    g.scale.setScalar(this.corsie ? 1.2 : 2.4);
    this.sostituisciAuto(g, vecchia);
  }

  /** Mette [g] al posto di [vecchia], nello stesso punto, e la butta. */
  sostituisciAuto(g, vecchia) {
    // L'auto si disegna nel suo strato, sopra i nomi di MapLibre (livello 1).
    g.traverse((o) => o.layers.set(1));
    g.visible = vecchia ? vecchia.visible : false;
    if (vecchia) {
      g.position.copy(vecchia.position);
      g.rotation.copy(vecchia.rotation);
      this.mondo.remove(vecchia);
      vecchia.traverse((o) => {
        if (o.isMesh && o.material !== this.mat?.autoFantasma) {
          o.geometry.dispose();
          o.material.map?.dispose();
          o.material.dispose();
        }
      });
    }
    this.auto = g;
    this.mondo.add(g);
  }

  /** L'auto in [x, y, z], girata come [dir] (radianti), inclinata di [pendenza]. */
  mettiAuto(x, y, z, dir, pendenza = 0) {
    if (!this.auto) this.creaAuto(this.colorAuto);
    const a = this.auto;
    a.visible = true;
    a.position.set(x, y, z + 0.26);
    this.uniformiEdifici.uAuto.value.set(x, y);
    this.uniformiEdifici.uDir.value.set(Math.cos(dir), Math.sin(dir));
    a.rotation.set(0, 0, 0);
    a.rotateZ(dir);
    a.rotateY(-pendenza);
  }

  /**
   * I segni in quota: icone (autovelox, meta) e nomi dei ponti all'altezza
   * dell'impalcato, sempre sopra (come i simboli di MapLibre), grandi uguali
   * a ogni distanza. [segni]: `{chiave, x, y, z, immagine, w, h}` (w e h in
   * punti dello schermo; l'immagine è una bitmap o una tela). Con `sopra`
   * il segno sta nei livelli dell'auto, disegnati sopra i nomi e i cartelli
   * di MapLibre (le persone di casa: un cartello «A52» non le copre).
   */
  impostaSegni(segni) {
    this.segni ??= new Map();
    // Una trama per immagine, contata: quando l'ultimo segno che la usa se ne
    // va, si libera anche nella scheda grafica (`material.dispose()` non lo fa).
    this.trameSegni ??= new Condivise(
      (immagine) => {
        const t = new THREE.Texture(immagine);
        t.colorSpace = THREE.SRGBColorSpace;
        t.needsUpdate = true;
        return t;
      },
      (t) => t.dispose(),
    );
    const tieni = new Set();
    for (const g of segni) {
      tieni.add(g.chiave);
      let sp = this.segni.get(g.chiave);
      if (!sp) {
        const t = this.trameSegni.prendi(g.immagine);
        sp = new THREE.Sprite(new THREE.SpriteMaterial({ map: t, depthTest: false, depthWrite: false, sizeAttenuation: false, transparent: true, fog: false }));
        sp.userData.immagine = g.immagine;
        sp.center.set(0.5, g.centro ?? 0);
        this.segni.set(g.chiave, sp);
        this.mondo.add(sp);
      }
      sp.renderOrder = 60;
      sp.layers.set(g.sopra ? 1 : 0);
      sp.position.set(g.x, g.y, g.z);
      sp.userData.w = g.w;
      sp.userData.h = g.h;
      sp.userData.elemento = g.elemento ?? null;
    }
    this.segniSopra = segni.some((g) => g.sopra);
    for (const [k, sp] of this.segni) {
      if (tieni.has(k)) continue;
      this.mondo.remove(sp);
      sp.material.dispose();
      this.trameSegni.lascia(sp.userData.immagine);
      this.segni.delete(k);
    }
  }

  /**
   * I segni che si coprono sullo schermo: resta il più importante (le icone
   * prima dei nomi, poi il più vicino), gli altri si nascondono finché non
   * si spostano. [camera] è già quella del fotogramma; [W]×[H] in punti.
   */
  sfoltisciSegni(camera, W, H, occupati = []) {
    if (!this.segni?.size) return;
    const v = new THREE.Vector3();
    const voci = [];
    for (const sp of this.segni.values()) {
      sp.getWorldPosition(v).project(camera);
      const x = ((v.x + 1) / 2) * W;
      const y = ((1 - v.y) / 2) * H;
      const w = sp.userData.w;
      const h = sp.userData.h;
      const cy = sp.center.y;
      voci.push({
        sp,
        fuori: v.z > 1 || v.z < -1,
        r: [x - w / 2 - 3, y - h * (1 - cy) - 3, x + w / 2 + 3, y + h * cy + 3],
        // Le icone (si toccano) prima dei nomi, poi il più vicino.
        peso: (sp.userData.elemento ? 0 : 10) + v.z,
      });
    }
    voci.sort((a, b) => a.peso - b.peso);
    // Quello che c'è già (l'auto): i nomi non ci vanno sopra.
    const presi = [...occupati];
    for (const q of voci) {
      const libero = !q.fuori && !presi.some((p) => q.r[0] < p[2] && q.r[2] > p[0] && q.r[1] < p[3] && q.r[3] > p[1]);
      // Un'icona si vede sempre; un nome solo se non copre niente.
      q.sp.visible = q.sp.userData.elemento ? !q.fuori : libero;
      if (q.sp.visible) presi.push(q.r);
    }
  }

  /** Le dimensioni dei segni per questo fotogramma ([p11] della proiezione, [alto] in punti). */
  scalaSegni(p11, alto) {
    if (!this.segni) return;
    const k = 2 / (p11 * alto);
    for (const sp of this.segni.values()) sp.scale.set(sp.userData.w * k, sp.userData.h * k, 1);
  }

  /** Quanti triangoli disegna adesso (le istanze contano ognuna). */
  get triangoli() {
    let n = 0;
    for (const t of this.tessere.values()) if (t.gruppo.visible) n += t.dati.conti.triangoli;
    return n;
  }
}
