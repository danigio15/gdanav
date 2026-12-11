// «Ci sono ancora problemi di reale posizione: trova un metodo serio per
// mantenere la posizione reale e fluida.» Il filtro di Kalman lungo il
// percorso (`filtro.js`), su un viaggio finto ma onesto: il GPS una volta al
// secondo, che dice dov'era l'auto un po' prima, con qualche metro di
// rumore, e arriva in ritardo; la velocità del cruscotto cinque volte al
// secondo.

import assert from 'node:assert/strict';
import test from 'node:test';
import { FiltroSullaStrada, INDIETRO_AL_PIU_M } from '../src/filtro.js';

/** Fermi 3 s, su a 14 m/s, costante, frenata fino a fermi, fermi. */
function viaggio(t) {
  const fasi = [
    [3, 0],
    [5.6, 2.5],
    [12, 0],
    [4.7, -3],
    [8, 0],
  ];
  let s = 0;
  let v = 0;
  let resto = t;
  for (const [d, a] of fasi) {
    const q = Math.min(resto, d);
    s += v * q + 0.5 * a * q * q;
    v = Math.max(0, v + a * q);
    resto -= q;
    if (resto <= 0) break;
  }
  return { s, v };
}

function rumore(seme) {
  let x = seme;
  const caso = () => {
    x = (x * 16807) % 2147483647;
    return x / 2147483647;
  };
  return () => Math.sqrt(-2 * Math.log(caso() + 1e-12)) * Math.cos(2 * Math.PI * caso());
}

/** Guida il filtro su [vero] e torna, fotogramma per fotogramma, dove sta la freccia e dove l'auto. */
function guida({ vero = viaggio, durata = 33, ritardoGps = 0.8, rumoreM = 3, conAuto = true, seme = 11 } = {}) {
  const g = rumore(seme);
  const f = new FiltroSullaStrada();
  const T0 = 1_000_000;
  const fotogrammi = [];
  let prossimoFix = T0;
  let prossimaAuto = T0;
  const inArrivo = [];
  for (let t = T0; t <= T0 + durata * 1000; t += 16) {
    if (t >= prossimoFix) {
      const fix = vero(Math.max(0, (prossimoFix - T0) / 1000 - ritardoGps));
      inArrivo.push({ arriva: prossimoFix + 150, metri: fix.s + g() * rumoreM, alle: prossimoFix, v: Math.max(0, fix.v + g() * 0.25) });
      prossimoFix += 1000;
    }
    while (inArrivo.length && inArrivo[0].arriva <= t) {
      const l = inArrivo.shift();
      f.misura({ metri: l.metri, alle: l.alle, v: l.v, precisione: 5 }, t);
    }
    if (conAuto && t >= prossimaAuto) {
      const c = vero(Math.max(0, (t - T0) / 1000 - 0.1));
      f.velocitaAuto(Math.max(0, c.v + g() * 0.1), t - 20, t);
      prossimaAuto += 200;
    }
    const s = f.passo(t);
    if (s !== null) fotogrammi.push({ t: (t - T0) / 1000, s, vero: vero((t - T0) / 1000).s });
  }
  return fotogrammi;
}

test('con la velocità dell\'auto la freccia sta dov\'è l\'auto, e non torna mai indietro', () => {
  const f = guida().filter((x) => x.t > 4);
  const errori = f.map((x) => x.s - x.vero);
  const media = errori.reduce((a, e) => a + Math.abs(e), 0) / errori.length;
  assert.ok(media < 1.5, `in media ${media.toFixed(1)} m`);
  assert.ok(Math.min(...errori) > -4, `al più ${Math.min(...errori).toFixed(1)} m dietro`);
  assert.ok(Math.max(...errori) < 3, `al più ${Math.max(...errori).toFixed(1)} m avanti`);
  for (let i = 1; i < f.length; i++) assert.ok(f[i].s >= f[i - 1].s - 0.01, `indietro a ${f[i].t.toFixed(2)} s`);
});

