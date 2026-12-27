import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gdanav_core/gdanav_core.dart';

import '../componenti/riquadro_manovra.dart' show DimensioneIndicazioni;
import '../mappa/controllo_mappa.dart' show VistaMappa;
import '../mappa/segnaposto.dart';
import '../servizi.dart';
import 'gestore_risparmio.dart';
import 'gestore_ztl.dart';
import 'licenza.dart';
import 'scelte_avvisi.dart';
import 'voce.dart';

/// Quello che l'app ricorda: l'abbinamento con Home Assistant (contiene la
/// chiave, quindi sta nel portachiavi del telefono) e come è messo lo switch.
class Archivio {
  Archivio([FlutterSecureStorage? portachiavi]) : _p = portachiavi ?? const FlutterSecureStorage();

  final FlutterSecureStorage _p;

  static const _abbinamento = 'abbinamento_home_assistant';
  static const _fonte = 'fonte_dati_auto';
  static const _veicolo = 'veicolo';
  static const _preferenze = 'preferenze_ricarica';
  static const _opzioniPercorso = 'opzioni_percorso';
  static const _premium = 'premium';
  static const _segnaposto = 'segnaposto';
  static const _luoghi = 'luoghi';
  static const _spazioDeiLuoghi = 'luoghi_spazio';
  static const _luoghiEreditati = 'luoghi_ereditati';
  static const _autoGdahome = 'auto_gdahome';
  static const _veicoloDaGdahome = 'veicolo_da_gdahome';
  static const _veicoloPrimaDiGdahome = 'veicolo_prima_di_gdahome';
  static const _telefono = 'licenza_telefono';
  static const _gettone = 'licenza_gettone';
  static const _ztl = 'ztl';
  static const _risparmio = 'risparmio';
  static const _voceMuta = 'voce_muta';
  static const _avvisiMuti = 'avvisi_muti';
  static const _avvisiScelti = 'avvisi_scelti';
  static const _volumeVoce = 'voce_volume';
  static const _velocitaVoce = 'voce_velocita';
  static const _voceScelta = 'voce_scelta';
  static const _vistaPiatta = 'vista_2d';
  static const _vista = 'vista_mappa';
  static const _viaggiPianificati = 'viaggi_pianificati';
  // Perché il 3D aumentato non va su questo telefono (la chiave viene da
  // quando era l'interruttore «Mappa 3D», e vale ancora).
  static const _mappa3dEsito = 'mappa_3d_esito';
  static const _vistaPrima = 'vista_mappa_prima';
  static const _dimensioneIndicazioni = 'dimensione_indicazioni';

  Future<Abbinamento?> abbinamento() async {
    final uri = await _p.read(key: _abbinamento);
    if (uri == null) return null;
    try {
      return Abbinamento.daUri(uri);
    } on FormatException {
      return null;
    }
  }

  Future<void> salvaAbbinamento(Abbinamento? a) =>
      a == null ? _p.delete(key: _abbinamento) : _p.write(key: _abbinamento, value: a.uri);

  /// `automatica` oppure il nome di una [TipoSorgente].
  Future<ModalitaFonte> fonte() async {
    final nome = await _p.read(key: _fonte);
    final tipo = TipoSorgente.values.where((t) => t.name == nome).firstOrNull;
    return tipo == null ? const Automatica() : Fissa(tipo);
  }

  Future<void> salvaFonte(ModalitaFonte m) => _p.write(
    key: _fonte,
    value: switch (m) {
      Automatica() => 'automatica',
      Fissa(:final sorgente) => sorgente.name,
    },
  );

  /// I servizi sono cablati in [Servizi]: non si scrivono più a mano.
  Future<Impostazioni> impostazioni() async => Impostazioni.predefinite();

  /// L'auto scelta; il profilo d'esempio finché non se ne sceglie una.
  Future<ProfiloVeicolo> veicolo() async => veicoloPerId(await _p.read(key: _veicolo) ?? '') ?? ProfiloVeicolo.esempio;

