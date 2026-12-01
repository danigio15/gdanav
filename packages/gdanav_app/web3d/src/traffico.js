// Il traffico della vista «Corsie»: le code di TomTom come una tinta della
// corsia vera, sull'asfalto di OpenStreetMap.
//
// «Controlla le linee del traffico nella visualizzazione corsia: non mi
// piacciono, oltre a non essere coincidenti con l'asfalto.» Le linee del
// traffico hanno la geometria delle strade di TomTom, non quella di
// OpenStreetMap che la vista disegna: spostate anche di cinque, otto metri,
// tagliano gli incroci e le rotonde a modo loro. Appoggiate punto per punto
// sulla strada più vicina restavano strisce strette accanto all'asfalto, sul
// marciapiede e sulle case, incrociate nelle rotonde; e i due sensi di una
// strada non stavano ognuno nella sua metà.
//
// Qui la linea di TomTom dice solo quale via ha la coda, in che senso e da
// dove a dove: per ogni suo punto la via (con le corsie) sotto, nel verso
// giusto, e la scelta migliore lungo tutta la linea ([lineaSulleVie]); poi
// la tinta si disegna lungo la via stessa ([tinta]), nella metà della
// carreggiata del suo senso (sui sensi unici in mezzo), larga quanto le
// corsie di quel senso meno un margine. Agli incroci veri e sugli anelli
// delle rotonde la tinta si ferma prima dell'asfalto delle altre vie
// ([incroci]): lì la linea di TomTom non dice a quale ramo appartiene la
// coda, e meglio interrompere che disegnare fuori strada. Dove la strada
// prosegue dritta e se ne stacca solo una laterale, continua.
// Dove sotto non c'è nessuna via, niente.
//
// Parti pure (niente three.js, niente pagina): le usa `principale.js`, che
// mette le quote e fa il nastro.

import { bordiCorsie, infittisci, larghezzaCorsie, normali, progressive, spostamentoRaccordo } from './corsie.js';

/** Un punto della linea di TomTom ogni tanti metri. */
export const PASSO_TRAFFICO_M = 4;
/** Fin dove fuori dall'asfalto di una via la linea di TomTom può esserle (m): la sua mappa è spostata anche di otto metri dall'asse. */
const DAL_BORDO_M = 6;
/**
 * E dall'anello di una rotonda: TomTom le disegna spesso più larghe (o più
 * strette) di dieci metri e più (vedi `ANELLO_AL_PIU_M` in corsie.js). Lì
 * non si sbaglia via: l'anello è a senso unico e gira come la linea.
 */
const DAL_BORDO_ANELLO_M = 10;
/** Il verso della linea e quello della via, al più così storti (coseno: una quarantina di gradi). */
const COS_MIN = 0.75;
/** Un punto senza via costa tanto: una via un po' storta o un po' lontana vale di più. */
const COSTO_SENZA = 3.5;
/** E per ogni metro fuori dall'asfalto, e per lo storto. */
const COSTO_FUORI = 0.4;
const COSTO_STORTO = 6;
/** Passare da una via a un'altra; e per ogni metro di salto di lato fra le due (oltre il passo). */
const COSTO_CAMBIO = 2;
const COSTO_SALTO = 3;
/** Una tinta più corta di così (m) non si disegna: un pezzetto fra due incroci è più rumore che coda. */
export const TINTA_MIN_M = 6;
/** Di quanto la tinta sta dentro il suo pezzo di carreggiata, per lato (m): le righe bianche restano fuori. */
export const MARGINE_TINTA_M = 0.3;
/** Agli incroci la tinta si ferma tanto prima dell'asfalto della via che incrocia (m). */
export const PRIMA_DELL_INCROCIO_M = 1;
/** Il passo dei punti della tinta (m). */
export const PASSO_TINTA_M = 2;

/** Mezza la larghezza dell'asfalto di una via con le corsie, dalla sua linea (come `asfaltoDelleCorsie`). */
export function mezzaVia(v) {
  return larghezzaCorsie(v) / 2 + Math.abs(v.posa || 0) + Math.max(...(v.margini ?? [0.35, 0.35]));
}