test('anche col GPS lento e rumoroso, e la velocità dell\'auto, resta vicina', () => {
  const f = guida({ ritardoGps: 1.1, rumoreM: 5, seme: 3 }).filter((x) => x.t > 4);
  const media = f.reduce((a, x) => a + Math.abs(x.s - x.vero), 0) / f.length;
  assert.ok(media < 4, `in media ${media.toFixed(1)} m`);
});

test('non scatta: l\'accelerazione della freccia resta quella di un\'auto', () => {
  // Prima fino a 30 m/s² (la freccia avanti alla stima frenava fino a
  // fermarsi in un quarto di secondo); un\'auto frena al più a 10.
  for (const conAuto of [true, false]) {
    const f = guida({ conAuto }).filter((x) => x.t > 4);
    let peggio = 0;
    for (let i = 2; i < f.length; i++) {
      const v1 = (f[i].s - f[i - 1].s) / 0.016;
      const v0 = (f[i - 1].s - f[i - 2].s) / 0.016;
      peggio = Math.max(peggio, Math.abs(v1 - v0) / 0.016);
    }
    assert.ok(peggio < 13, `${conAuto ? 'con' : 'senza'} l'auto: ${peggio.toFixed(0)} m/s²`);
  }
});

test('frenando fino al semaforo si ferma dove ci si ferma', () => {
  const f = guida();
  const fermi = f.filter((x) => x.t > 27);
  const errori = fermi.map((x) => x.s - x.vero);
  assert.ok(Math.max(...errori.map(Math.abs)) < 2, `ferma a ${Math.max(...errori.map(Math.abs)).toFixed(1)} m`);
});

test('fermi al semaforo, il GPS che balla non muove la freccia', () => {
  // Arrivati frenando, si aspetta: col cruscotto e senza.
  for (const conAuto of [true, false]) {
    const f = guida({ durata: 40, rumoreM: 4, conAuto }).filter((x) => x.t > 30);
    const quanto = Math.max(...f.map((x) => x.s)) - Math.min(...f.map((x) => x.s));
    assert.ok(quanto < 1.5, `${conAuto ? 'con' : 'senza'} l'auto si è mossa di ${quanto.toFixed(1)} m`);
  }
});

test('ripartendo col solo GPS non si inventa una frenata', () => {
  const f = new FiltroSullaStrada();
  const T0 = 1_000_000;
  const vero = (t) => (t < 3 ? { s: 0, v: 0 } : { s: 1.25 * (t - 3) ** 2, v: 2.5 * (t - 3) });
  for (let k = 0; k <= 6; k++) {
    const g = vero(Math.max(0, k - 0.8));
    f.misura({ metri: g.s, alle: T0 + k * 1000, v: g.v, precisione: 5 }, T0 + k * 1000 + 150);
    // Prima la prima lettura in moto azzerava la velocità: il filtro, sicuro
    // del semaforo, si inventava una frenata e la freccia restava ferma.
    if (k >= 5) assert.ok(f.velocita > 1.5, `a ${k} s velocità ${f.velocita.toFixed(2)}`);
  }
  assert.ok(f.velocita > 4, `a 6 s va a ${f.velocita.toFixed(1)} m/s`);
});

test('un percorso nuovo (i metri ripartono da capo) non trascina la freccia', () => {
  const f = new FiltroSullaStrada();
  f.misura({ metri: 800, alle: 1000, v: 10 }, 1100);
  f.passo(1200);
  f.misura({ metri: 5, alle: 2000, v: 10 }, 2100);
  const s = f.passo(2116);
  assert.ok(s < 30, `riparte da ${s.toFixed(0)} m`);
});

test('una velocità del cruscotto vecchia non si usa', () => {
  const f = new FiltroSullaStrada();
  f.misura({ metri: 100, alle: 10_000, v: 0 }, 10_100);
  // Home Assistant che dice 20 m/s di cinque secondi fa: la freccia resta.
  f.velocitaAuto(20, 5_000, 10_200);
  assert.equal(f.velocita, 0);
  f.velocitaAuto(5, 10_150, 10_200);
  assert.ok(f.velocita > 3);
});