  /// Con `null` si torna a nessuna auto scelta: il profilo d'esempio.
  Future<void> salvaVeicolo(ProfiloVeicolo? v) =>
      v == null ? _p.delete(key: _veicolo) : _p.write(key: _veicolo, value: v.id);

  /// Se un'auto è stata scelta davvero (a mano o dalla plancia di GdAHome):
  /// finché no, [veicolo] è solo il profilo d'esempio.
  Future<bool> veicoloScelto() async => await _p.read(key: _veicolo) != null;

  /// L'ultima auto vista nella plancia di GdAHome (marca, modello, kWh):
  /// quando cambia, cambia anche la tua auto.
  Future<String?> autoGdahome() => _p.read(key: _autoGdahome);

  /// Con `null` la si dimentica: se quell'auto torna nella plancia, vale
  /// come un'auto nuova.
  Future<void> salvaAutoGdahome(String? chiave) =>
      chiave == null ? _p.delete(key: _autoGdahome) : _p.write(key: _autoGdahome, value: chiave);

  /// Quello che [veicoloDaGdahome] dice di un'auto scelta a mano.
  static const sceltoAMano = '-';

  /// Chi ha messo l'auto scelta: l'id dell'auto, se l'ha messa la plancia di
  /// GdAHome; [sceltoAMano] se è stata scelta in «La tua auto»; `null` se non
  /// si sa (un'installazione di prima, che non lo scriveva). Serve quando
  /// dalla plancia l'auto sparisce: quella messa da GdAHome se ne va con lei,
  /// quella scelta a mano resta.
  Future<String?> veicoloDaGdahome() => _p.read(key: _veicoloDaGdahome);

  Future<void> salvaVeicoloDaGdahome(String? id) =>
      id == null ? _p.delete(key: _veicoloDaGdahome) : _p.write(key: _veicoloDaGdahome, value: id);

  /// L'auto scelta a mano che la plancia di GdAHome ha sostituito con la sua:
  /// torna quando dalla plancia l'auto sparisce.
  Future<String?> veicoloPrimaDiGdahome() => _p.read(key: _veicoloPrimaDiGdahome);

  Future<void> salvaVeicoloPrimaDiGdahome(String? id) =>
      id == null ? _p.delete(key: _veicoloPrimaDiGdahome) : _p.write(key: _veicoloPrimaDiGdahome, value: id);

  /// Auto elettrica (con soste di ricarica e batteria) o termica
  /// (benzina, diesel, GPL, ibrida): navigatore normale. Di base elettrica.
  Future<bool> elettrica() async => await _p.read(key: 'tipo_auto') != 'termica';

  /// Auto termica: il carburante che fa, per i prezzi dei distributori.
  Future<Carburante> carburante() async {
    final nome = await _p.read(key: 'carburante');
    return Carburante.values.where((c) => c.name == nome).firstOrNull ?? Carburante.benzina;
  }

  Future<void> salvaCarburante(Carburante c) => _p.write(key: 'carburante', value: c.name);

  /// Auto termica ibrida (full hybrid o e-Power). Di base no.
  Future<bool> ibrida() async => await _p.read(key: 'ibrida') == 'si';

  Future<void> salvaIbrida(bool si) => _p.write(key: 'ibrida', value: si ? 'si' : 'no');

  /// Auto termica plug-in (anche alla presa). Di base no.
  Future<bool> plugin() async => await _p.read(key: 'plugin') == 'si';

  Future<void> salvaPlugin(bool si) => _p.write(key: 'plugin', value: si ? 'si' : 'no');

  Future<void> salvaElettrica(bool si) =>
      si ? _p.delete(key: 'tipo_auto') : _p.write(key: 'tipo_auto', value: 'termica');

  Future<PreferenzeRicarica> preferenze() async {
    final testo = await _p.read(key: _preferenze);
    if (testo == null) return const PreferenzeRicarica();
    try {
      return PreferenzeRicarica.daJson(jsonDecode(testo) as Map<String, Object?>);
    } on FormatException {
      return const PreferenzeRicarica();
    }
  }

