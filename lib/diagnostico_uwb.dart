// Diagnóstico de UWB (DiagnosticoUwb, ResultadoUwb, EstadoUwb).
//
// Le pregunta al código de Android (MainActivity.kt, "DIAGNÓSTICO DE UWB")
// si el teléfono tiene UWB, si está activado y qué permite medir, sin abrir
// ninguna sesión. Es el paso 0.2 del plan de docs/POSICIONAMIENTO_CON_UWB.md:
// saber, antes de probar con las placas, si una app puede usar UWB en ese
// teléfono. La hoja que lo muestra está en hoja_diagnostico_uwb.dart; acá
// queda sólo la consulta y cómo se dice cada resultado, que se prueba sin
// teléfono.

import 'package:flutter/foundation.dart' show debugPrint, immutable;
import 'package:flutter/services.dart';

/// Qué dice Android de UWB. Desde Android 16 lo informa el módulo Ranging
/// (los valores de RangingCapabilities); antes no se puede saber.
enum EstadoUwb {
  /// Activado: una app lo puede usar.
  activado,

  /// Apagado desde los ajustes del teléfono.
  apagado,

  /// Bloqueado por la regulación del país donde está el teléfono.
  bloqueadoPorRegulacion,

  /// Restringido en este teléfono (por ejemplo, por una política de la
  /// empresa que lo administra).
  restringido,

  /// Android dice que este teléfono no lo soporta.
  noSoportado,

  /// No se pudo saber (Android 15 o anterior, o el módulo no respondió).
  desconocido;

  /// El valor de RangingCapabilities (NOT_SUPPORTED = 0, DISABLED_USER = 1,
  /// DISABLED_REGULATORY = 2, ENABLED = 3, DISABLED_USER_RESTRICTIONS = 4).
  static EstadoUwb desdeAndroid(int? valor) => switch (valor) {
    0 => noSoportado,
    1 => apagado,
    2 => bloqueadoPorRegulacion,
    3 => activado,
    4 => restringido,
    _ => desconocido,
  };
}

/// Lo que respondió el teléfono.
@immutable
class ResultadoUwb {
  const ResultadoUwb({
    required this.android,
    required this.modelo,
    required this.tieneUwb,
    this.estado = EstadoUwb.desconocido,
    this.canales = const [],
    this.mideDistancia,
    this.anguloHorizontal,
    this.anguloVertical,
    this.segundoPlano,
    this.intervaloMinimoMs,
    this.problema,
  });

  /// El mapa que manda MainActivity.kt.
  factory ResultadoUwb.desdeMapa(Map<Object?, Object?> datos) {
    bool? siNo(String clave) => datos[clave] as bool?;
    return ResultadoUwb(
      android: datos['android'] as int? ?? 0,
      modelo: datos['modelo'] as String? ?? 'desconocido',
      tieneUwb: datos['tieneUwb'] as bool? ?? false,
      estado: EstadoUwb.desdeAndroid(datos['estadoUwb'] as int?),
      canales: (datos['canales'] as List<Object?>? ?? const [])
          .whereType<int>()
          .toList(),
      mideDistancia: siNo('mideDistancia'),
      anguloHorizontal: siNo('anguloHorizontal'),
      anguloVertical: siNo('anguloVertical'),
      segundoPlano: siNo('segundoPlano'),
      intervaloMinimoMs: datos['intervaloMinimoMs'] as int?,
      problema: datos['problema'] as String?,
    );
  }

  /// Nivel de API de Android (36 = Android 16).
  final int android;

  /// Fabricante y modelo ("Google Pixel 9 Pro XL").
  final String modelo;

  /// Si tiene el hardware (la característica android.hardware.uwb).
  final bool tieneUwb;

  final EstadoUwb estado;

  /// Canales UWB que soporta (5 y 9 son los de las placas Qorvo).
  final List<int> canales;

  final bool? mideDistancia;

  /// Ángulo de llegada en horizontal (azimut) y en vertical (elevación).
  final bool? anguloHorizontal;
  final bool? anguloVertical;

  /// Si deja medir con la app en segundo plano.
  final bool? segundoPlano;

  /// Lo más seguido que deja medir, en ms.
  final int? intervaloMinimoMs;

