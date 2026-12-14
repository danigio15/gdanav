package it.gdanav.gdanav_app.auto

import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.PowerManager
import org.json.JSONObject

/**
 * Il calore del telefono e i fotogrammi veri della scena 3D sull'auto,
 * nell'ultimo viaggio ([RegistroCalore]).
 *
 * «Il telefono si surriscalda.» La pagina della scena dice ogni tanto
 * quanti fotogrammi ha disegnato davvero (`ritmo`, in
 * `web3d/src/principale.js`); qui, a ogni resoconto, si legge come sta il
 * telefono — lo stato termico di Android, il margine prima della frenata, i
 * gradi della batteria, se è in carica — e si mette tutto in fila. Si salva
 * con la diagnosi del traffico ([DiagnosiTraffico]) e si legge dal telefono,
 * nella scheda «Android Auto», anche a viaggio finito.
 *
 * Tutto nel processo dell'app: i messaggi della pagina passano di qui anche
 * quando la scena gira nel suo ([PonteAuto.dalla3d]), e il calore è del
 * telefono, non di un processo.
 */
object DiagnosiCalore {
    /** Come comincia il resoconto della pagina (`manda('ritmo', …)`: il tipo è la prima chiave). */
    private const val RITMO = "{\"tipo\":\"ritmo\""
    private const val SALVA_AL_PIU_OGNI_MS = 60_000L

    private var app: Context? = null
    private var registro = RegistroCalore()
    private var ultimoSalvato = 0L

    /** Una sessione nuova sull'auto: i conti ripartono da zero. */
    fun inizia(context: Context) {
        app = context.applicationContext
        registro = RegistroCalore()
        ultimoSalvato = 0L
    }

    /**
     * Un messaggio della pagina: se è il resoconto del ritmo lo si mette nel
     * registro e si risponde `true` (alla regia sul telefono non serve).
     * Dal filo principale.
     */
    fun guarda(testo: String): Boolean {
        if (!testo.startsWith(RITMO)) return false
        val j = try {
            JSONObject(testo)
        } catch (e: Exception) {
            return true
        }
        val (batteria, carica) = batteria()
        registro.campione(
            RegistroCalore.Campione(
                ora = System.currentTimeMillis(),
                stato = stato(),
                margine = margine(),
                batteria = batteria,
                carica = carica,
                livello = j.optInt("livello", 0),
                telefono = j.optBoolean("telefono", false),
                nascosta = j.optBoolean("nascosta", false),
                fotogrammi = j.optInt("fotogrammi", 0),
                secondi = j.optDouble("secondi", 0.0),
                voluti = j.optDouble("voluti").takeUnless { it.isNaN() },
                velocita = j.optDouble("velocita", 0.0),
                msDisegno = j.optDouble("ms").takeUnless { it.isNaN() },
                larghezza = j.optInt("larghezza", 0),
                altezza = j.optInt("altezza", 0),
                triangoli = j.optInt("triangoli", 0),
            ),
        )
        val ora = System.currentTimeMillis()
        if (ora - ultimoSalvato >= SALVA_AL_PIU_OGNI_MS) {
            ultimoSalvato = ora
            DiagnosiTraffico.salva()
        }
        return true
    }

    /** Un testo, non un oggetto: così passa dal canale com'è. `null` senza campioni. */
    fun comeTesto(): String? = if (registro.vuoto) null else runCatching { JSONObject(registro.comeMappa()).toString() }.getOrNull()

    /** Lo stato termico di Android (da Android 10): 0 niente … 6 si spegne. */
    private fun stato(): Int? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        return try {
            app?.getSystemService(PowerManager::class.java)?.currentThermalStatus
        } catch (e: Exception) {
            null
        }
    }

    /** Il margine prima della frenata, fra dieci secondi (da Android 11): 1 è la frenata forte. */
    private fun margine(): Double? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return null
        return try {
            app?.getSystemService(PowerManager::class.java)?.getThermalHeadroom(10)?.takeUnless { it.isNaN() }?.toDouble()
        } catch (e: Exception) {
            null
        }
    }

    /** I gradi della batteria, e se è in carica (0 no, 1 presa, 2 USB, 4 senza fili). */
    private fun batteria(): Pair<Double?, Int> {
        val i = try {
            // L'ultimo avviso della batteria: resta a disposizione, senza ascoltare niente.
            val filtro = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                app?.registerReceiver(null, filtro, Context.RECEIVER_NOT_EXPORTED)
            } else {
                app?.registerReceiver(null, filtro)
            }
        } catch (e: Exception) {
            null
        } ?: return null to 0
        val decimi = i.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
        return (if (decimi == Int.MIN_VALUE) null else decimi / 10.0) to i.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
    }
}