/** Il punto della via [v] più vicino a [x, y] sul tratto [k-1, k]: distanza, punto, direzione, metri lungo la via. */
function sulTratto(v, k, x, y) {
  const a = v.xy[k - 1];
  const b = v.xy[k];
  const dx = b[0] - a[0];
  const dy = b[1] - a[1];
  const l2 = dx * dx + dy * dy || 1e-9;
  const u = Math.max(0, Math.min(1, ((x - a[0]) * dx + (y - a[1]) * dy) / l2));
  const l = Math.sqrt(l2);
  const qx = a[0] + dx * u;
  const qy = a[1] + dy * u;
  return { d: Math.hypot(x - qx, y - qy), qx, qy, tx: dx / l, ty: dy / l, s: v.sxy[k - 1] + u * l };
}

/** I versi della linea `[[x, y], …]`, punto per punto (fra il punto prima e quello dopo). */
function versi(punti) {
  const n = punti.length;
  return punti.map((_, k) => {
    const a = punti[Math.max(0, k - 1)];
    const b = punti[Math.min(n - 1, k + 1)];
    const l = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1;
    return [(b[0] - a[0]) / l, (b[1] - a[1]) / l];
  });
}

/**
 * Su quali vie corre la linea di TomTom [punti] (`[x, y]` nel verso di
 * marcia, uno ogni [passo] metri): i pezzi `{i, av, s0, s1}`, la via
 * ([indice]: un `IndiceCorsie`), se la si percorre nel suo verso, e da dove
 * a dove (metri lungo la via, `s0 < s1`).
 *
 * Non punto per punto: la scelta migliore lungo tutta la linea (Viterbi), con
 * «nessuna via» fra le scelte. La linea spostata di qualche metro sta più
 * vicina, a tratti, alla via accanto o all'anello della rotonda: cambiare via
 * costa, e saltare di lato costa tanto quanto è il salto. Dentro un incrocio
 * o nell'isola di una rotonda, dove la linea taglia per conto suo, nessuna.
 */
export function lineaSulleVie(punti, indice, passo = PASSO_TRAFFICO_M) {
  const n = punti.length;
  if (n < 2 || !indice) return [];
  const dir = versi(punti);
  const strati = [];
  for (let k = 0; k < n; k++) {
    const [x, y] = punti[k];
    const perVia = new Map();
    for (const [i, kk] of indice.vicini(x, y)) {
      const v = indice.strade[i];
      if (!v.sxy) continue;
      const t = sulTratto(v, kk, x, y);
      const fuori = Math.max(0, t.d - mezzaVia(v));
      if (fuori > (v.anello ? DAL_BORDO_ANELLO_M : DAL_BORDO_M)) continue;
      const cos = t.tx * dir[k][0] + t.ty * dir[k][1];
      if (Math.abs(cos) < COS_MIN || (v.senso && cos < 0)) continue;
      const av = cos > 0;
      const costo = fuori * COSTO_FUORI + COSTO_STORTO * (1 - Math.abs(cos));
      const chiave = i * 2 + (av ? 1 : 0);
      if (costo < (perVia.get(chiave)?.costo ?? Infinity)) perVia.set(chiave, { i, av, t, costo });
    }
    // La prima scelta è sempre «nessuna via».
    const stati = [{ i: -1, costo: COSTO_SENZA }, ...perVia.values()];
    if (k) {
      const prima = strati[k - 1];
      for (const c of stati) {
        let meglio = Infinity;
        let da = 0;
        prima.forEach((p, j) => {
          let cambio = 0;
          if (p.i < 0 || c.i < 0) cambio = p.i === c.i ? 0 : 1;
          else if (p.i !== c.i || p.av !== c.av) cambio = COSTO_CAMBIO + COSTO_SALTO * Math.max(0, Math.hypot(c.t.qx - p.t.qx, c.t.qy - p.t.qy) - passo - 1);
          if (p.tot + cambio < meglio) [meglio, da] = [p.tot + cambio, j];
        });
        c.tot = meglio + c.costo;
        c.da = da;
      }
    } else for (const c of stati) c.tot = c.costo;
    strati.push(stati);
  }
  // All'indietro, la strada migliore.
  const scelte = new Array(n);
  let j = strati[n - 1].reduce((m, c, q, a) => (c.tot < a[m].tot ? q : m), 0);
  for (let k = n - 1; k >= 0; k--) {
    scelte[k] = strati[k][j];
    j = strati[k][j].da;
  }
  // I tratti di fila sulla stessa via, nello stesso verso.
  const pezzi = [];
  for (let k = 0; k < n; ) {
    const c = scelte[k];
    let m = k;
    while (m < n && scelte[m].i === c.i && scelte[m].av === c.av) m++;
    if (c.i >= 0) {
      const v = indice.strade[c.i];
      let s0 = Infinity;
      let s1 = -Infinity;
      for (let q = k; q < m; q++) {
        s0 = Math.min(s0, scelte[q].t.s);
        s1 = Math.max(s1, scelte[q].t.s);
      }
      // Mezzo passo oltre i capi: ogni punto vale per i metri attorno a lui.
      // Un passo intero dove la linea passa a un'altra via: il nodo fra le
      // due sta fra un punto e l'altro, e la tinta ci deve arrivare.
      const oltre0 = k > 0 && scelte[k - 1].i >= 0 ? passo : passo / 2;
      const oltre1 = m < n && scelte[m].i >= 0 ? passo : passo / 2;
      pezzi.push({ i: c.i, av: c.av, s0: Math.max(0, s0 - oltre0), s1: Math.min(v.sxy.at(-1), s1 + oltre1) });
    }
    k = m;
  }
  return pezzi;
}