  /// Por qué el módulo Ranging no respondió (sin permiso, sin respuesta).
  final String? problema;

  /// La versión de Android que corresponde a [android].
  String get versionAndroid => switch (android) {
    >= 37 => '${android - 20}',
    36 => '16',
    35 => '15',
    34 => '14',
    33 => '13',
    32 => '12L',
    31 => '12',
    30 => '11',
    29 => '10',
    28 => '9',
    27 => '8.1',
    26 => '8.0',
    25 => '7.1',
    24 => '7.0',
    _ => 'API $android',
  };

  /// La conclusión, en una oración (tuteo: es de la app del admin).
  String get conclusion {
    if (!tieneUwb) {
      return 'Este teléfono no tiene UWB: va a usar el BLE.';
    }
    return switch (estado) {
      EstadoUwb.activado =>
        'UWB está activado y la app lo puede usar. Sigue la prueba con la '
            'placa (paso 1.1 del plan).',
      EstadoUwb.apagado =>
        'UWB está apagado. Actívalo en los ajustes del teléfono y vuelve a '
            'consultar.',
      EstadoUwb.bloqueadoPorRegulacion =>
        'UWB está bloqueado por la regulación del país: acá el teléfono no '
            'lo puede usar.',
      EstadoUwb.restringido =>
        'UWB está restringido en este teléfono (por ejemplo, por una '
            'política de la empresa que lo administra).',
      EstadoUwb.noSoportado =>
        'Tiene el hardware, pero Android dice que UWB no está soportado.',
      EstadoUwb.desconocido when android < 36 =>
        'Tiene UWB, pero con Android $versionAndroid no se puede saber si '
            'está activado: hace falta Android 16 o superior.',
      EstadoUwb.desconocido =>
        'Tiene UWB, pero Android no respondió si está activado'
            '${problema == null ? '' : ' ($problema)'}.',
    };
  }

  /// Los datos, como filas de título y valor.
  List<(String, String)> get filas {
    String siNo(bool? v) => v == null ? 'Sin dato' : (v ? 'Sí' : 'No');
    return [
      ('Teléfono', modelo),
      ('Android', '$versionAndroid (API $android)'),
      ('Hardware UWB', tieneUwb ? 'Sí' : 'No'),
      if (tieneUwb) ('Estado', _textoEstado),
      if (canales.isNotEmpty)
        ('Canales', canales.length == 1
            ? '${canales.single}'
            : '${canales.sublist(0, canales.length - 1).join(', ')} y '
                  '${canales.last}'),
      if (mideDistancia != null) ('Mide distancia', siNo(mideDistancia)),
      if (anguloHorizontal != null)
        ('Ángulo horizontal', siNo(anguloHorizontal)),
      if (anguloVertical != null) ('Ángulo vertical', siNo(anguloVertical)),
      if (segundoPlano != null) ('En segundo plano', siNo(segundoPlano)),
      if (intervaloMinimoMs != null)
        ('Intervalo mínimo', '$intervaloMinimoMs ms'),
      if (problema != null) ('Problema', problema!),
    ];
  }

  String get _textoEstado => switch (estado) {
    EstadoUwb.activado => 'Activado',
    EstadoUwb.apagado => 'Apagado',
    EstadoUwb.bloqueadoPorRegulacion => 'Bloqueado por regulación',
    EstadoUwb.restringido => 'Restringido',
    EstadoUwb.noSoportado => 'No soportado',
    EstadoUwb.desconocido => 'Sin dato',
  };
}

/// La consulta al código de Android.
class DiagnosticoUwb {
  DiagnosticoUwb._();

  static const MethodChannel _canal = MethodChannel('blindroute/uwb');

  /// Lo que el teléfono dice de UWB. Null fuera de Android (las pruebas) o
  /// si el código de Android falló.
  static Future<ResultadoUwb?> consultar() async {
    try {
      final datos = await _canal.invokeMapMethod<Object?, Object?>(
        'diagnostico',
      );
      if (datos == null) return null;
      final resultado = ResultadoUwb.desdeMapa(datos);
      debugPrint('[UWB] ${resultado.modelo}, Android '
          '${resultado.versionAndroid}: ${resultado.conclusion}');
      return resultado;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('[UWB] No se pudo hacer el diagnóstico: $e');
      return null;
    }
  }
}