  Future<void> salvaPreferenze(PreferenzeRicarica p) async {
    await _p.write(key: _preferenze, value: jsonEncode(p.toJson()));
    preferenzeCambiate.value++;
  }

  /// Cresce a ogni scelta salvata in «Ricarica». Chi mostra colonnine
  /// filtrate (la mappa, quelle intorno a te) la ascolta e rifà l'elenco
  /// subito, invece di aspettare il prossimo spostamento.
  static final preferenzeCambiate = ValueNotifier<int>(0);

  /// Veloce o risparmio, pedaggi, autostrade, traghetti.
  Future<OpzioniPercorso> opzioniPercorso() async {
    final testo = await _p.read(key: _opzioniPercorso);
    if (testo == null) return const OpzioniPercorso();
    try {
      return OpzioniPercorso.daJson(jsonDecode(testo) as Map<String, Object?>);
    } catch (_) {
      return const OpzioniPercorso();
    }
  }

  /// GdANav Premium comprato: si ricorda anche senza rete (il Play Store lo
  /// riconferma all'avvio).
  Future<bool> premium() async => await _p.read(key: _premium) == 'sì';

  Future<void> salvaPremium(bool v) => v ? _p.write(key: _premium, value: 'sì') : _p.delete(key: _premium);

  /// La voce del navigatore: resta spenta anche quando l'app viene riavviata.
  Future<bool> voceMuta() async => await _p.read(key: _voceMuta) == 'sì';

  Future<void> salvaVoceMuta(bool v) => v ? _p.write(key: _voceMuta, value: 'sì') : _p.delete(key: _voceMuta);

  /// L'audio della guida: due chiavi, la voce di guida e gli avvisi.
  ///
  /// La voce di guida resta in `voce_muta`, la chiave di quando il muto era
  /// uno solo: chi aveva silenziato la voce la ritrova spenta, e con gli
  /// avvisi accesi, perché la chiave degli avvisi non l'ha mai scritta
  /// nessuno. Gli avvisi da soli spenti con la voce accesa non si possono
  /// scegliere: lì vince la voce.
  Future<ModoAudio> modoAudio() async {
    if (!await voceMuta()) return ModoAudio.tutto;
    return await _p.read(key: _avvisiMuti) == 'sì' ? ModoAudio.silenzio : ModoAudio.soloAvvisi;
  }

  Future<void> salvaModoAudio(ModoAudio m) async {
    await salvaVoceMuta(m.senzaGuida);
    await (m.senzaAvvisi ? _p.write(key: _avvisiMuti, value: 'sì') : _p.delete(key: _avvisiMuti));
  }

  /// Volume e velocità della voce di guida (vedi [regolazioniVoce]).
  Future<(VolumeVoce, VelocitaVoce)> regolazioniDellaVoce() async {
    final v = await _p.read(key: _volumeVoce);
    final r = await _p.read(key: _velocitaVoce);
    return (
      VolumeVoce.values.where((x) => x.name == v).firstOrNull ?? VolumeVoce.alto,
      VelocitaVoce.values.where((x) => x.name == r).firstOrNull ?? VelocitaVoce.normale,
    );
  }

  Future<void> salvaRegolazioniDellaVoce((VolumeVoce, VelocitaVoce) r) async {
    await _p.write(key: _volumeVoce, value: r.$1.name);
    await _p.write(key: _velocitaVoce, value: r.$2.name);
  }

  /// La voce scelta per la guida (vedi [voceScelta]); `null` la predefinita.
  Future<VoceDelTelefono?> voceDiGuida() async => VoceDelTelefono.daJson(await _p.read(key: _voceScelta));

  Future<void> salvaVoceDiGuida(VoceDelTelefono? v) async =>
      v == null ? _p.delete(key: _voceScelta) : _p.write(key: _voceScelta, value: v.json);

