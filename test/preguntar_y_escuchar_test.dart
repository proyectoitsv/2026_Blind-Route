// PREGUNTAR Y ESCUCHAR SIN HUECO
//
// Con una pregunta, VozService.escuchar la dice y pide el reconocedor
// mientras todavía suena, en el momento que sale de lo que duró esa pregunta
// y de lo que tardó el reconocedor en arrancar las veces anteriores (ver
// voz_service.dart). Se simulan los canales del motor de voz, del
// reconocedor y del código de Android de la app, y se anota en qué orden se
// los llama. La escucha usa siempre el micrófono del teléfono: el plugin de
// voz no abre el de un auricular Bluetooth.

import 'dart:async';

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

  /// Los métodos que se llamaron, de todos los canales, en orden.
  final llamadas = <String>[];
  Map<Object?, Object?>? argumentosInicio;

  final voz = VozService();

  Future<void> esperar() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  /// El reconocedor simulado.
  Future<Object?> atenderEscucha(MethodCall llamada) async {
    llamadas.add(llamada.method);
    switch (llamada.method) {
      case 'initialize':
        argumentosInicio = llamada.arguments as Map<Object?, Object?>?;
        return true;
      case 'has_permission':
      case 'listen':
        return true;
      case 'locales':
        return <Object>[];
    }
    return null;
  }

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    mensajero.setMockMethodCallHandler(_canalVoz, (_) async => 1);
    mensajero.setMockMethodCallHandler(_canalEscucha, atenderEscucha);
    mensajero.setMockMethodCallHandler(_canalApp, (llamada) async {
      llamadas.add(llamada.method);
      switch (llamada.method) {
        case 'microfonoBloqueado':
          return false;
        case 'hayConexion':
          return true;
        case 'consultarIdiomas':
          return {'disponible': false};
      }
      return null;
    });
    await voz.inicializar();
  });

  setUp(() async {
    // Corta lo que haya quedado del test anterior.
    voz.limpiar();
    await esperar();
    llamadas.clear();
  });

  test('el plugin de voz no abre el micrófono de un auricular Bluetooth', () {
    expect(argumentosInicio?['noBluetooth'], isTrue);
  });

  test('con una pregunta: la primera vez el reconocedor se pide al terminarla '
      'y, con lo que se midió, mientras todavía suena', () async {
    // El motor simulado no avisa solo que terminó una frase: si quedara una
    // "sonando", la pregunta esperaría su corte.
    await voz.detener();
    await esperar();
    llamadas.clear();
    const codec = StandardMethodCodec();
    final reloj = Stopwatch()..start();
    final momentos = <String, int>{};
    mensajero.setMockMethodCallHandler(_canalVoz, (llamada) async {
      if (llamada.method == 'speak') {
        llamadas.add('speak');
        momentos['speak'] = reloj.elapsedMilliseconds;
      }
      return 1;
    });
    mensajero.setMockMethodCallHandler(_canalEscucha, (llamada) {
      if (llamada.method == 'listen') {
        momentos['listen'] = reloj.elapsedMilliseconds;
      }
      return atenderEscucha(llamada);
    });
    addTearDown(() {
      mensajero.setMockMethodCallHandler(_canalVoz, (_) async => 1);
      mensajero.setMockMethodCallHandler(_canalEscucha, atenderEscucha);
    });
    // Lo que avisan los plugins desde Android.
    Future<void> avisar(String canal, String metodo, [Object? argumentos]) =>
        mensajero.handlePlatformMessage(
          canal,
          codec.encodeMethodCall(MethodCall(metodo, argumentos)),
          (_) {},
        );
    Future<void> terminarPregunta() => avisar('flutter_tts', 'speak.onComplete');
    // El reconocedor empieza a grabar: llega el primer nivel de sonido.
    Future<void> empezarAGrabar() async {
      await avisar(_canalEscucha.name, 'notifyStatus', 'listening');
      await avisar(_canalEscucha.name, 'soundLevelChange', 1.0);
    }

    // Primera vez: sin medidas, el reconocedor se pide al terminar.
    var preguntas = 0;
    unawaited(voz.escuchar(
      pregunta: '¿A dónde vas?',
      onResultado: (_) {},
      onError: (_) {},
      onEscuchando: (activo) {
        if (activo) preguntas++;
      },
      timeout: const Duration(seconds: 1),
    ));
    await esperar();
    expect(llamadas, contains('speak'));
    expect(llamadas, isNot(contains('listen')));
    expect(preguntas, 0, reason: 'todavía no se escucha');
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    await terminarPregunta();
    await esperar();
    expect(llamadas, contains('listen'));
    expect(preguntas, 1);
    // El reconocedor tarda 0,8 s en arrancar.
    final pedido = momentos['listen']!;
    await Future<void>.delayed(const Duration(milliseconds: 800));
    await empezarAGrabar();
    expect(reloj.elapsedMilliseconds - pedido, greaterThanOrEqualTo(800));
    await voz.detenerEscucha();
    await esperar();

    // Segunda vez: la pregunta duró ~1 s y el reconocedor tarda ~0,8 s; para
    // que empiece a grabar 0,2 s después del fin, se lo pide ~0,4 s después
    // de empezar a decirla. Esta vez la pregunta dura menos (~0,8 s).
    Future<int> preguntarOtraVez(int duraMs) async {
      llamadas.clear();
      momentos.clear();
      unawaited(voz.escuchar(
        pregunta: '¿A dónde vas?',
        onResultado: (_) {},
        onError: (_) {},
        timeout: const Duration(seconds: 1),
      ));
      await Future<void>.delayed(Duration(milliseconds: duraMs));
      expect(llamadas, contains('speak'));
      expect(llamadas, contains('listen'),
          reason: 'se pide con la pregunta sonando');
      final pedidoA = momentos['listen']! - momentos['speak']!;
      await terminarPregunta();
      await voz.detenerEscucha();
      await esperar();
      return pedidoA;
    }

    expect(await preguntarOtraVez(800), inInclusiveRange(300, 600));
    // Tercera vez: vale lo más que duró la pregunta (~1 s), no la última
    // (~0,8 s), así que se lo sigue pidiendo a ~0,4 s y no a ~0,2 s.
    expect(await preguntarOtraVez(950), inInclusiveRange(320, 600));
  });
}
