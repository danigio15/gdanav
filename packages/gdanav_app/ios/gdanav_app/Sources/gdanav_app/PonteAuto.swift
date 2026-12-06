import Flutter
import UIKit

/// Un posto da scegliere in auto: Casa, Lavoro, un preferito, un recente o un risultato.
struct LuogoAuto {
    let etichetta: String
    let nome: String
    let descrizione: String
    let lat: Double
    let lon: Double
    let tipo: String
    /// Un viaggio pianificato: si parte con le sue tappe, non solo verso la meta.
    let viaggio: String?

    var comeMappa: [String: Any] {
        var m: [String: Any] = ["nome": nome, "descrizione": descrizione, "lat": lat, "lon": lon]
        if let viaggio { m["viaggio"] = viaggio }
        return m
    }

    init?(_ m: [String: Any], tipo predefinito: String = "risultato") {
        guard let lat = numero(m["lat"]), let lon = numero(m["lon"]), let nome = m["nome"] as? String else {
            return nil
        }
        self.nome = nome
        self.lat = lat
        self.lon = lon
        etichetta = m["etichetta"] as? String ?? nome
        descrizione = m["descrizione"] as? String ?? ""
        tipo = m["tipo"] as? String ?? predefinito
        viaggio = m["viaggio"] as? String
    }
}

/// Una corsia prima dello svincolo: le frecce, se è giusta, quale seguire.
struct CorsiaAuto {
    let direzioni: [String]
    let giusta: Bool
    let consigliata: String?
}

/// La prossima manovra e il viaggio, mentre si guida.
struct GuidaAuto {
    let tipo: Int
    let distanzaM: Double
    let strada: String
    let istruzione: String
    let restantiM: Double
    let restantiS: Double
    let arrivo: Date
    let destinazione: String
    let destinazioneLat: Double?
    let destinazioneLon: Double?
    let arrivoBatteria: Double?
    /// Il pedaggio che resta, «Pedaggio ~12,40 €»; `nil` se non se ne paga.
    let pedaggio: String?
    /// Che strada si fa, dal percorso (la velocità prevista del tratto), per lo zoom.
    var stradaKmh: Double? = nil
    let uscita: String
    let verso: String
    let rotonda: Int?
    let corsie: [CorsiaAuto]
    let dopoTipo: Int?
    let dopoStrada: String
    /// L'uscita della rotonda dopo, per disegnarla giusta.
    let dopoRotonda: Int?
    /// Le frasi della manovra dalla più lunga alla più corta, scritte
    /// dall'app (`frasiManovra`): CarPlay prende la prima che ci sta.
    let frasi: [String]
    /// Le frasi del «poi», dalla più lunga: «Poi a destra · Via Roma», «Poi».
    let dopoFrasi: [String]
    /// La vista dello svincolo da mostrare, se pronta (vedi `svincoli`).
    let svincolo: Int?
    /// Quanti minuti dell'arrivo sono traffico: 0, niente traffico.
    var trafficoMinuti = 0
}

/// Batteria, velocità e limite, arrivo, sosta, meteo.
struct CruscottoAuto {
    /// Auto termica: niente batteria né colonnine.
    var elettrica = true
    /// Termica plug-in: distributori e anche colonnine.
    var plugin = false
    var batteria: Double?
    /// Fra due letture la batteria è una stima: si scrive «~21%».
    var batteriaStimata = false
    var autonomiaKm: Double?
    /// L'autonomia la dice l'auto (non una stima).
    var autonomiaAuto = false
    var velocita: Double?
    var limite: Int?
    var arrivoBatteria: Double?
    var sostaNome: String?
    var sostaKm: Double?
    var sostaBatteria: Double?
    var meteoTemperatura: Double?
    var meteoEmoji: String?
    var meteoDove: String?
    /// Il pedaggio che resta, breve: «~12,40 €».
    var pedaggio: String?
}

/// La segnalazione che si avvicina, e quella appena passata.
struct AvvisoAuto {
    var titolo: String?
    var tipo: String?
    /// La seconda riga, quando non è «tra 300 m»: la ZTL («Il percorso la evita»).
    var testo: String? = nil
    var metri: Double?
    var limite: Int?
    var ancoraId: String?
    var ancoraTesto: String?
}