  /// Quanto è grande il riquadro della manovra in guida (vedi
  /// [DimensioneIndicazioni]); di base automatica.
  Future<DimensioneIndicazioni> dimensioneIndicazioni() async {
    final nome = await _p.read(key: _dimensioneIndicazioni);
    return DimensioneIndicazioni.values.where((d) => d.name == nome).firstOrNull ?? DimensioneIndicazioni.automatica;
  }

  Future<void> salvaDimensioneIndicazioni(DimensioneIndicazioni d) => d == DimensioneIndicazioni.automatica
      ? _p.delete(key: _dimensioneIndicazioni)
      : _p.write(key: _dimensioneIndicazioni, value: d.name);

  /// Gli avvisi della guida, uno per uno (vedi [ScelteAvvisi]).
  Future<Map<Avviso, ComeAvvisare>> scelteAvvisi() async => ScelteAvvisi.daJson(await _p.read(key: _avvisiScelti));

  Future<void> salvaScelteAvvisi(ScelteAvvisi s) => _p.write(key: _avvisiScelti, value: s.aJson());

  /// Gli avvisi di casa in guida (dentro GdAHome): il JSON di
  /// `SceltaAvvisiDiCasa`. `null` mai scelti: tutti, di serie.
  Future<String?> avvisiDiCasa() => _p.read(key: 'avvisi_di_casa');

  Future<void> salvaAvvisiDiCasa(String json) => _p.write(key: 'avvisi_di_casa', value: json);

  /// La taratura dell'accelerometro nel supporto (JSON di
  /// `AccelerazioneDiMarcia.taratura`): si riprende al viaggio dopo.
  Future<String?> taraturaAccelerometro() => _p.read(key: 'taratura_accelerometro');

  Future<void> salvaTaraturaAccelerometro(String json) => _p.write(key: 'taratura_accelerometro', value: json);

  /// La musica nel navigatore: accesa di serie, si scrive solo spenta.
  Future<bool> musicaNelNavigatore() async => await _p.read(key: 'musica_nel_navigatore') != 'no';

  Future<void> salvaMusicaNelNavigatore(bool si) =>
      si ? _p.delete(key: 'musica_nel_navigatore') : _p.write(key: 'musica_nel_navigatore', value: 'no');

  /// Se l'invito a dare il permesso per la musica si è già visto: una volta.
  Future<bool> invitoMusicaVisto() async => await _p.read(key: 'invito_musica') == 'sì';

  Future<void> salvaInvitoMusicaVisto() => _p.write(key: 'invito_musica', value: 'sì');

  /// Le radio e le playlist della casa suonate per ultime (gli id della
  /// casa), la più recente prima: in auto vengono per prime.
  Future<List<String>> ultimeDallaCasa() async {
    try {
      final grezzo = jsonDecode(await _p.read(key: 'musica_di_casa_ultime') ?? '[]');
      return [
        for (final v in grezzo is List ? grezzo : const [])
          if (v is String) v,
      ];
    } on FormatException {
      return const [];
    }
  }

  Future<void> salvaUltimeDallaCasa(List<String> id) => _p.write(key: 'musica_di_casa_ultime', value: jsonEncode(id));

  /// Come si guarda la mappa: 2D, 3D, immersiva, 3D aumentato o corsie
  /// ([VistaMappa]). Si ricorda, e vale anche fuori dalla guida. Di partenza
  /// 3D, come sullo schermo dell'auto. Prima c'erano solo 2D e 3D, e si
  /// scriveva solo chi l'aveva voluta piatta: quella scelta vale ancora.
  Future<VistaMappa> vistaMappa() async {
    final scritta = await _p.read(key: _vista);
    final v = scritta != null
        ? VistaMappa.daNome(scritta)
        : await _p.read(key: _vistaPiatta) == 'sì'
        ? VistaMappa.piatta
        : VistaMappa.inclinata;
    vistaScelta.value = v;
    return v;
  }

