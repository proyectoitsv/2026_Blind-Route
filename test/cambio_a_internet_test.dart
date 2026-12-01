// CAMBIO A INTERNET CON LA PREGUNTA SONANDO
//
// Si el reconocedor del teléfono falla mientras la pregunta todavía suena,
// el de internet, que arranca en unos 0,2 s, se pide recién cuando la
// pregunta termina (ver pasarAInternet en voz_service.dart). En la prueba
// del 01/12/2026 empezó a grabar 37 ms antes del fin de la pregunta y la
// escucha terminó sin texto. Además, la escucha siguiente vuelve a probar en
// el teléfono, salvo después de dos fallas seguidas. Va aparte de
// preguntar_y_escuchar_test.dart porque necesita el español descargado en el
// teléfono; los tests van en orden porque VozService es uno solo y se acuerda
// de las fallas.

import 'dart:async';
import 'dart:convert';

import 'package:blindroute/voz_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _canalVoz = MethodChannel('flutter_tts');
const _canalEscucha = MethodChannel('plugin.csdcorp.com/speech_to_text');
const _canalApp = MethodChannel('blindroute/reconocimiento');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mensajero =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final voz = VozService();

  /// Cada vez que se pidió el reconocedor: true en el teléfono, false por
  /// internet.
  final escuchas = <bool>[];

  Future<void> esperar() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    mensajero.setMockMethodCallHandler(_canalVoz, (_) async => 1);
    mensajero.setMockMethodCallHandler(_canalEscucha, (llamada) async {
      switch (llamada.method) {
        case 'initialize':
        case 'has_permission':
          return true;
        case 'listen':
          final argumentos = llamada.arguments as Map<Object?, Object?>;
          escuchas.add(argumentos['onDevice'] == true);
          return true;
        case 'locales':
          return <Object>[];
      }
      return null;
    });
    // El español descargado en el teléfono, y conexión.
    mensajero.setMockMethodCallHandler(_canalApp, (llamada) async {
      switch (llamada.method) {
        case 'consultarIdiomas':
          return {
            'disponible': true,
            'descargados': ['es-AR'],
            'descargando': <String>[],
            'soportados': ['es-AR'],
          };
        case 'microfonoBloqueado':
          return false;
        case 'hayConexion':
          return true;
      }
      return null;
    });
    await voz.inicializar();
    // La consulta del idioma va aparte (ver _inicializarSTT).
    await esperar();
  });

  const codec = StandardMethodCodec();
  // Lo que avisan los plugins desde Android.
  Future<void> avisar(String canal, String metodo, [Object? argumentos]) =>
      mensajero.handlePlatformMessage(
        canal,
        codec.encodeMethodCall(MethodCall(metodo, argumentos)),
        (_) {},
      );
  Future<void> fallar() => avisar(
    _canalEscucha.name,
    'notifyError',
    jsonEncode({'errorMsg': 'error_server_disconnected', 'permanent': true}),
  );

  test('si el reconocedor del teléfono falla con la pregunta sonando, el de '
      'internet se pide recién cuando la pregunta termina', () async {
    Future<void> terminarPregunta() => avisar('flutter_tts', 'speak.onComplete');
    Future<void> escuchar() => voz.escuchar(
      pregunta: '¿A dónde vas?',
      onResultado: (_) {},
      onError: (_) {},
      timeout: const Duration(seconds: 1),
    );

    // Primera vez, para medir: la pregunta dura ~1 s y el reconocedor del
    // teléfono tarda ~0,8 s en empezar a grabar.
    unawaited(escuchar());
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    await terminarPregunta();
    await esperar();
    expect(escuchas, [true]);
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await avisar(_canalEscucha.name, 'notifyStatus', 'listening');
    await avisar(_canalEscucha.name, 'soundLevelChange', 1.0);
    await voz.detenerEscucha();
    await esperar();

    // Segunda vez: el del teléfono se pide con la pregunta sonando (~0,4 s)
    // y falla.
    escuchas.clear();
    unawaited(escuchar());
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(escuchas, [true], reason: 'se pidió con la pregunta sonando');
    await fallar();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(escuchas, [true], reason: 'la pregunta todavía suena');
    await terminarPregunta();
    await esperar();
    await esperar();
    expect(escuchas, [true, false], reason: 'terminó: se pide por internet');
    await voz.detenerEscucha();
    await esperar();
  });

  test('después de una falla, la escucha siguiente vuelve a probar en el '
      'teléfono; si entiende, las fallas vuelven a cero; con dos seguidas, '
      'sigue por internet', () async {
    // Sin pregunta, el reconocedor se pide enseguida.
    Future<void> escucharYCortar({bool falla = false, bool entiende = false})
        async {
      unawaited(voz.escuchar(
        onResultado: (_) {},
        onError: (_) {},
        timeout: const Duration(seconds: 1),
      ));
      await esperar();
      if (entiende) {
        await avisar(
          _canalEscucha.name,
          'textRecognition',
          jsonEncode({
            'alternates': [
              {'recognizedWords': 'hola', 'confidence': 0.9},
            ],
            'resultType': 2,
          }),
        );
      }
      if (falla) {
        await fallar();
        // El de internet se pide 150 ms después de la falla.
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      await voz.detenerEscucha();
      await esperar();
    }

    // Venía de una falla (el test anterior): vuelve a probar en el
    // teléfono, y entiende.
    escuchas.clear();
    await escucharYCortar(entiende: true);
    expect(escuchas, [true]);

    // Una falla después de entender es la primera seguida: la siguiente
    // vuelve a probar en el teléfono.
    escuchas.clear();
    await escucharYCortar(falla: true);
    expect(escuchas, [true, false]);

    // Segunda falla seguida.
    escuchas.clear();
    await escucharYCortar(falla: true);
    expect(escuchas, [true, false]);

    // Desde ahora, por internet.
    escuchas.clear();
    await escucharYCortar();
    expect(escuchas, [false]);
  });
}
