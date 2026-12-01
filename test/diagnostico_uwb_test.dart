// DIAGNÓSTICO DE UWB
//
// Cómo se lee lo que manda MainActivity.kt y cómo se dice cada resultado
// (diagnostico_uwb.dart), y la hoja que lo muestra en la app del admin
// (hoja_diagnostico_uwb.dart). El código de Android se simula: que el
// teléfono responda de verdad se prueba en el teléfono.

import 'package:blindroute/diagnostico_uwb.dart';
import 'package:blindroute/hoja_diagnostico_uwb.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ayudas_pantallas.dart';

const _canalUwb = MethodChannel('blindroute/uwb');

/// Lo que respondería un Pixel 9 Pro XL con Android 16 y UWB activado.
const Map<String, Object?> _pixelActivado = {
  'android': 36,
  'modelo': 'Google Pixel 9 Pro XL',
  'tieneUwb': true,
  'estadoUwb': 3,
  'canales': [5, 9],
  'mideDistancia': true,
  'anguloHorizontal': true,
  'anguloVertical': true,
  'segundoPlano': true,
  'intervaloMinimoMs': 96,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mensajero =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(cargarInter);

  group('resultado', () {
    test('cada valor de Android corresponde a su estado', () {
      expect(EstadoUwb.desdeAndroid(0), EstadoUwb.noSoportado);
      expect(EstadoUwb.desdeAndroid(1), EstadoUwb.apagado);
      expect(EstadoUwb.desdeAndroid(2), EstadoUwb.bloqueadoPorRegulacion);
      expect(EstadoUwb.desdeAndroid(3), EstadoUwb.activado);
      expect(EstadoUwb.desdeAndroid(4), EstadoUwb.restringido);
      expect(EstadoUwb.desdeAndroid(null), EstadoUwb.desconocido);
      expect(EstadoUwb.desdeAndroid(9), EstadoUwb.desconocido);
    });

    test('con UWB activado: lo dice, con los datos de lo que mide', () {
      final r = ResultadoUwb.desdeMapa(_pixelActivado);
      expect(r.estado, EstadoUwb.activado);
      expect(r.canales, [5, 9]);
      expect(r.conclusion, contains('activado'));
      expect(r.filas, [
        ('Teléfono', 'Google Pixel 9 Pro XL'),
        ('Android', '16 (API 36)'),
        ('Hardware UWB', 'Sí'),
        ('Estado', 'Activado'),
        ('Canales', '5 y 9'),
        ('Mide distancia', 'Sí'),
        ('Ángulo horizontal', 'Sí'),
        ('Ángulo vertical', 'Sí'),
        ('En segundo plano', 'Sí'),
        ('Intervalo mínimo', '96 ms'),
      ]);
    });

    test('apagado, bloqueado por regulación o restringido: cada uno con su '
        'explicación', () {
      String conclusion(int estado) => ResultadoUwb.desdeMapa({
        'android': 36,
        'modelo': 'X',
        'tieneUwb': true,
        'estadoUwb': estado,
      }).conclusion;
      expect(conclusion(1), contains('Actívalo'));
      expect(conclusion(2), contains('regulación'));
      expect(conclusion(4), contains('restringido'));
    });

    test('sin hardware: va a usar el BLE, y no se informa un estado', () {
      final r = ResultadoUwb.desdeMapa({
        'android': 36,
        'modelo': 'Samsung Galaxy A55',
        'tieneUwb': false,
        'estadoUwb': 0,
      });
      expect(r.conclusion, contains('no tiene UWB'));
      expect(r.filas.map((f) => f.$1), isNot(contains('Estado')));
    });

    test('con Android 15 sólo se sabe el hardware', () {
      final r = ResultadoUwb.desdeMapa({
        'android': 35,
        'modelo': 'X',
        'tieneUwb': true,
      });
      expect(r.estado, EstadoUwb.desconocido);
      expect(r.conclusion, contains('Android 15'));
      expect(r.conclusion, contains('Android 16'));
    });

    test('si el módulo no respondió, se dice por qué', () {
      final r = ResultadoUwb.desdeMapa({
        'android': 36,
        'modelo': 'X',
        'tieneUwb': true,
        'problema': 'sin permiso',
      });
      expect(r.conclusion, contains('sin permiso'));
      expect(r.filas.last, ('Problema', 'sin permiso'));
    });

    test('la versión de Android según el nivel de API', () {
      String version(int api) =>
          ResultadoUwb(android: api, modelo: 'X', tieneUwb: true)
              .versionAndroid;
      expect(version(24), '7.0');
      expect(version(32), '12L');
      expect(version(36), '16');
      expect(version(37), '17');
      expect(version(20), 'API 20');
    });
  });

  group('consulta', () {
    tearDown(() => mensajero.setMockMethodCallHandler(_canalUwb, null));

    test('fuera de Android no hay a quién preguntar: null', () async {
      expect(await DiagnosticoUwb.consultar(), isNull);
    });

    test('lee lo que responde el código de Android', () async {
      mensajero.setMockMethodCallHandler(_canalUwb, (llamada) async {
        expect(llamada.method, 'diagnostico');
        return _pixelActivado;
      });
      final r = await DiagnosticoUwb.consultar();
      expect(r?.estado, EstadoUwb.activado);
      expect(r?.intervaloMinimoMs, 96);
    });
  });

  group('hoja', () {
    tearDown(() => mensajero.setMockMethodCallHandler(_canalUwb, null));

    Future<void> abrir(WidgetTester tester, {double escala = 1}) async {
      await armarPantalla(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => mostrarDiagnosticoUwb(context),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
        escala: escala,
      );
      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('muestra la conclusión, que TalkBack anuncia, y los datos; '
        'etiquetas, 48 dp y contraste', (tester) async {
      final semantica = tester.ensureSemantics();
      mensajero.setMockMethodCallHandler(
        _canalUwb,
        (_) async => _pixelActivado,
      );
      await abrir(tester);
      final conclusion = ResultadoUwb.desdeMapa(_pixelActivado).conclusion;
      expect(find.text('Diagnóstico de UWB'), findsOneWidget);
      expect(find.text(conclusion), findsOneWidget);
      expect(
        tester.getSemantics(find.text(conclusion)),
        isSemantics(isLiveRegion: true),
      );
      expect(find.text('Google Pixel 9 Pro XL'), findsOneWidget);
      expect(find.text('5 y 9'), findsOneWidget);
      expect(find.text('Volver a consultar'), findsOneWidget);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantica.dispose();
    });

    testWidgets('fuera de Android dice que no se pudo consultar', (
      tester,
    ) async {
      // Sin nada que atienda el canal, la respuesta llegaría fuera del
      // tiempo simulado del test: se simula lo que pasa fuera de Android.
      mensajero.setMockMethodCallHandler(
        _canalUwb,
        (_) async => throw MissingPluginException(),
      );
      await abrir(tester);
      expect(find.textContaining('No se pudo consultar'), findsOneWidget);
      expect(find.text('Teléfono'), findsNothing);
    });

    testWidgets('"Volver a consultar" pregunta de nuevo', (tester) async {
      var consultas = 0;
      mensajero.setMockMethodCallHandler(_canalUwb, (_) async {
        consultas++;
        return {..._pixelActivado, 'estadoUwb': consultas == 1 ? 1 : 3};
      });
      await abrir(tester);
      expect(find.textContaining('Actívalo'), findsOneWidget);
      await tester.tap(find.text('Volver a consultar'));
      await tester.pumpAndSettle();
      expect(consultas, 2);
      expect(find.textContaining('activado y la app'), findsOneWidget);
    });

    testWidgets('con la letra al 200 % no se corta ni se parte ninguna '
        'palabra', (tester) async {
      mensajero.setMockMethodCallHandler(
        _canalUwb,
        (_) async => _pixelActivado,
      );
      await abrir(tester, escala: 2);
      expect(tester.takeException(), isNull);
      expect(textosCortados(tester), isEmpty);
      expect(palabrasPartidas(tester), isEmpty);
    });
  });
}
