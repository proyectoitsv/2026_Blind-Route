// MEDICIÓN DEL ERROR
//
// La cuenta de medicion_error.dart: el error de cada lectura en metros (con
// las medidas del piso, que pueden ser distintas en X y en Y), el medio, el
// máximo, el del promedio, el de la celda, el total y el 90 %. El toque en el
// plano y el panel se prueban en navegacion_test.dart.

import 'package:blindroute/medicion_error.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// Un piso de 30 × 20 m: 0,1 en X son 3 m y 0,1 en Y son 2 m.
  void leer(MedicionError m, Offset posicion, {Offset? celda}) =>
      m.agregarLectura(
        posicion: posicion,
        posicionCelda: celda ?? posicion,
        metrosX: 30,
        metrosY: 20,
      );

  test('el error de cada lectura, en metros, con las medidas del piso', () {
    final m = MedicionError();
    m.empezar(const Offset(0.5, 0.5));
    leer(m, const Offset(0.6, 0.5), celda: const Offset(0.5, 0.5)); // 3 m
    leer(m, const Offset(0.5, 0.6), celda: const Offset(0.5, 0.5)); // 2 m
    final p = m.terminar()!;
    expect(p.numero, 1);
    expect(p.lecturas, 2);
    expect(p.fuente, 'BLE');
    expect(p.errores[0], closeTo(3, 1e-9));
    expect(p.errores[1], closeTo(2, 1e-9));
    expect(p.errorMedio, closeTo(2.5, 1e-9));
    expect(p.errorMaximo, closeTo(3, 1e-9));
    // El promedio (0,55; 0,55) queda a √(1,5² + 1²) m.
    expect(p.errorDelPromedio, closeTo(1.8028, 1e-4));
    // La celda estaba justo en el punto real.
    expect(p.errorMedioCelda, closeTo(0, 1e-9));
    expect(p.descripcion, contains('error medio 2,50 m'));
  });

  test('sin un punto en curso, las lecturas no cuentan', () {
    final m = MedicionError();
    leer(m, const Offset(0.6, 0.5));
    expect(m.terminar(), isNull);
    expect(m.puntos, isEmpty);
    expect(m.resumen, isNull);
  });

  test('un punto sin posición queda anotado, pero no entra en el total', () {
    final m = MedicionError();
    m.empezar(const Offset(0.2, 0.2));
    final p = m.terminar()!;
    expect(p.lecturas, 0);
    expect(p.errorMedio, isNull);
    expect(p.descripcion, contains('sin posición'));
    m.empezar(const Offset(0.5, 0.5));
    leer(m, const Offset(0.6, 0.5));
    m.terminar();
    expect(m.puntos.length, 2);
    expect(m.puntos.last.numero, 2);
    expect(m.resumen, contains('(1 punto)'));
  });

  test('el total y el 90 % juntan las lecturas de todos los puntos', () {
    final m = MedicionError();
    m.empezar(const Offset(0.5, 0.5));
    // 9 lecturas a 1 m (0,05 en Y) y una a 6 m (0,2 en X).
    for (var i = 0; i < 9; i++) {
      leer(m, const Offset(0.5, 0.55));
    }
    leer(m, const Offset(0.7, 0.5));
    m.terminar();
    expect(m.errorMedio, closeTo(1.5, 1e-9));
    // El 90 % de 10 lecturas: la novena de menor a mayor, 1 m.
    expect(m.percentil90, closeTo(1, 1e-9));
    expect(m.resumen, 'Total: error medio 1,50 m, 90 % por debajo de 1,00 m '
        '(1 punto)');
  });

  test('apagar la medición o salir de la navegación descarta el punto en '
      'curso; borrar saca todo; cada cambio avisa', () {
    final m = MedicionError();
    var avisos = 0;
    m.addListener(() => avisos++);
    m.activa = true;
    m.empezar(const Offset(0.5, 0.5));
    expect(m.puntoEnCurso, const Offset(0.5, 0.5));
    m.activa = false;
    expect(m.puntoEnCurso, isNull);
    m.empezar(const Offset(0.5, 0.5));
    m.descartarEnCurso();
    expect(m.puntoEnCurso, isNull);
    expect(m.puntos, isEmpty);
    m.empezar(const Offset(0.5, 0.5));
    leer(m, const Offset(0.6, 0.5));
    m.terminar();
    m.borrar();
    expect(m.puntos, isEmpty);
    expect(avisos, 8);
  });

  test('los metros con coma y dos decimales', () {
    expect(textoMetros(2.149), '2,15 m');
    expect(textoMetros(0), '0,00 m');
  });
}