/** Fin dove dal nodo si guarda per sapere dove va un ramo (m): i nodi fitti di una curva non contano. */
const RAMO_M = 10;
/** Una via prosegue dritta oltre il nodo se piega al più di tanto (radianti, circa 25°). */
const DRITTO_RAD = (25 * Math.PI) / 180;
/** Una laterale sta da una parte della strada se se ne stacca di almeno tanto (seno, circa 12°). */
const DI_LATO_SEN = 0.2;

/**
 * I rami del nodo [q] di [indice]: per ogni via che ci passa (o ci comincia,
 * o ci finisce) i versi in cui se ne va dal nodo, `{j, d}` con [d] il versore
 * verso il punto a [RAMO_M] metri lungo la via.
 */
function ramiDelNodo(indice, q) {
  const out = [];
  for (const [j, kk] of indice.nodi.get(indice.chiaveNodo(q)) ?? []) {
    const w = indice.strade[j];
    for (const passo of [-1, 1]) {
      if (kk + passo < 0 || kk + passo >= w.xy.length) continue;
      let m = kk + passo;
      while (m + passo >= 0 && m + passo < w.xy.length && Math.abs(w.sxy[m] - w.sxy[kk]) < RAMO_M) m += passo;
      const dx = w.xy[m][0] - w.xy[kk][0];
      const dy = w.xy[m][1] - w.xy[kk][1];
      const l = Math.hypot(dx, dy);
      if (l > 1e-6) out.push({ j, d: [dx / l, dy / l] });
    }
  }
  return out;
}

/**
 * Dove la via [i] di [indice] attraversa un incrocio vero: i tratti `[da, a]`
 * (metri lungo la via) in cui la tinta non va, fino a
 * [PRIMA_DELL_INCROCIO_M] oltre l'asfalto delle altre vie del nodo (la più
 * larga). Un incrocio vero è un nodo
 *  - dove la strada non prosegue dritta: la via finisce (o piega di più di
 *    [DRITTO_RAD]) e nessun'altra la continua con lo stesso andamento;
 *  - dove altre vie se ne staccano da tutte e due le parti (una che la
 *    incrocia, due laterali una di fronte all'altra);
 *  - su un anello di rotonda, o all'imbocco.
 * Dove invece la strada prosegue dritta oltre il nodo (la via stessa, o la
 * via che la continua: OpenStreetMap la spezza a ogni cambio di tag) e se ne
 * stacca una laterale da una parte sola, la tinta continua: lì la coda è di
 * quella strada. «Un buco di nove metri nella corsia» a ogni laterale.
 */