test('fermandosi col GPS in ritardo la freccia frena e resta lì: mai indietro', () => {
  // «Quando mi fermo la freccia va avanti e poi ritorna indietro.» Il GPS
  // dice che ci si è fermati un secondo dopo, quando la freccia è già oltre.
  const f = new FiltroSullaStrada();
  let ultima = null;
  let indietro = 0;
  for (let t = 0; t <= 20000; t += 33) {
    if (t % 1000 < 33) {
      const k = t / 1000;
      // 12 m/s per 6 s, poi una frenata di 3 s fino a 90 m; il GPS (posizione
      // e velocità) arriva un secondo in ritardo, come quello del telefono.
      const pos = (q) => (q <= 6 ? 12 * q : q >= 9 ? 90 : 72 + 12 * (q - 6) - 2 * (q - 6) ** 2);
      const vel = (q) => (q <= 6 ? 12 : Math.max(0, 12 - 4 * (q - 6)));
      const metri = pos(Math.max(0, k - 1));
      const v = vel(Math.max(0, k - 1));
      f.misura({ metri, alle: t, v, precisione: 5 }, t);
    }
    const s = f.passo(t);
    if (ultima !== null) indietro = Math.max(indietro, ultima - s);
    ultima = s;
  }
  assert.ok(indietro < 0.01, `è tornata indietro di ${indietro.toFixed(2)} m`);
  // Col solo GPS la frenata si sa un secondo dopo: qualche metro oltre si
  // resta, fino a [INDIETRO_AL_PIU_M] e qualche centimetro.
  assert.ok(ultima - 90 < INDIETRO_AL_PIU_M + 0.5 && ultima >= 90 - 1, `ferma a 90 o poco oltre: ${ultima.toFixed(1)} m`);
});

test('con l\'accelerometro del telefono la freccia frena con l\'auto: si ferma lì, né oltre né indietro', () => {
  // «Deve avere la posizione reale sempre.» Solo il GPS del telefono, un
  // secondo in ritardo; l'accelerometro tarato (al 93%, rumoroso) dice la
  // frenata quando comincia.
  let seme = 11;
  const rnd = () => (seme = (seme * 16807) % 2147483647) / 2147483647;
  const rumore = () => (rnd() - 0.5) * 0.8;
  for (const frenata of [2.5, 4, 6]) {
    const f = new FiltroSullaStrada();
    const tb = 6, v0 = 12, ts = tb + v0 / frenata, fermo = v0 * tb + (v0 * v0) / (2 * frenata);
    const acc = (q) => (q > tb && q < ts ? -frenata : 0);
    const pos = (q) => (q <= tb ? v0 * q : q >= ts ? fermo : v0 * tb + v0 * (q - tb) - 0.5 * frenata * (q - tb) ** 2);
    const vel = (q) => (q <= tb ? v0 : Math.max(0, v0 - frenata * (q - tb)));
    let ultima = null, indietro = 0, oltre = 0, crociera = 0;
    for (let t = 0; t <= 20000; t += 16) {
      const k = t / 1000;
      if (t % 1000 < 16) f.misura({ metri: pos(Math.max(0, k - 1)), alle: t, v: vel(Math.max(0, k - 1)), precisione: 5 }, t);
      if (t % 64 < 16) f.accelerazione(acc(k - 0.1) * 0.93 + rumore(), t, t, 1);
      const s = f.passo(t);
      if (ultima !== null) indietro = Math.max(indietro, ultima - s);
      if (k > 3) oltre = Math.max(oltre, s - pos(k));
      if (k > 4 && k < 5.5) crociera = Math.max(crociera, Math.abs(s - pos(k)));
      ultima = s;
    }
    assert.ok(indietro < 0.01, `${frenata} m/s²: indietro di ${indietro.toFixed(2)} m`);
    // Mezza auto, anche frenando forte (senza accelerometro: fino a otto metri).
    assert.ok(oltre < 3, `${frenata} m/s²: oltre di ${oltre.toFixed(1)} m`);
    assert.ok(ultima - fermo > -2.5, `${frenata} m/s²: ferma ${(ultima - fermo).toFixed(1)} m prima`);
    assert.ok(crociera < 2, `${frenata} m/s²: andando a ${crociera.toFixed(1)} m`);
  }
});