/// Un avviso di casa (dentro GdAHome: la lavatrice, l'antifurto, il fumo),
/// come lo manda `lib/auto/avvisi_di_casa_in_auto.dart`: al più due tasti,
/// già scelti dal telefono (un urgente ha sempre «Chiudi»). `secondi` è il
/// tempo che gli **resta** sul telefono, contato da quando è arrivato qui
/// (`arrivato`); nil: sul telefono resta finché non lo si chiude (gli
/// urgenti, la domanda). `conferma`: è la domanda «Sì / No» di un tasto che
/// fa qualcosa da lontano.
struct AvvisoCasaAuto {
    struct Tasto {
        let id: String
        let etichetta: String
        let principale: Bool
    }

    let id: String
    let titolo: String
    let testo: String
    let urgente: Bool
    let secondi: Int?
    let conferma: Bool
    let icona: UIImage?
    let tasti: [Tasto]

    /// Quando è arrivato dal telefono (il tempo di sistema, in secondi).
    let arrivato: TimeInterval

    /// Di quale avviso si tratta, per CarPlay: l'id, se è la domanda, e i
    /// suoi tasti (che su un avviso già mostrato non si cambiano). Titolo e
    /// testo no: quelli si aggiornano senza rimostrarlo.
    let chiave: String

    init?(_ a: [String: Any], scala: CGFloat) {
        guard let id = a["id"] as? String else { return nil }
        self.id = id
        titolo = a["titolo"] as? String ?? ""
        testo = a["testo"] as? String ?? ""
        urgente = (a["urgente"] as? Bool) == true
        secondi = numeroIntero(a["secondi"]).map { max($0, 0) }
        let domanda = (a["conferma"] as? Bool) == true
        conferma = domanda
        arrivato = ProcessInfo.processInfo.systemUptime
        icona = (a["icona"] as? FlutterStandardTypedData).flatMap { UIImage(data: $0.data, scale: scala) }
        let scelti: [Tasto] = (a["tasti"] as? [[String: Any]] ?? []).compactMap { t in
            guard let tid = t["id"] as? String else { return nil }
            return Tasto(id: tid, etichetta: t["etichetta"] as? String ?? tid, principale: (t["principale"] as? Bool) == true)
        }.prefix(2).map { $0 }
        tasti = scelti
        chiave = "\(id)|\(domanda)|" + scelti.map { "\($0.id)=\($0.etichetta)" }.joined(separator: "|")
    }
}

/// La strada a risparmio (o più rapida) proposta dal telefono: il titolo,
/// «−1,8 kWh · +4 min · arrivi con il 31%», e l'id per la risposta. Senza
/// id, nessuna.
struct StradaAuto {
    var id: String?
    var titolo: String?
    var testo: String?
}

/// Una delle strade fra cui scegliere prima di partire, come la carta del
/// telefono: il nome (più rapida, risparmia energia…), la durata, da dove
/// passa, i km, la batteria all'arrivo, il consumo, il pedaggio, il traffico.
struct VoceStradaAuto {
    var nome: String
    var eco: Bool
    var durataS: Double
    var metri: Double
    var via: String
    var km: String
    var arrivo: Int?
    var consumo: String?
    var risparmio: String?
    var pedaggio: String?
    var paga: Bool
    var traffico: String?

    init?(_ x: [String: Any]) {
        guard let nome = x["nome"] as? String else { return nil }
        self.nome = nome
        eco = (x["eco"] as? Bool) == true
        durataS = (x["durata_s"] as? NSNumber)?.doubleValue ?? 0
        metri = (x["metri"] as? NSNumber)?.doubleValue ?? 0
        via = x["via"] as? String ?? ""
        km = x["km"] as? String ?? ""
        arrivo = (x["arrivo"] as? NSNumber)?.intValue
        consumo = x["consumo"] as? String
        risparmio = x["risparmio"] as? String
        pedaggio = x["pedaggio"] as? String
        paga = (x["paga"] as? Bool) == true
        traffico = x["traffico"] as? String
    }
}