export function incroci(indice, i) {
  const v = indice.strade[i];
  const out = [];
  const ultimo = v.xy.length - 1;
  for (let k = 0; k <= ultimo; k++) {
    const altri = (indice.nodi.get(indice.chiaveNodo(v.xy[k])) ?? []).filter(([j]) => j !== i);
    if (!altri.length) continue;
    const rami = ramiDelNodo(indice, v.xy[k]);
    const suoi = rami.filter((r) => r.j === i);
    // La strada che passa: i due rami (quasi) opposti, di cui uno della via.
    let passa = null;
    for (const a of suoi) {
      for (const b of rami) {
        if (b === a || a.d[0] * b.d[0] + a.d[1] * b.d[1] > -Math.cos(DRITTO_RAD)) continue;
        if (!passa || b.j === i) passa = [a, b];
      }
    }
    let vero = !passa || v.anello || altri.some(([j]) => indice.strade[j].anello);
    if (!vero) {
      // Le laterali: da che parte della strada che passa.
      const [a, b] = passa;
      const t = [b.d[0] - a.d[0], b.d[1] - a.d[1]];
      const lt = Math.hypot(t[0], t[1]);
      const parti = new Set();
      for (const r of rami) {
        if (r === a || r === b) continue;
        const sen = (t[0] * r.d[1] - t[1] * r.d[0]) / lt;
        if (Math.abs(sen) >= DI_LATO_SEN) parti.add(Math.sign(sen));
      }
      vero = parti.size > 1;
    }
    if (!vero) continue;
    const largo = Math.max(...altri.map(([j]) => mezzaVia(indice.strade[j]))) + PRIMA_DELL_INCROCIO_M;
    out.push([v.sxy[k] - largo, v.sxy[k] + largo]);
  }
  return out;
}

/**
 * Il mezzo della tinta (a sinistra della linea della via, nel suo verso) e
 * quanto è larga, per chi percorre la via [v] nel suo verso ([av]) o al
 * contrario: sui sensi unici le corsie tutte; a doppio senso quelle del suo
 * senso, la metà di destra di chi ci va; su una corsia sola per i due sensi,
 * mezza corsia.
 */
export function postoDellaTinta(v, av) {
  const B = bordiCorsie(v);
  const m = 2 * MARGINE_TINTA_M;
  if (v.senso) return { centro: (B.sinistra + B.destra) / 2, largo: Math.max(1, B.sinistra - B.destra - m) };
  if (v.condivisa) return { centro: v.posa + (av ? -v.lw / 4 : v.lw / 4), largo: Math.max(0.8, v.lw / 2 - m) };
  if (av) return { centro: (B.mezzeria + B.destra) / 2, largo: Math.max(1, B.mezzeria - B.destra - m) };
  return { centro: (B.sinistra + B.mezzeria) / 2, largo: Math.max(1, B.sinistra - B.mezzeria - m) };
}

/**
 * I punti della tinta lungo la via [v] da [s0] a [s1] metri, nel verso di
 * chi la percorre ([av]): la linea della via (spostata del raccordo, come
 * l'asfalto disegnato) spostata di lato fino al mezzo della sua metà.
 * Restituisce `{punti, largo}`.
 */