test('senza accelerometro da un po\', il ritardo misurato non conta più', () => {
  const f = new FiltroSullaStrada();
  f.misura({ metri: 0, alle: 0, v: 10 }, 0);
  f.accelerazione(0, 100, 100, 1.2);
  assert.equal(f.accelerometroVivo(500), true);
  assert.equal(f.accelerometroVivo(2000), false);
});

test('fermi al semaforo con la freccia rimasta indietro: in pochi secondi va dove si e\'', () => {
  // «Continua a essere piu' dietro rispetto alla posizione reale»: la
  // stima si e' fermata venti metri prima dell'auto, e il GPS da fermo dice
  // dov'e' davvero l'auto (con il suo rumore).
  const f = new FiltroSullaStrada();
  const T0 = 1_000_000;
  f.misura({ metri: 100, alle: T0, v: 0 }, T0);
  for (let k = 0; k < 20; k++) f.passo(T0 + k * 50);
  const r = rumore(7);
  let ultimo = null;
  for (let k = 1; k <= 8; k++) {
    const t = T0 + k * 1000;
    f.misura({ metri: 120 + r() * 2, alle: t, v: 0.1 }, t);
    for (let q = 0; q < 20; q++) ultimo = f.passo(t + q * 50);
  }
  assert.ok(Math.abs(ultimo - 120) < 3, `la freccia e' a ${ultimo.toFixed(1)} m, l'auto a 120`);
});

test('in città, a strappi: la freccia non si ferma mentre l\'auto va, e non frena di colpo', () => {
  // «All'improvviso si ferma, precorre più della realtà.» Semafori, code,
  // ripartenze; il GPS ogni secondo, in ritardo e col suo errore che cambia
  // piano; l'accelerometro del telefono.
  const fasi = [
    [3, 0], [4, 2.0], [6, 0], [3, -2.7], [4, 0],
    [3, 2.5], [2, 0], [1.5, -2], [2, 0.5], [3, 1.5], [5, 0], [2, -1.2], [3, 0.8], [4, 0], [3.5, -2.8], [3, 0],
    [2, 1.8], [1.5, -1.5], [1, 0], [2, 1.5], [3, 0], [2.5, -3], [5, 0],
  ];
  const vero = (t) => {
    let s = 0, v = 0, a = 0, resto = t;
    for (const [d, acc] of fasi) {
      const q = Math.min(resto, d);
      const vq = v + acc * q;
      if (vq < 0) {
        const t0 = v / -acc;
        s += v * t0 + 0.5 * acc * t0 * t0;
        v = 0;
      } else {
        s += v * q + 0.5 * acc * q * q;
        v = vq;
      }
      a = v > 0 || acc > 0 ? acc : 0;
      resto -= q;
      if (resto <= 0) break;
    }
    return { s, v, a };
  };
  const durata = fasi.reduce((x, [d]) => x + d, 0);
  for (const seme of [3, 5, 7, 11]) {
    const g = rumore(seme);
    let e = 0;
    const f = new FiltroSullaStrada();
    const T0 = 1_000_000;
    const coda = [];
    let fix = T0;
    let acc = T0;
    let prima = null;
    let vPrima = [];
    let ferma = 0;
    let strappi = 0;
    for (let t = T0; t <= T0 + durata * 1000; t += 16) {
      const k = (t - T0) / 1000;
      if (t >= fix) {
        e = 0.8 * e + 0.6 * g();
        const p = vero(Math.max(0, k - 0.9));
        coda.push({ arriva: t + 150, metri: p.s + e * 4, alle: t, v: Math.max(0, p.v + g() * 0.3) });
        fix += 1000;
      }
      while (coda.length && coda[0].arriva <= t) {
        const l = coda.shift();
        f.misura({ metri: l.metri, alle: l.alle, v: l.v, precisione: 5 }, t);
      }
      if (t >= acc) {
        f.accelerazione(vero(Math.max(0, k - 0.1)).a * 0.93 + g() * 0.35, t, t, 0.9);
        acc += 64;
      }
      const s = f.passo(t);
      if (prima !== null && k > 6) {
        const v = (s - prima) / 0.016;
        const ora = vero(k);
        if (v < 0.5 && ora.v > 3) ferma += 0.016;
        vPrima.push(v);
        if (vPrima.length > 7) vPrima.shift();
        const a = (v - vPrima[0]) / (0.016 * (vPrima.length - 1));
        // Frena più di quattro m/s² oltre l'auto vera.
        if (vPrima.length === 7 && -a > -ora.a + 4 && -a > 4) strappi += 0.016;
      }
      prima = s;
    }
    assert.ok(ferma < 0.1, `seme ${seme}: ferma per ${ferma.toFixed(2)} s con l'auto che va`);
    assert.ok(strappi < 0.5, `seme ${seme}: frenate di colpo per ${strappi.toFixed(2)} s`);
  }
});