  Future<void> salvaVistaMappa(VistaMappa v) async {
    await _p.write(key: _vista, value: v.name);
    await _p.delete(key: _vistaPiatta);
    if (!v.scena3d) await _p.write(key: _vistaPrima, value: v.name);
    vistaScelta.value = v;
  }

  /// L'ultima vista scelta che non è il 3D aumentato: se il 3D aumentato si
  /// ferma si torna lì (`null`: mai scelta, si torna al 3D).
  Future<VistaMappa?> vistaPrimaDellAumentata() async => switch (await _p.read(key: _vistaPrima)) {
    final n? => VistaMappa.daNome(n),
    null => null,
  };

  /// L'ultima vista letta o scelta sul telefono, per chi la segue da fuori
  /// (lo schermo dell'auto prende l'aspetto 3D col 3D aumentato).
  static final vistaScelta = ValueNotifier<VistaMappa?>(null);

  /// Perché il 3D aumentato non va su questo telefono (`null`: va, o non ci
  /// si è ancora provato): «lento», «webgl2», «software»…
  Future<String?> aumentataNonVa() => _p.read(key: _mappa3dEsito);

  /// Il 3D aumentato su questo telefono non va ([motivo]): la voce resta
  /// spenta finché non si riprova a mano.
  Future<void> salvaAumentataNonVa(String motivo) => _p.write(key: _mappa3dEsito, value: motivo);

  /// «Riprova»: si dimentica che non andava.
  Future<void> dimenticaAumentataNonVa() => _p.delete(key: _mappa3dEsito);

  /// L'identità di questo telefono verso il quadro delle licenze (i codici
  /// regalo): nasce una volta sola e resta qui, col suo segreto.
  Future<IdentitaTelefono> identitaTelefono() async {
    try {
      final j = jsonDecode(await _p.read(key: _telefono) ?? '') as Map<String, Object?>;
      final t = j['telefono'], s = j['segreto'];
      if (t is String && RegExp(r'^tel_[0-9a-f]{32}$').hasMatch(t) && s is String && s.length >= 32) {
        return (telefono: t, segreto: s);
      }
    } catch (_) {}
    final nuova = nuovaIdentitaTelefono();
    await _p.write(key: _telefono, value: jsonEncode({'telefono': nuova.telefono, 'segreto': nuova.segreto}));
    return nuova;
  }

  /// L'ultimo gettone della licenza del telefono (codice regalo), da
  /// verificare a ogni avvio.
  Future<String?> gettoneLicenza() => _p.read(key: _gettone);

  Future<void> salvaGettoneLicenza(String? g) =>
      g == null ? _p.delete(key: _gettone) : _p.write(key: _gettone, value: g);

  Future<void> salvaOpzioniPercorso(OpzioniPercorso o) =>
      _p.write(key: _opzioniPercorso, value: jsonEncode(o.toJson()));

  /// Le ZTL: sulla mappa, gli avvisi e i permessi risposti.
  Future<ScelteZtl> scelteZtl() async {
    final testo = await _p.read(key: _ztl);
    if (testo == null) return const ScelteZtl();
    try {
      return ScelteZtl.daJson(jsonDecode(testo) as Map<String, Object?>);
    } catch (_) {
      return const ScelteZtl();
    }
  }

  Future<void> salvaScelteZtl(ScelteZtl s) => _p.write(key: _ztl, value: jsonEncode(s.toJson()));

  /// Le strade a risparmio: se proporle in guida, e quando valgono.
  Future<SoglieRisparmio> soglieRisparmio() async {
    final testo = await _p.read(key: _risparmio);
    if (testo == null) return const SoglieRisparmio();
    try {
      return soglieDaJson(jsonDecode(testo) as Map<String, Object?>);
    } catch (_) {
      return const SoglieRisparmio();
    }
  }

  Future<void> salvaSoglieRisparmio(SoglieRisparmio s) => _p.write(key: _risparmio, value: jsonEncode(soglieJson(s)));