export function tinta(v, av, s0, s1, passo = PASSO_TINTA_M) {
  const p = v.xy;
  const S = v.sxy;
  const L = S.at(-1);
  const a = (s) => {
    let k = 1;
    while (k < p.length - 1 && S[k] < s) k++;
    const u = Math.max(0, Math.min(1, (s - S[k - 1]) / (S[k] - S[k - 1] || 1e-9)));
    return [p[k - 1][0] + (p[k][0] - p[k - 1][0]) * u, p[k - 1][1] + (p[k][1] - p[k - 1][1]) * u];
  };
  const linea = [a(s0)];
  for (let k = 0; k < p.length; k++) if (S[k] > s0 + 0.05 && S[k] < s1 - 0.05) linea.push(p[k]);
  linea.push(a(s1));
  const fitta = infittisci(linea, passo);
  const ss = progressive(fitta);
  const nn = normali(fitta);
  const { centro, largo } = postoDellaTinta(v, av);
  const punti = fitta.map((q, k) => {
    const o = centro + (v.raccordo ? spostamentoRaccordo(v.raccordo, s0 + ss[k], L) : 0);
    return [q[0] + nn[k][0] * o, q[1] + nn[k][1] * o];
  });
  return { punti: av ? punti : punti.reverse(), largo };
}

/** I livelli in ordine di quanto contano: dove due linee dicono cose diverse vince la più grave (la chiusura, poi i lavori, poi la coda ferma…). */
const GRAVITA = { 1: 1, 2: 2, 3: 3, 5: 4, 4: 5 };
const DA_GRAVITA = [0, 1, 2, 3, 5, 4];

/**
 * Il traffico della vista «Corsie»: le [linee] di TomTom (`{punti, livello}`,
 * punti `[x, y]` nel verso di marcia ogni [passo] metri; livello 1 rallenta,
 * 2-3 fermo, 4 chiuso, 5 lavori) sulle vie di [indice]. Restituisce le
 * tinte `{via, av, punti, largo, code, continua}`: i punti lungo la via
 * (vedi [tinta]), le code `[[da, a, livello]]` in metri lungo i punti, e se
 * il primo e l'ultimo capo continuano in un'altra via senza incrocio.
 *
 * [percorso]: dove passa il percorso, `Map` da `"<id della via>:<1|0>"` ai
 * tratti `[da, a]` (vedi [trattiDelPercorso]): lì il traffico lo dice già la
 * fascia, coi suoi colori, e una tinta sotto lei non serve. L'altro senso
 * della stessa strada sì.
 */
export function trafficoSulleVie(linee, indice, { passo = PASSO_TRAFFICO_M, percorso = null } = {}) {
  if (!indice) return [];
  // Per ogni via e senso, metro per metro, il livello più grave.
  const perVia = new Map();
  for (const { punti, livello } of linee) {
    for (const q of lineaSulleVie(punti, indice, passo)) {
      const v = indice.strade[q.i];
      if (v.galleria) continue;
      const chiave = q.i * 2 + (q.av ? 1 : 0);
      if (!perVia.has(chiave)) perVia.set(chiave, { i: q.i, av: q.av, metri: new Uint8Array(Math.ceil(v.sxy.at(-1)) + 1) });
      const m = perVia.get(chiave).metri;
      const g = GRAVITA[livello] ?? 1;
      const fino = q.s1 >= v.sxy.at(-1) - 0.01 ? m.length - 1 : Math.floor(q.s1);
      for (let s = Math.ceil(q.s0); s <= Math.min(m.length - 1, fino); s++) if (m[s] < g) m[s] = g;
    }
  }
  const out = [];
  const tagli = new Map();
  for (const { i, av, metri } of perVia.values()) {
    const v = indice.strade[i];
    if (!tagli.has(i)) tagli.set(i, incroci(indice, i));
    const via = [...tagli.get(i), ...(percorso?.get(`${v.id}:${av ? 1 : 0}`) ?? [])];
    for (const [da, a] of via) metri.fill(0, Math.max(0, Math.ceil(da)), Math.max(0, Math.min(metri.length, Math.floor(a) + 1)));
    // I tratti di fila con la coda; ognuno una tinta, coi suoi livelli.
    for (let s = 0; s < metri.length; ) {
      if (!metri[s]) {
        s++;
        continue;
      }
      let e = s;
      while (e < metri.length && metri[e]) e++;
      const s0 = s;
      const s1 = Math.min(v.sxy.at(-1), e - 1);
      s = e;
      if (s1 - s0 < TINTA_MIN_M) continue;
      const t = tinta(v, av, s0, s1);
      // Le code lungo i punti (contati nel verso di marcia).
      const L = s1 - s0;
      const code = [];
      for (let q = s0; q <= s1; ) {
        let r = q;
        while (r <= s1 && metri[r] === metri[q]) r++;
        const [da, a] = av ? [q - s0, Math.min(L, r - s0)] : [s1 - Math.min(s1, r), s1 - q];
        code.push([Math.max(0, da), a + (a >= L ? 1 : 0), DA_GRAVITA[metri[q]]]);
        q = r;
      }
      // I capi che continuano nella via dopo (al nodo nessun incrocio vero):
      // lì la tinta non sfuma, o fra le due vie restava un'ombra.
      const Lv = v.sxy.at(-1);
      const continua = (sv, k) => Math.abs(sv - (k ? Lv : 0)) < 0.5 && !via.some(([p, q]) => p <= (k ? Lv : 0) && q >= (k ? Lv : 0)) && (indice.nodi.get(indice.chiaveNodo(v.xy[k ? v.xy.length - 1 : 0])) ?? []).some(([j]) => j !== i);
      const [c0, c1] = [continua(s0, 0), continua(s1, 1)];
      out.push({ via: v.id, av, punti: t.punti, largo: t.largo, code, continua: av ? [c0, c1] : [c1, c0] });
    }
  }
  return out;
}