test('fermi col cruscotto a zero: l\'accelerometro storto e il GPS che balla non fanno partire la freccia', () => {
  // Dal campo, a 0 km/h: «improvvisamente corre da sola la freccia anche
  // quando la macchina è ferma». L'accelerometro del telefono con uno
  // scarto fisso in avanti (0,3 m/s²), il GPS che balla di qualche metro e
  // dice qualche decimo di velocità, il cruscotto che dice zero.
  let seme = 7;
  const rnd = () => (seme = (seme * 16807) % 2147483647) / 2147483647;
  const f = new FiltroSullaStrada();
  let prima = null, ultima = null;
  for (let t = 0; t <= 60000; t += 16) {
    if (t % 1000 < 16) f.misura({ metri: 100 + (rnd() - 0.5) * 8, alle: t - 800, v: 0.2 + rnd() * 0.6, precisione: 6 }, t);
    if (t % 200 < 16) f.velocitaAuto(0, t - 20, t);
    if (t % 64 < 16) f.accelerazione(0.3 + (rnd() - 0.5) * 0.4, t, t, 1);
    const s = f.passo(t);
    if (s !== null && prima === null && t > 3000) prima = s;
    if (s !== null) ultima = s;
  }
  assert.ok(Math.abs(ultima - prima) < 2, `in un minuto da fermi si è mossa di ${(ultima - prima).toFixed(1)} m`);
});

test('col solo GPS, fermi dopo un buco: la freccia rimasta avanti torna, piano', () => {
  // «O corre troppo o è ferma.» A 12 m/s il GPS tace due secondi e mezzo,
  // poi dice che l'auto si è fermata: la freccia era già trenta metri oltre,
  // e restava lì, ferma, finché non si ripartiva.
  const f = new FiltroSullaStrada();
  let s = null;
  let prima = null;
  let indietro = 0;
  for (let t = 0; t <= 30_000; t += 33) {
    const k = t / 1000;
    if (t % 1000 < 33 && (k < 6 || k > 8.5)) f.misura({ metri: k < 6 ? 12 * k : 76, alle: t, v: k < 6 ? 12 : 0, precisione: 5 }, t);
    s = f.passo(t);
    if (prima !== null) indietro = Math.max(indietro, (prima - s) / 0.033);
    prima = s;
  }
  assert.ok(s - 76 <= INDIETRO_AL_PIU_M + 1, `la freccia e' ${(s - 76).toFixed(1)} m oltre l'auto ferma`);
  assert.ok(indietro <= 2.05, `torna indietro a ${indietro.toFixed(1)} m/s`);
});