  Future<Segnaposto> segnaposto() async => Segnaposto.perNome(await _p.read(key: _segnaposto));

  /* I luoghi di uno spazio stanno sotto una chiave loro. Lo spazio vuoto è
   * quello di sempre: gdanav da sola ne ha uno solo. */
  static String _chiaveDeiLuoghi(String spazio) => spazio.isEmpty ? _luoghi : '$_luoghi@$spazio';

  /// Casa, lavoro, i preferiti e le ultime mete, come JSON.
  ///
  /// [spazio] dice di chi sono: dentro GdAHome ogni plancia di ogni casa ha i
  /// suoi (vedi `GestoreLuoghi.cambiaSpazio`).
  Future<Map<String, Object?>> luoghi([String spazio = '']) async {
    final testo = await _p.read(key: _chiaveDeiLuoghi(spazio));
    if (testo == null) return const {};
    try {
      return jsonDecode(testo) as Map<String, Object?>;
    } on FormatException {
      return const {};
    }
  }

  Future<void> salvaLuoghi(Map<String, Object?> j, [String spazio = '']) =>
      _p.write(key: _chiaveDeiLuoghi(spazio), value: jsonEncode(j));

  /// Lo spazio dei luoghi dell'ultima volta: all'avvio si riparte da lì,
  /// senza aspettare che qualcuno lo ridica.
  Future<String> spazioDeiLuoghi() async => await _p.read(key: _spazioDeiLuoghi) ?? '';

  Future<void> salvaSpazioDeiLuoghi(String spazio) =>
      spazio.isEmpty ? _p.delete(key: _spazioDeiLuoghi) : _p.write(key: _spazioDeiLuoghi, value: spazio);

  /// I luoghi di prima degli spazi — quelli comuni a tutti — passano a
  /// [spazio], **una volta sola**: al primo che arriva.
  ///
  /// Chi aveva salvato Casa, Lavoro e le sue mete non deve ritrovarsi a mani
  /// vuote; ma da lì in poi quei luoghi sono suoi e basta, e a un altro
  /// spazio non arrivano. Per questo i comuni si tolgono dopo averli copiati,
  /// e resta scritto chi li ha presi.
  Future<void> ereditaILuoghi(String spazio) async {
    if (spazio.isEmpty) return;
    if (await _p.read(key: _luoghiEreditati) != null) return;
    final comuni = await _p.read(key: _luoghi);
    final chiave = _chiaveDeiLuoghi(spazio);
    if (comuni != null) {
      if (await _p.read(key: chiave) == null) await _p.write(key: chiave, value: comuni);
    }
    await _p.write(key: _luoghiEreditati, value: spazio);
    if (comuni != null) await _p.delete(key: _luoghi);
  }

  /// I viaggi pianificati di GdANav da sola, come JSON (dentro GdAHome
  /// stanno nella casa).
  /// Il viaggio che si sta facendo (`ViaggioInCorso`), per ritrovarlo se
  /// l'app viene chiusa durante una sosta; `null`, nessuno.
  Future<String?> viaggioInCorso() => _p.read(key: 'viaggio_in_corso');

  Future<void> salvaViaggioInCorso(String? json) =>
      json == null ? _p.delete(key: 'viaggio_in_corso') : _p.write(key: 'viaggio_in_corso', value: json);

  Future<String?> viaggiPianificati() => _p.read(key: _viaggiPianificati);

  Future<void> salvaViaggiPianificati(String testo) => _p.write(key: _viaggiPianificati, value: testo);

  /// Il dongle OBD Bluetooth scelto: indirizzo e nome.
  Future<({String id, String nome})?> dongleObd() async {
    final testo = await _p.read(key: 'dongle_obd');
    if (testo == null) return null;
    try {
      final j = jsonDecode(testo) as Map<String, Object?>;
      return (id: j['id']! as String, nome: j['nome'] as String? ?? '');
    } catch (_) {
      return null;
    }
  }