/**
 * Dove passa il percorso, via per via: per i punti [punti] (`[x, y]`) e la
 * via sotto ognuno ([vie]: indici in [indice], -1 dove non si sa; come le dà
 * `corsieLungoIlPercorso`), la `Map` da `"<id della via>:<1|0>"` (1 nel suo
 * verso) ai tratti `[da, a]` in metri lungo la via, con [oltre] metri in più
 * ai due capi.
 */
export function trattiDelPercorso(punti, vie, indice, oltre = 4) {
  const out = new Map();
  if (!indice) return out;
  const dir = versi(punti);
  let corrente = null;
  for (let k = 0; k < punti.length; k++) {
    const i = vie[k];
    const v = i >= 0 ? indice.strade[i] : null;
    if (!v?.sxy) {
      corrente = null;
      continue;
    }
    let t = null;
    for (let kk = 1; kk < v.xy.length; kk++) {
      const c = sulTratto(v, kk, punti[k][0], punti[k][1]);
      if (!t || c.d < t.d) t = c;
    }
    const av = t.tx * dir[k][0] + t.ty * dir[k][1] > 0;
    const chiave = `${v.id}:${av ? 1 : 0}`;
    if (corrente?.chiave !== chiave) {
      corrente = { chiave, tratto: [t.s - oltre, t.s + oltre] };
      if (!out.has(chiave)) out.set(chiave, []);
      out.get(chiave).push(corrente.tratto);
    }
    corrente.tratto[0] = Math.min(corrente.tratto[0], t.s - oltre);
    corrente.tratto[1] = Math.max(corrente.tratto[1], t.s + oltre);
  }
  return out;
}

// ── Il traffico dal vivo lungo il percorso ──────────────────────────────

/** Fin dove dalla linea del percorso una linea del traffico le corre lungo (m): TomTom è spostato come lui. */
const LUNGO_IL_PERCORSO_M = 12;
/** E almeno tanti punti di fila (un incrocio di traverso, o uno sfioro, non è la stessa strada). */
const LUNGO_IL_PERCORSO_PUNTI = 3;

