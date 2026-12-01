package com.example.blindroute

import android.Manifest
import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.AppOpsManager
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.ranging.RangingManager
import android.speech.ModelDownloadListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// ═══════════════════════════════════════════════════════════════════════════
// Reconocer la voz sin internet (ver lib/reconocimiento_telefono.dart)
// ═══════════════════════════════════════════════════════════════════════════
//
// El plugin de voz (speech_to_text) puede reconocer en el teléfono, pero no
// sabe si el idioma está descargado: lo averigua abriendo el micrófono y
// esperando el error. Acá se consulta sin abrirlo y se pide la descarga
// (Android 13 o más: SpeechRecognizer.checkRecognitionSupport y
// triggerModelDownload). También se mira si hay conexión, para avisar
// cuando sin el idioma descargado no se puede entender la voz, y si el
// micrófono está desactivado en el teléfono (ver "MICRÓFONO DESACTIVADO").
//
// Por otro canal responde el diagnóstico de UWB (ver "DIAGNÓSTICO DE UWB" y
// lib/diagnostico_uwb.dart).
class MainActivity : FlutterActivity() {
    private var canal: MethodChannel? = null

    /// El reconocedor con el que se pidió la descarga: vive hasta que termina.
    private var reconocedorDescarga: SpeechRecognizer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val nuevo = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CANAL)
        canal = nuevo
        nuevo.setMethodCallHandler { llamada, resultado ->
            val idioma = llamada.argument<String>("idioma") ?: "es-AR"
            when (llamada.method) {
                "consultarIdiomas" -> consultarIdiomas(idioma, resultado)
                "pedirDescarga" -> resultado.success(pedirDescarga(idioma))
                "hayConexion" -> resultado.success(hayConexion())
                "microfonoBloqueado" -> resultado.success(microfonoBloqueado())
                "pedirDesbloquearMicrofono" -> {
                    pedirDesbloquearMicrofono()
                    resultado.success(null)
                }
                else -> resultado.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CANAL_UWB)
            .setMethodCallHandler { llamada, resultado ->
                when (llamada.method) {
                    "diagnostico" -> diagnosticoUwb(resultado)
                    else -> resultado.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        reconocedorDescarga?.destroy()
        reconocedorDescarga = null
        super.onDestroy()
    }

    private fun intentDe(idioma: String) =
        Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, idioma)
        }

    /// Qué idiomas reconoce el teléfono sin internet: los descargados, los
    /// que se están descargando y los que se pueden descargar. Con Android
    /// 12 o menos no se puede saber: "disponible" en false.
    private fun consultarIdiomas(idioma: String, resultado: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            !SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
        ) {
            resultado.success(mapOf("disponible" to false))
            return
        }
        val reconocedor = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        var respondido = false
        fun responder(datos: Map<String, Any?>) {
            if (respondido) return
            respondido = true
            reconocedor.destroy()
            resultado.success(datos)
        }
        reconocedor.checkRecognitionSupport(
            intentDe(idioma),
            mainExecutor,
            object : RecognitionSupportCallback {
                override fun onSupportResult(soporte: RecognitionSupport) {
                    responder(
                        mapOf(
                            "disponible" to true,
                            "descargados" to soporte.installedOnDeviceLanguages,
                            "descargando" to soporte.pendingOnDeviceLanguages,
                            "soportados" to soporte.supportedOnDeviceLanguages,
                        )
                    )
                }

                override fun onError(error: Int) {
                    responder(mapOf("disponible" to false, "error" to error))
                }
            },
        )
    }

    /// Pide descargar [idioma] para reconocer sin internet. El sistema puede
    /// pedirle confirmación a la persona. Con Android 14 o más avisa a Dart
    /// el avance y el final ("descargaAvance", "descargaLista",
    /// "descargaFallida"); con 13, Dart lo vuelve a consultar.
    private fun pedirDescarga(idioma: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            !SpeechRecognizer.isOnDeviceRecognitionAvailable(this)
        ) {
            return false
        }
        reconocedorDescarga?.destroy()
        val reconocedor = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        reconocedorDescarga = reconocedor
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            var ultimoAvance = -10
            reconocedor.triggerModelDownload(
                intentDe(idioma),
                mainExecutor,
                object : ModelDownloadListener {
                    override fun onProgress(completado: Int) {
                        // De a 10 %: no hace falta cada punto.
                        if (completado - ultimoAvance < 10) return
                        ultimoAvance = completado
                        canal?.invokeMethod("descargaAvance", completado)
                    }

                    override fun onSuccess() {
                        canal?.invokeMethod("descargaLista", idioma)
                        soltar(reconocedor)
                    }

                    override fun onScheduled() {
                        canal?.invokeMethod("descargaProgramada", idioma)
                    }

                    override fun onError(error: Int) {
                        canal?.invokeMethod("descargaFallida", error)
                        soltar(reconocedor)
                    }
                },
            )
        } else {
            reconocedor.triggerModelDownload(intentDe(idioma))
        }
        return true
    }

    private fun soltar(reconocedor: SpeechRecognizer) {
        if (reconocedorDescarga === reconocedor) reconocedorDescarga = null
        reconocedor.destroy()
    }

    /// Si hay una conexión a internet que anda (validada por el sistema).
    private fun hayConexion(): Boolean {
        val conexiones = getSystemService(ConnectivityManager::class.java) ?: return true
        val red = conexiones.activeNetwork ?: return false
        val capacidades = conexiones.getNetworkCapabilities(red) ?: return false
        return capacidades.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            capacidades.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
    }

    // ═══ MICRÓFONO DESACTIVADO ═══
    // Desde Android 12 el micrófono se puede desactivar para todas las apps
    // (el botón "Acceso al micrófono" del panel rápido). El permiso de la app
    // sigue dado: el reconocedor arranca, pero recibe silencio, y la app
    // decía "No te escuché". El aviso del sistema para volver a activarlo
    // sale sólo cuando la app que está en pantalla usa el micrófono, y acá
    // lo usa el reconocedor de voz (otra app), así que nunca salía.

    private fun permisoMicrofono() =
        checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    /// Si el micrófono está desactivado en el teléfono. Desactivado, Android
    /// les restringe a todas las apps la operación de grabar audio, aunque
    /// tengan el permiso: se mira eso, sin abrir el micrófono. Con el permiso
    /// negado responde false (eso lo atiende Dart por su lado).
    private fun microfonoBloqueado(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || !permisoMicrofono()) return false
        val operaciones = getSystemService(AppOpsManager::class.java) ?: return false
        // "Raw": el modo tal cual, sin evaluar si la app está en primer plano
        // (en segundo plano daría "ignorado" aunque el micrófono esté activo).
        val modo = operaciones.unsafeCheckOpRawNoThrow(
            AppOpsManager.OPSTR_RECORD_AUDIO,
            Process.myUid(),
            packageName,
        )
        Log.d(ETIQUETA, "Operación de grabar audio: modo $modo")
        return modo == AppOpsManager.MODE_IGNORED
    }

    /// Abre el micrófono un instante desde la app, que está en pantalla: con
    /// el micrófono desactivado, Android muestra su aviso para activarlo.
    /// Lo grabado es silencio y se descarta.
    @SuppressLint("MissingPermission") // permisoMicrofono() lo comprueba
    private fun pedirDesbloquearMicrofono() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || !permisoMicrofono()) return
        Thread {
            try {
                val muestreo = 16000
                val canalAudio = AudioFormat.CHANNEL_IN_MONO
                val formato = AudioFormat.ENCODING_PCM_16BIT
                val tam = AudioRecord.getMinBufferSize(muestreo, canalAudio, formato)
                if (tam <= 0) return@Thread
                val grabador =
                    AudioRecord(MediaRecorder.AudioSource.MIC, muestreo, canalAudio, formato, tam)
                try {
                    if (grabador.state != AudioRecord.STATE_INITIALIZED) return@Thread
                    grabador.startRecording()
                    grabador.read(ByteArray(tam), 0, tam)
                    grabador.stop()
                } finally {
                    grabador.release()
                }
            } catch (e: Exception) {
                Log.w(ETIQUETA, "No se pudo abrir el micrófono para pedir activarlo: $e")
            }
        }.start()
    }

    // ═══ DIAGNÓSTICO DE UWB ═══
    // Paso 0.2 del plan de docs/POSICIONAMIENTO_CON_UWB.md: saber, antes de
    // probar con las placas, si una app puede usar UWB en este teléfono. Si
    // tiene el hardware se sabe en cualquier versión (la característica
    // android.hardware.uwb). Si está activado, apagado por la persona o
    // bloqueado por la regulación del país, y qué permite medir, lo dice el
    // módulo Ranging, que existe desde Android 16 (API 36); con uno anterior
    // sólo se informa el hardware. No se abre ninguna sesión ni se emite nada.

    /// Responde un mapa con "android", "modelo", "tieneUwb" y, desde Android
    /// 16, lo que diga el módulo Ranging (ver [consultarRanging]).
    private fun diagnosticoUwb(resultado: MethodChannel.Result) {
        val datos = mutableMapOf<String, Any?>(
            "android" to Build.VERSION.SDK_INT,
            "modelo" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "tieneUwb" to packageManager.hasSystemFeature("android.hardware.uwb"),
        )
        if (Build.VERSION.SDK_INT < 36) {
            resultado.success(datos)
            return
        }
        consultarRanging(datos, resultado)
    }

    /// Pide las capacidades al módulo Ranging y responde con la primera que
    /// llega: "estadoUwb" (la disponibilidad de UWB, con los valores de
    /// RangingCapabilities) y, si las hay, las capacidades de UWB. Los
    /// documentos de Android no dicen si registrar el aviso pide un permiso:
    /// si lo pide, se informa en "problema" en lugar de fallar. Si no hay
    /// respuesta en [ESPERA_RANGING_MS], se responde lo que se tiene.
    @TargetApi(36)
    private fun consultarRanging(datos: MutableMap<String, Any?>, resultado: MethodChannel.Result) {
        val gestor = getSystemService(RangingManager::class.java)
        if (gestor == null) {
            datos["problema"] = "sin servicio de Ranging"
            resultado.success(datos)
            return
        }
        val hilo = Handler(Looper.getMainLooper())
        var respondido = false
        var registrado: RangingManager.RangingCapabilitiesCallback? = null
        fun responder() {
            if (respondido) return
            respondido = true
            registrado?.let { runCatching { gestor.unregisterCapabilitiesCallback(it) } }
            Log.d(ETIQUETA, "Diagnóstico de UWB: $datos")
            resultado.success(datos)
        }
        val alRecibir = RangingManager.RangingCapabilitiesCallback { capacidades ->
            datos["estadoUwb"] = capacidades.technologyAvailability[RangingManager.UWB]
            capacidades.uwbCapabilities?.let { uwb ->
                datos["canales"] = uwb.supportedChannels.toList()
                datos["mideDistancia"] = uwb.isDistanceMeasurementSupported
                datos["anguloHorizontal"] = uwb.isAzimuthalAngleSupported
                datos["anguloVertical"] = uwb.isElevationAngleSupported
                datos["segundoPlano"] = uwb.isBackgroundRangingSupported
                datos["intervaloMinimoMs"] = uwb.minimumRangingInterval.toMillis()
            }
            // Fuera del aviso, para no sacarlo de la lista mientras se lo llama.
            hilo.post { responder() }
        }
        registrado = alRecibir
        try {
            gestor.registerCapabilitiesCallback(mainExecutor, alRecibir)
        } catch (e: SecurityException) {
            registrado = null
            datos["problema"] = "sin permiso (${e.message})"
            responder()
            return
        }
        hilo.postDelayed({
            if (!respondido) datos["problema"] = "sin respuesta en $ESPERA_RANGING_MS ms"
            responder()
        }, ESPERA_RANGING_MS)
    }

    companion object {
        private const val CANAL = "blindroute/reconocimiento"
        private const val CANAL_UWB = "blindroute/uwb"
        private const val ETIQUETA = "BlindRoute"

        /// Lo que se espera la respuesta del módulo Ranging en el diagnóstico.
        private const val ESPERA_RANGING_MS = 3000L
    }
}