  Future<void> salvaDongleObd(({String id, String nome})? d) => d == null
      ? _p.delete(key: 'dongle_obd')
      : _p.write(key: 'dongle_obd', value: jsonEncode({'id': d.id, 'nome': d.nome}));

  /// La foto della propria auto, come percorso di un file dell'app.
  Future<String?> fotoAuto() => _p.read(key: 'foto_auto');

  Future<void> salvaFotoAuto(String? percorso) =>
      percorso == null ? _p.delete(key: 'foto_auto') : _p.write(key: 'foto_auto', value: percorso);

  /// Il consumo imparato di un modello.
  Future<ConsumoImparato> consumo(String veicolo) async {
    final testo = await _p.read(key: 'consumo_$veicolo');
    if (testo == null) return const ConsumoImparato();
    try {
      return ConsumoImparato.daJson(jsonDecode(testo) as Map<String, Object?>);
    } on FormatException {
      return const ConsumoImparato();
    }
  }

  Future<void> salvaConsumo(String veicolo, ConsumoImparato c) =>
      _p.write(key: 'consumo_$veicolo', value: jsonEncode(c.toJson()));

  Future<void> salvaSegnaposto(Segnaposto s) => _p.write(key: _segnaposto, value: s.name);

  /// L'ultima versione minima detta dal relay: si ricorda perché senza rete
  /// una versione da aggiornare resti bloccata. 0 se non l'ha mai detta.
  Future<int> versioneMinima() async => int.tryParse(await _p.read(key: 'versione_minima') ?? '') ?? 0;

  Future<void> salvaVersioneMinima(int n) => _p.write(key: 'versione_minima', value: '$n');
}

/// Dove stanno i servizi: vedi [Servizi].
class Impostazioni {
  const Impostazioni({this.valhalla = '', this.chiaveValhalla = '', this.chiaveOcm = '', this.chiaveTomTom = ''});

  factory Impostazioni.predefinite() => const Impostazioni(
    valhalla: Servizi.valhalla,
    chiaveValhalla: Servizi.chiaveValhalla,
    chiaveOcm: Servizi.chiaveOcm,
    chiaveTomTom: Servizi.chiaveTomTom,
  );

  factory Impostazioni.daJson(Map<String, Object?> j) => Impostazioni(
    valhalla: j['valhalla'] as String? ?? '',
    chiaveValhalla: j['chiave_valhalla'] as String? ?? '',
    chiaveOcm: j['chiave_ocm'] as String? ?? '',
    chiaveTomTom: j['chiave_tomtom'] as String? ?? Servizi.chiaveTomTom,
  );

  final String valhalla;
  final String chiaveValhalla;
  final String chiaveOcm;

  /// La chiave TomTom: con quella i percorsi li calcola TomTom, che conosce
  /// il traffico. Senza, si torna al server pubblico di Valhalla.
  final String chiaveTomTom;

  /// Chi calcola i percorsi. Si può forzare alla compilazione con
  /// `--dart-define=GDANAV_MOTORE_PERCORSI=valhalla`, per confrontarli.
  bool get percorsiDaTomTom => switch (Servizi.motorePercorsi) {
    'valhalla' => false,
    'tomtom' => chiaveTomTom.isNotEmpty,
    _ => chiaveTomTom.isNotEmpty,
  };

  /// Cosa manca per pianificare un viaggio, in parole. `null` se c'è tutto.
  String? get mancante {
    if (!percorsiDaTomTom && valhalla.isEmpty) {
      return 'Il calcolo dei percorsi non è disponibile in questa versione.';
    }
    // La chiave di Open Charge Map non blocca: senza, le colonnine si provano
    // a chiedere lo stesso.
    return null;
  }

  Map<String, Object?> toJson() => {
    'valhalla': valhalla,
    'chiave_valhalla': chiaveValhalla,
    'chiave_ocm': chiaveOcm,
    'chiave_tomtom': chiaveTomTom,
  };
}