/**
 * Le code dal vivo lungo il percorso. «Sono bloccato nel traffico ma la
 * linea è verde»: le code del percorso sono quelle del calcolo, di qualche
 * minuto prima; le linee del traffico che cadevano lungo il percorso si
 * buttavano via («lo dice già il percorso»), e con loro la coda di adesso.
 *
 * [linea]: il percorso (una `Linea`), da [da] ad [a] metri; [linee]: quelle
 * del traffico (`{punti, livello}`, i punti nel verso di marcia ogni
 * [passo] metri). Una linea vale per il percorso dove almeno
 * [LUNGO_IL_PERCORSO_PUNTI] suoi punti di fila stanno entro
 * [LUNGO_IL_PERCORSO_M] metri da lui e vanno nel suo verso (l'altro senso
 * della stessa strada no). Restituisce i tratti `[da, a, livello]` in metri
 * lungo il percorso.
 */
export function codeLungoIlPercorso(linea, linee, da, a, { passo = PASSO_TRAFFICO_M, entro = LUNGO_IL_PERCORSO_M } = {}) {
  const fine = Math.min(a, linea.lunghezza);
  if (!(fine > da) || !linee.length) return [];
  // Il percorso a punti, ogni metro e mezzo, in una griglia.
  const cella = entro;
  const griglia = new Map();
  const campioni = [];
  for (let s = da; s <= fine; s += 1.5) {
    const [x, y] = linea.a(s);
    const [x0, y0] = linea.a(Math.max(0, s - 3));
    const [x1, y1] = linea.a(Math.min(linea.lunghezza, s + 3));
    const l = Math.hypot(x1 - x0, y1 - y0) || 1;
    const c = { s, x, y, tx: (x1 - x0) / l, ty: (y1 - y0) / l };
    campioni.push(c);
    const k = `${Math.floor(x / cella)},${Math.floor(y / cella)}`;
    if (!griglia.has(k)) griglia.set(k, []);
    griglia.get(k).push(c);
  }
  const vicino = (x, y, tx, ty) => {
    let meglio = null;
    const cx = Math.floor(x / cella);
    const cy = Math.floor(y / cella);
    for (let ox = -1; ox <= 1; ox++) {
      for (let oy = -1; oy <= 1; oy++) {
        for (const c of griglia.get(`${cx + ox},${cy + oy}`) ?? []) {
          const d = Math.hypot(c.x - x, c.y - y);
          if (d > entro || c.tx * tx + c.ty * ty < 0.7) continue;
          if (!meglio || d < meglio.d) meglio = { s: c.s, d };
        }
      }
    }
    return meglio;
  };
  const out = [];
  for (const { punti, livello } of linee) {
    const dir = versi(punti);
    let fila = [];
    const chiudi = () => {
      if (fila.length >= LUNGO_IL_PERCORSO_PUNTI) {
        const ss = fila.map((q) => q.s);
        out.push([Math.max(da, Math.min(...ss) - passo / 2), Math.min(fine, Math.max(...ss) + passo / 2), livello]);
      }
      fila = [];
    };
    punti.forEach(([x, y], k) => {
      const q = vicino(x, y, dir[k][0], dir[k][1]);
      if (q) fila.push(q);
      else chiudi();
    });
    chiudi();
  }
  return out;
}

/**
 * Le code del percorso [code] (`[da, a, livello]`, quelle del calcolo) con
 * quelle dal vivo [flusso]: dove una sola delle due dice coda, quella; dove
 * tutte e due, la più grave. In ordine, senza sovrapposizioni.
 */
export function uniscIlFlusso(code = [], flusso = []) {
  const tutte = [...code, ...flusso].filter(([da, a, l]) => a > da && l > 0);
  if (!flusso.length) return code;
  const tagli = [...new Set(tutte.flatMap(([da, a]) => [da, a]))].sort((p, q) => p - q);
  const out = [];
  for (let j = 0; j + 1 < tagli.length; j++) {
    const [da, a] = [tagli[j], tagli[j + 1]];
    const m = (da + a) / 2;
    let l = 0;
    for (const [p, q, lv] of tutte) if (m >= p && m < q && lv > l) l = lv;
    if (!l) continue;
    const ultima = out.at(-1);
    if (ultima && ultima[1] === da && ultima[2] === l) ultima[1] = a;
    else out.push([da, a, l]);
  }
  return out;
}