test('il GPS che tace non fa accelerare la stima da sola (senza accelerometro)', () => {
  const f = new FiltroSullaStrada();
  for (let k = 0; k <= 5; k++) f.misura({ metri: k * k, alle: k * 1000, v: 2 * k, precisione: 5 }, k * 1000);
  f.passo(5_000);
  assert.ok(f.x[2] > 0.5, `accelera: ${f.x[2].toFixed(2)} m/s²`);
  f.passo(6_500);
  assert.ok(f.x[2] <= 0, `dopo un secondo e mezzo di silenzio: ${f.x[2].toFixed(2)} m/s²`);
});

test('in città col solo GPS (niente cruscotto, niente accelerometro): meno ferma, meno di corsa', () => {
  // La prova di città qui sopra ha l'accelerometro; senza, coi fix che
  // arrivano a sbalzi e qualche buco, la freccia si fermava e ripartiva.
  const fasi = [
    [3, 0], [4, 2.0], [6, 0], [3, -2.7], [4, 0],
    [3, 2.5], [2, 0], [1.5, -2], [2, 0.5], [3, 1.5], [5, 0], [2, -1.2], [3, 0.8], [4, 0], [3.5, -2.8], [3, 0],
    [2, 1.8], [1.5, -1.5], [1, 0], [2, 1.5], [3, 0], [2.5, -3], [5, 0],
  ];
  const strada = [[2, 0], [10, 2.5], [60, 0], [5, -1], [20, 0], [5, 1], [20, 0]];
  const misura = (fasi) => {
    const vero = (t) => {
      let s = 0, v = 0, resto = t;
      for (const [d, acc] of fasi) {
        const q = Math.min(resto, d);
        const vq = v + acc * q;
        if (vq < 0) {
          const t0 = v / -acc;
          s += v * t0 + 0.5 * acc * t0 * t0;
          v = 0;
        } else {
          s += v * q + 0.5 * acc * q * q;
          v = vq;
        }
        resto -= q;
        if (resto <= 0) break;
      }
      return { s, v };
    };
    const durata = fasi.reduce((x, [d]) => x + d, 0);
    let ferma = 0, corre = 0;
    for (const seme of [3, 5, 7, 11]) {
      let x = seme;
      const u = () => (x = (x * 16807) % 2147483647) / 2147483647;
      const g = () => Math.sqrt(-2 * Math.log(u() + 1e-12)) * Math.cos(2 * Math.PI * u());
      const f = new FiltroSullaStrada();
      const T0 = 1_000_000;
      const coda = [];
      let fix = T0, e = 0, prima = null;
      for (let t = T0; t <= T0 + durata * 1000; t += 33) {
        const k = (t - T0) / 1000;
        while (fix <= t) {
          e = 0.8 * e + 0.6 * g();
          const p = vero(Math.max(0, (fix - T0) / 1000 - 0.9));
          let arriva = fix + 80 + u() * 700;
          if (u() < 0.1) arriva += 1500 + u() * 1500;
          coda.push({ arriva, metri: p.s + e * 4, alle: fix, v: Math.max(0, p.v + g() * 0.3) });
          fix += 1000;
        }
        coda.sort((a, b) => a.arriva - b.arriva);
        while (coda.length && coda[0].arriva <= t) {
          const l = coda.shift();
          f.misura({ metri: l.metri, alle: l.alle, v: l.v, precisione: 5 }, t);
        }
        const s = f.passo(t);
        if (prima !== null && k > 6) {
          const v = (s - prima) / 0.033;
          const ora = vero(k);
          if (v < 0.5 && ora.v > 3) ferma += 0.033;
          if (ora.v > 3 && v > ora.v * 1.4 + 1) corre += 0.033;
        }
        prima = s;
      }
    }
    return { ferma, corre };
  };
  const citta = misura(fasi);
  const fuori = misura(strada);
  // Prima: in città ferma 26 s su 250, fuori città di corsa 4 s su 460.
  assert.ok(citta.ferma < 21, `in città ferma per ${citta.ferma.toFixed(1)} s con l'auto che va`);
  assert.ok(fuori.corre < 1.5, `fuori città di corsa per ${fuori.corre.toFixed(1)} s`);
});