/// Le strade del viaggio calcolato, prima di partire: «quando c'è il calcolo
/// percorso questo non esce su CarPlay». `id` cambia con un viaggio nuovo: le
/// risposte valgono per quello.
struct StradeAuto: Equatable {
    var id: String
    var meta: String
    var lat: Double?
    var lon: Double?
    var scelta: Int
    var voci: [VoceStradaAuto]

    static func == (a: StradeAuto, b: StradeAuto) -> Bool {
        a.id == b.id && a.scelta == b.scelta && a.voci.map(\.nome) == b.voci.map(\.nome)
            && a.voci.map(\.durataS) == b.voci.map(\.durataS)
    }
}

/// Manca la batteria (nessuna auto elettrica, o la batteria non si sa): il
/// telefono propone l'auto termica. `primaria`: senza auto elettrica è la
/// proposta principale. Senza id, nessuna proposta.
struct TermicaAuto {
    var id: String?
    var titolo: String?
    var primaria = false
}

func numero(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

/// Un numero intero arrivato dal telefono; `nil` se non c'è o non è un
/// numero vero. `Int(Double.nan)` e `Int(.infinity)` in Swift chiudono l'app:
/// qui non ci si arriva.
func numeroIntero(_ v: Any?) -> Int? {
    guard let d = numero(v), d.isFinite, abs(d) < 1e15 else { return nil }
    return Int(d)
}

/// Quello che il telefono sa e CarPlay mostra: la copia di `PonteAuto.kt`.
/// L'app Flutter lo aggiorna sul canale `gdanav/schermo_auto`, e dall'auto
/// tornano la ricerca, la meta scelta, le opzioni, le segnalazioni e «fine».
/// Tutto sul filo principale, come i canali di Flutter.
final class PonteAuto {
    static let shared = PonteAuto()

    var stileChiaro: String?
    var stileScuro: String?
    /// Gli stili della vista immersiva: strade in metri, corsie, edifici sopra il percorso.
    var stileChiaroImmersiva: String?
    var stileScuroImmersiva: String?

    /// I GeoJSON delle sorgenti dello stile, come li usa la mappa del telefono.
    private(set) var sorgenti: [String: String] = [:]

    /// Dove sei: centro della mappa, e la rotta in gradi.
    private(set) var qui: (lat: Double, lon: Double)?
    private(set) var rotta = 0.0

    /// La rotta del segnaposto (la mappa guarda un po' avanti) e la sua immagine.
    private(set) var rottaIo = 0.0

    /// La velocità lungo la strada, in m/s: fra due posizioni la mappa porta
    /// avanti l'auto da sola (`MappaCarPlay`).
    private(set) var velocita = 0.0
    /// In guida, il pezzo di percorso attorno all'auto (a coppie lat, lon) e
    /// dove ci sta l'auto, in metri dal suo inizio (`MotoCarPlay`).
    private(set) var pista: [Double]?
    private(set) var pistaQui = 0.0
    private(set) var icona = "freccia"
    private(set) var guida: GuidaAuto?
    private(set) var luoghi: [LuogoAuto] = []
    private(set) var cruscotto = CruscottoAuto()
    private(set) var avviso = AvvisoAuto()
    private(set) var strada = StradaAuto()

    /// L'avviso di casa in vista; `nil` se non c'è.
    private(set) var avvisoCasa: AvvisoCasaAuto?

    /// Le strade fra cui scegliere, prima di partire; `nil` se non ce ne sono.
    private(set) var strade: StradeAuto?

    /// Le opzioni del percorso e la voce, per il menu.
    private(set) var opzioni: [String: Any] = [:]

    /// Le viste degli svincoli, disegnate dall'app: le ultime, per manovra.
    private(set) var svincoli: [Int: UIImage] = [:]

    /// Le icone delle segnalazioni e dei punti, disegnate dall'app.
    private(set) var immagini: [String: UIImage] = [:]

    /// Cosa dire quando non si guida: «Calcolo il percorso…», o cosa non va.
    private(set) var messaggio: String?

    /// La proposta di passare all'auto termica, quando manca la batteria.
    private(set) var termica = TermicaAuto()

    /// Cresce quando cambia qualcosa dei modelli di CarPlay (manovra, messaggi,
    /// luoghi, opzioni): il resto (posizione, cruscotto) ridisegna solo la mappa.
    private(set) var versioneModello = 0

    /// GdANav Premium: l'app lo dice, l'auto lo ricorda anche a telefono spento.
    var premium: Bool { UserDefaults.standard.bool(forKey: "gdanav.premium") }

    /// Premium si compra nell'app che ospita GdANav (GdAHome), non in GdANav.
    var premiumOspite: Bool { UserDefaults.standard.bool(forKey: "gdanav.premium_ospite") }

    /// Questa versione è troppo vecchia: si aggiorna GdANav sul telefono (e
    /// intanto niente Premium).
    var aggiorna: Bool { UserDefaults.standard.bool(forKey: "gdanav.aggiorna") }

    /// Se in auto si guida: di solito è Premium, ma dentro GdAHome, senza una
    /// casa abbinata, si guida base (`preparaGdanav`, `guida_in_auto`). Era
    /// arrivato solo su Android (`PonteAuto.guidaInAuto` in Kotlin): qui
    /// CarPlay guardava ancora [premium], e con Premium spento la guida
    /// calcolata dal telefono non diventava mai la guida di CarPlay — niente
    /// scheda della manovra, la mappa ferma come prima di scegliere — e
    /// l'avviso del Premium tornava sopra a ogni novità. Un'app di prima non lo
    /// dice, e allora vale [premium], come sempre.
    var guidaInAuto: Bool {
        let d = UserDefaults.standard
        return d.object(forKey: "gdanav.guida_in_auto") != nil ? d.bool(forKey: "gdanav.guida_in_auto") : premium
    }

    func casa() -> LuogoAuto? { luoghi.first { $0.tipo == "casa" } }
    func lavoro() -> LuogoAuto? { luoghi.first { $0.tipo == "lavoro" } }

    private var canale: FlutterMethodChannel?
    private var ascoltatori: [UUID: () -> Void] = [:]
    private var avvisoInArrivo = false

    private static let soloMappa: Set<String> = ["posizione", "sorgenti", "cruscotto", "immagini", "stili"]

    /// Le icone disegnate dall'app sono a 3×, come sul telefono.
    private static let scalaImmagini: CGFloat = 3

    func collega(registrar: FlutterPluginRegistrar) {
        let c = FlutterMethodChannel(name: "gdanav/schermo_auto", binaryMessenger: registrar.messenger())
        c.setMethodCallHandler { [weak self] call, risultato in
            // Il telefono, partendo, chiede se lo schermo dell'auto è acceso
            // adesso (`_chiediInAuto` in `lib/auto/ponte_auto.dart`):
            // l'`in_auto` mandato prima che ascoltasse può essersi perso.
            if call.method == "chiedi_in_auto" {
                risultato(GdanavCarPlay.collegato)
                return
            }
            self?.gestisci(call)
            risultato(nil)
        }
        canale = c
    }

    @discardableResult
    func ascolta(_ f: @escaping () -> Void) -> UUID {
        let id = UUID()
        ascoltatori[id] = f
        return id
    }

    func smetti(_ id: UUID) {
        ascoltatori.removeValue(forKey: id)
    }

    private func gestisci(_ call: FlutterMethodCall) {
        let a = call.arguments as? [String: Any] ?? [:]
        let prima = avviso.ancoraId
        switch call.method {
        case "stili":
            stileChiaro = a["chiaro"] as? String
            stileScuro = a["scuro"] as? String
            stileChiaroImmersiva = a["chiaro_immersiva"] as? String
            stileScuroImmersiva = a["scuro_immersiva"] as? String
        case "sorgenti":
            if let dati = a["dati"] as? [String: String] {
                sorgenti.merge(dati) { _, nuovo in nuovo }
            }
        case "posizione":
            if let lat = numero(a["lat"]), let lon = numero(a["lon"]) {
                qui = (lat, lon)
            } else {
                qui = nil
            }
            rotta = numero(a["rotta"]) ?? 0
            rottaIo = numero(a["rotta_io"]) ?? rotta
            velocita = numero(a["velocita_ms"]) ?? 0
            let numeri = (a["pista"] as? [Any])?.compactMap { numero($0) }
            if let numeri, numeri.count >= 4, numeri.count % 2 == 0, numeri.count == (a["pista"] as? [Any])?.count {
                pista = numeri
            } else {
                pista = nil
            }
            pistaQui = numero(a["pista_qui"]) ?? 0
            if let i = a["icona"] as? String { icona = i }
        case "luoghi":
            luoghi = (a["elenco"] as? [[String: Any]] ?? []).compactMap { LuogoAuto($0) }
        case "messaggio":
            messaggio = a["testo"] as? String
            termica = TermicaAuto(
                id: a["termica"] as? String,
                titolo: a["termica_titolo"] as? String,
                primaria: (a["termica_primaria"] as? Bool) == true
            )
        case "cruscotto":
            cruscotto = CruscottoAuto(
                elettrica: (a["elettrica"] as? Bool) != false,
                plugin: (a["plugin"] as? Bool) == true,
                batteria: numero(a["batteria"]),
                batteriaStimata: (a["batteria_stimata"] as? Bool) == true,
                autonomiaKm: numero(a["autonomia_km"]),
                autonomiaAuto: (a["autonomia_auto"] as? Bool) == true,
                velocita: numero(a["velocita"]),
                limite: numeroIntero(a["limite"]),
                arrivoBatteria: numero(a["arrivo_batteria"]),
                sostaNome: a["sosta_nome"] as? String,
                sostaKm: numero(a["sosta_km"]),
                sostaBatteria: numero(a["sosta_batteria"]),
                meteoTemperatura: numero(a["meteo_temperatura"]),
                meteoEmoji: a["meteo_emoji"] as? String,
                meteoDove: a["meteo_dove"] as? String,
                pedaggio: a["pedaggio"] as? String
            )
        case "avviso":
            let prossimo = AvvisoAuto(
                titolo: a["titolo"] as? String,
                tipo: a["tipo"] as? String,
                testo: a["testo"] as? String,
                metri: numero(a["metri"]),
                limite: numeroIntero(a["limite"]),
                ancoraId: a["ancora_id"] as? String,
                ancoraTesto: a["ancora_testo"] as? String
            )
            // Un avviso nuovo (non la stessa segnalazione un po' più vicina):
            // CarPlay lo mostra come avviso di navigazione.
            avvisoInArrivo = prossimo.titolo != nil && (prossimo.tipo != avviso.tipo || avviso.titolo == nil)
            avviso = prossimo
        case "avviso_casa":
            avvisoCasa = AvvisoCasaAuto(a, scala: PonteAuto.scalaImmagini)
        case "strada":
            strada = StradaAuto(id: a["id"] as? String, titolo: a["titolo"] as? String, testo: a["testo"] as? String)
        case "strade":
            let voci = (a["voci"] as? [[String: Any]] ?? []).compactMap { VoceStradaAuto($0) }
            if let id = a["id"] as? String, !voci.isEmpty {
                strade = StradeAuto(
                    id: id,
                    meta: a["meta"] as? String ?? "",
                    lat: numero(a["lat"]),
                    lon: numero(a["lon"]),
                    scelta: (a["scelta"] as? NSNumber)?.intValue ?? 0,
                    voci: voci
                )
            } else {
                strade = nil
            }
        case "opzioni":
            opzioni = a
        case "svincolo":
            if let id = numeroIntero(a["id"]),
               let png = (a["png"] as? FlutterStandardTypedData)?.data,
               let immagine = UIImage(data: png, scale: 2)
            {
                // Solo le ultime: una vista pesa.
                let tenute = svincoli.keys.sorted().suffix(2)
                svincoli = svincoli.filter { tenute.contains($0.key) }
                svincoli[id] = immagine
            }
        case "immagini":
            for (nome, dati) in a["png"] as? [String: FlutterStandardTypedData] ?? [:] {
                if let immagine = UIImage(data: dati.data, scale: PonteAuto.scalaImmagini) {
                    immagini[nome] = immagine
                }
            }
        case "premium":
            UserDefaults.standard.set((a["sbloccato"] as? Bool) == true, forKey: "gdanav.premium")
            UserDefaults.standard.set((a["ospite"] as? Bool) == true, forKey: "gdanav.premium_ospite")
            UserDefaults.standard.set((a["aggiorna"] as? Bool) == true, forKey: "gdanav.aggiorna")
            UserDefaults.standard.set(
                (a["guida_in_auto"] as? Bool) ?? ((a["sbloccato"] as? Bool) == true),
                forKey: "gdanav.guida_in_auto"
            )
        case "guida":
            guida = (a["attiva"] as? Bool) == true ? guidaDa(a) : nil
        default:
            return
        }
        if !PonteAuto.soloMappa.contains(call.method) && (call.method != "avviso" || avviso.ancoraId != prima) {
            versioneModello += 1
        }
        avvisa()
    }

    private func guidaDa(_ a: [String: Any]) -> GuidaAuto {
        let arrivoMs = numero(a["arrivo"]) ?? Date().timeIntervalSince1970 * 1000
        var g = GuidaAuto(
            tipo: numeroIntero(a["tipo"]) ?? 8,
            distanzaM: numero(a["distanza"]) ?? 0,
            strada: a["strada"] as? String ?? "",
            istruzione: a["istruzione"] as? String ?? "",
            restantiM: numero(a["restanti"]) ?? 0,
            restantiS: numero(a["secondi"]) ?? 0,
            arrivo: Date(timeIntervalSince1970: arrivoMs / 1000),
            destinazione: a["destinazione"] as? String ?? "",
            destinazioneLat: numero(a["destinazione_lat"]),
            destinazioneLon: numero(a["destinazione_lon"]),
            arrivoBatteria: numero(a["arrivo_batteria"]),
            pedaggio: a["pedaggio"] as? String,
            stradaKmh: numero(a["strada_kmh"]),
            uscita: a["uscita"] as? String ?? "",
            verso: a["verso"] as? String ?? "",
            rotonda: numeroIntero(a["rotonda"]),
            corsie: (a["corsie"] as? [[String: Any]] ?? []).map { c in
                CorsiaAuto(
                    direzioni: (c["direzioni"] as? [Any] ?? []).map { "\($0)" },
                    giusta: (c["giusta"] as? Bool) == true,
                    consigliata: c["consigliata"] as? String
                )
            },
            dopoTipo: numeroIntero(a["dopo_tipo"]),
            dopoStrada: a["dopo_strada"] as? String ?? "",
            dopoRotonda: numeroIntero(a["dopo_rotonda"]),
            frasi: (a["frasi"] as? [Any] ?? []).compactMap { $0 as? String }.filter { !$0.isEmpty },
            dopoFrasi: (a["dopo_frasi"] as? [Any] ?? []).compactMap { $0 as? String }.filter { !$0.isEmpty },
            svincolo: numeroIntero(a["svincolo"])
        )
        g.trafficoMinuti = numeroIntero(a["traffico_minuti"]) ?? 0
        return g
    }

    /// L'avviso nuovo da mostrare, una volta sola.
    func prendiAvvisoNuovo() -> AvvisoAuto? {
        guard avvisoInArrivo else { return nil }
        avvisoInArrivo = false
        return avviso
    }

    /// Qualcosa è cambiato sull'auto senza passare dal telefono (la vista 3D):
    /// gli schermi aperti si rifanno.
    func rinfresca() {
        versioneModello += 1
        avvisa()
    }

    private func avvisa() {
        for f in ascoltatori.values { f() }
    }

    // MARK: - Le domande all'app

    /// Una domanda all'app, con la risposta sul filo principale.
    func chiedi(_ metodo: String, _ argomenti: Any? = nil, risposta: @escaping (Any?) -> Void = { _ in }) {
        guard let c = canale else { return risposta(nil) }
        c.invokeMethod(metodo, arguments: argomenti) { r in
            if r is FlutterError || (r as? NSObject) === FlutterMethodNotImplemented {
                risposta(nil)
            } else {
                risposta(r)
            }
        }
    }

    /// La ricerca fatta sull'auto, con Photon come sul telefono.
    func cerca(_ testo: String, risultati: @escaping ([LuogoAuto]) -> Void) {
        chiedi("cerca", ["testo": testo]) { r in
            risultati((r as? [[String: Any]] ?? []).compactMap { LuogoAuto($0) })
        }
    }

    /// Una meta scelta sull'auto: il telefono calcola e parte la guida.
    /// Calcolato, l'auto mostra le strade con «Avvia»; con [subito] (a
    /// voce) si parte senza.
    func vai(_ l: LuogoAuto, subito: Bool = false) {
        messaggio = "Calcolo il percorso per \(l.etichetta)…"
        versioneModello += 1
        avvisa()
        var dati = l.comeMappa
        if subito { dati["subito"] = true }
        chiedi("vai", dati)
    }

    /// «Usa auto termica»: l'auto diventa termica, il viaggio si rifà e, se
    /// è pronto, parte.
    func usaTermica(_ id: String) {
        termica = TermicaAuto()
        messaggio = "Passo all'auto termica…"
        versioneModello += 1
        avvisa()
        chiedi("termica", ["id": id])
    }

    /// In guida si passa dal distributore e poi si prosegue; fermi, ci si va.
    func passa(_ l: LuogoAuto) {
        messaggio = "Passo da \(l.etichetta)…"
        versioneModello += 1
        avvisa()
        chiedi("passa", l.comeMappa)
    }

    /// Casa o Lavoro scelti dalla ricerca sull'auto.
    func imposta(_ tipo: String, _ l: LuogoAuto, fatto: @escaping (Bool) -> Void) {
        chiedi("imposta", ["tipo": tipo, "luogo": l.comeMappa]) { fatto(($0 as? Bool) == true) }
    }

    func cambiaOpzione(_ chiave: String, _ valore: Any) {
        chiedi("opzioni", [chiave: valore])
    }

    func alternaVoce() {
        chiedi("voce")
    }

    /// Segnala dove sei; la risposta è la frase da mostrare.
    func segnala(_ tipo: String, risposta: @escaping (String) -> Void) {
        chiedi("segnala", ["tipo": tipo]) { risposta($0 as? String ?? "Non è partita.") }
    }

    func ancora(_ id: String, si: Bool) {
        chiedi("ancora", ["id": id, "si": si])
    }

    /// Una delle strade toccata sull'auto: si sceglie anche sul telefono.
    func scegliStrada(_ id: String, indice: Int) {
        chiedi("scegli_strada", ["id": id, "indice": indice])
    }

    /// «Avvia» sulle strade: si parte con quella scelta.
    func avvia(_ id: String, indice: Int) {
        chiedi("avvia", ["id": id, "indice": indice])
    }

    /// «Prendila» (o «Resto qui») sulla strada proposta.
    func rispondiStrada(_ id: String, si: Bool) {
        chiedi("strada", ["id": id, "si": si])
    }

    /// Un tasto di un avviso di casa, toccato su CarPlay.
    func tastoCasa(_ id: String, _ tasto: String) {
        chiedi("avviso_casa_tasto", ["id": id, "tasto": tasto])
    }

    /// Un avviso di casa senza un tempo suo (un urgente, la domanda «Sì /
    /// No») se n'è andato da CarPlay senza che nessuno lo toccasse, o CarPlay
    /// non è riuscito a mostrarlo: lo si dice al telefono col tasto finto
    /// `_scaduto` (`AvvisiDiCasaInAuto.scaduto`). Il telefono allora non lo
    /// tiene più «in vista sull'auto»: l'urgente lo mette da parte e fa
    /// passare quelli dopo, la domanda torna all'avviso. [conferma]: era la
    /// domanda.
    func casaScaduta(_ id: String, conferma: Bool) {
        let dati: [String: Any] = ["id": id, "tasto": "_scaduto", "conferma": conferma]
        chiedi("avviso_casa_tasto", dati)
    }

    /// CarPlay si è scollegato: l'avviso di casa tenuto qui non vale più
    /// (alla prossima il telefono rimanda quello di allora, se c'è).
    func fineSessione() {
        avvisoCasa = nil
    }

    /// Se si è fermi, per quello che sull'auto si chiede solo da fermi (il
    /// permesso della musica, che apre una finestra sul telefono). Come
    /// `PonteAuto.daFermi` su Android: senza una posizione non si sa, e
    /// allora no.
    var daFermi: Bool {
        guard qui != nil, let kmh = cruscotto.velocita else { return false }
        return kmh < PonteAuto.fermiKmh && velocita * 3.6 < PonteAuto.fermiKmh
    }

    /// Sotto questa velocità si è fermi (il GPS da fermi non dice mai zero giusto).
    private static let fermiKmh = 3.0

    /// Le colonnine vicine, come luoghi da raggiungere.
    func colonnine(risultati: @escaping ([LuogoAuto]) -> Void) {
        chiedi("colonnine") { r in
            risultati((r as? [[String: Any]] ?? []).compactMap { LuogoAuto($0, tipo: "colonnina") })
        }
    }

    /// Auto termica: i distributori intorno.
    func distributori(risultati: @escaping ([LuogoAuto]) -> Void) {
        chiedi("distributori") { r in
            risultati((r as? [[String: Any]] ?? []).compactMap { LuogoAuto($0, tipo: "distributore") })
        }
    }

    /// L'auto ha chiesto di finire la guida.
    func fermaDallAuto() {
        chiedi("ferma")
    }

    // MARK: - Siri e la prova di guida

    /// Una richiesta di navigazione da Siri, come `geo:` di Android Auto
    /// (`geo:0,0?q=Via Roma 1, Milano`, `intent=add_a_stop` per una tappa):
    /// la legge il telefono, che cerca se serve e parte. Può arrivare mentre
    /// il motore Flutter si accende (Siri apre l'app da spenta): si riprova
    /// finché l'app non risponde, al più una ventina di secondi.
    func naviga(_ uri: String, fatto: @escaping (Bool) -> Void = { _ in }) {
        messaggio = "Cerco la destinazione…"
        versioneModello += 1
        avvisa()
        mandaConRiprova("naviga", ["uri": uri], tentativi: 40, fatto: fatto)
    }

    /// Una meta già nota (Casa, Lavoro) chiesta a Siri: i luoghi arrivano
    /// dall'app quando il motore è acceso, e fino ad allora si aspetta.
    func vaiA(_ trova: @escaping () -> LuogoAuto?, tentativi: Int = 40, fatto: @escaping (Bool) -> Void) {
        if let l = trova() {
            // A voce si parte subito, senza le strade da scegliere.
            vai(l, subito: true)
            return fatto(true)
        }
        guard tentativi > 1 else { return fatto(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.vaiA(trova, tentativi: tentativi - 1, fatto: fatto)
        }
    }

    private func mandaConRiprova(_ metodo: String, _ argomenti: Any?, tentativi: Int, fatto: @escaping (Bool) -> Void) {
        let riprova = { [weak self] in
            guard tentativi > 1 else { return fatto(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self?.mandaConRiprova(metodo, argomenti, tentativi: tentativi - 1, fatto: fatto)
            }
        }
        guard let c = canale else { return riprova() }
        c.invokeMethod(metodo, arguments: argomenti) { r in
            if (r as? NSObject) === FlutterMethodNotImplemented {
                riprova()
            } else {
                fatto(!(r is FlutterError))
            }
        }
    }

    /// La prova di guida (il «test drive» di Android Auto): il percorso si fa
    /// da solo, con le posizioni finte del telefono. Su CarPlay la si accende
    /// dalle Impostazioni, e si spegne con l'auto.
    private(set) var provaAccesa = false

    func prova(_ accesa: Bool) {
        guard accesa != provaAccesa else { return }
        provaAccesa = accesa
        versioneModello += 1
        avvisa()
        chiedi(accesa ? "prova_guida" : "prova_fine")
    }
}
