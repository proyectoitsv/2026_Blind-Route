// Medición del error de la posición (MedicionError, PuntoMedido).
//
// Paso 0.3 del plan de docs/POSICIONAMIENTO_CON_UWB.md: cuántos metros se
// equivoca la posición, para comparar después con el filtro de partículas y
// con UWB. En la navegación de la app del admin, con la medición prendida en
// el panel de ajustes, se toca el plano donde se está parado y, durante
// [MedicionError.duracion], cada posición que calcula la app se compara con
// ese punto. Acá queda sólo la cuenta, que se prueba sin teléfono: la
// pantalla de navegación le pasa las posiciones y muestra los avisos, y el
// panel muestra los resultados.
//
// De cada lectura se miden dos errores: el de la posición calculada y el de
// la celda que muestra la app (la posición llevada al centro de su celda por
// HisteresisCelda). El primero es el que importa para comparar sistemas; el
// segundo suma lo que se pierde al redondear a la grilla.

import 'dart:math' as math;
import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

/// Un punto ya medido.
@immutable
class PuntoMedido {
  const PuntoMedido({
    required this.numero,
    required this.real,
    required this.fuente,
    required this.errores,
    required this.erroresCelda,
    required this.errorDelPromedio,
  });

  /// 1, 2, 3… en el orden en que se midieron.
  final int numero;

  /// Donde se tocó el plano, normalizado.
  final Offset real;

  /// Con qué se calculó la posición ("BLE").
  final String fuente;

  /// El error de cada lectura, en metros.
  final List<double> errores;
  final List<double> erroresCelda;

  /// Lo lejos que quedó del punto real el promedio de las lecturas, en
  /// metros. Null sin lecturas.
  final double? errorDelPromedio;

  int get lecturas => errores.length;

  /// Error medio de las lecturas, en metros. Null sin lecturas.
  double? get errorMedio => _media(errores);
  double? get errorMedioCelda => _media(erroresCelda);

  /// El peor error de las lecturas, en metros. Null sin lecturas.
  double? get errorMaximo => errores.isEmpty ? null : errores.reduce(math.max);

  /// Una línea para el log.
  String get descripcion {
    final medio = errorMedio;
    if (medio == null) return 'Punto $numero ($fuente): sin posición';
    return 'Punto $numero ($fuente): error medio ${textoMetros(medio)}, máximo '
        '${textoMetros(errorMaximo!)}, del promedio ${textoMetros(errorDelPromedio!)}, con la '
        'celda ${textoMetros(errorMedioCelda!)} ($lecturas lecturas)';
  }
}

/// La medición en curso y los puntos medidos.
class MedicionError extends ChangeNotifier {
  MedicionError();

  /// La que comparten la navegación y el panel de ajustes.
  static final MedicionError instancia = MedicionError();

  /// Lo que se mide cada punto. La persona se queda quieta mientras tanto.
  static const Duration duracion = Duration(seconds: 10);

  bool _activa = false;

  /// Si tocar el plano de la navegación mide un punto. No se guarda: al
  /// cerrar la app vuelve a apagarse.
  bool get activa => _activa;
  set activa(bool valor) {
    if (valor == _activa) return;
    _activa = valor;
    if (!valor) _enCurso = null;
    notifyListeners();
  }

  _PuntoEnCurso? _enCurso;

  /// El punto que se está midiendo, normalizado. Null si no hay ninguno.
  Offset? get puntoEnCurso => _enCurso?.real;

  final List<PuntoMedido> _puntos = [];
  List<PuntoMedido> get puntos => List.unmodifiable(_puntos);

  /// Empieza a medir el punto [real] (normalizado). Si había otro en curso,
  /// se descarta.
  void empezar(Offset real, {String fuente = 'BLE'}) {
    _enCurso = _PuntoEnCurso(real, fuente);
    notifyListeners();
  }

  /// Agrega una lectura al punto en curso: [posicion] es la posición
  /// calculada y [posicionCelda], la que muestra la app (normalizadas).
  /// [metrosX] y [metrosY] son las medidas del piso. Sin punto en curso, no
  /// hace nada.
  void agregarLectura({
    required Offset posicion,
    required Offset posicionCelda,
    required double metrosX,
    required double metrosY,
  }) {
    final punto = _enCurso;
    if (punto == null) return;
    double metros(Offset a) => math.sqrt(
      math.pow((a.dx - punto.real.dx) * metrosX, 2) +
          math.pow((a.dy - punto.real.dy) * metrosY, 2),
    );
    punto.errores.add(metros(posicion));
    punto.erroresCelda.add(metros(posicionCelda));
    punto.suma += posicion;
    punto.metrosX = metrosX;
    punto.metrosY = metrosY;
  }

  /// Termina el punto en curso y lo devuelve (null si no había ninguno).
  PuntoMedido? terminar() {
    final punto = _enCurso;
    if (punto == null) return null;
    _enCurso = null;
    final n = punto.errores.length;
    double? delPromedio;
    if (n > 0) {
      final promedio = punto.suma / n.toDouble();
      delPromedio = math.sqrt(
        math.pow((promedio.dx - punto.real.dx) * punto.metrosX, 2) +
            math.pow((promedio.dy - punto.real.dy) * punto.metrosY, 2),
      );
    }
    final medido = PuntoMedido(
      numero: _puntos.length + 1,
      real: punto.real,
      fuente: punto.fuente,
      errores: List.unmodifiable(punto.errores),
      erroresCelda: List.unmodifiable(punto.erroresCelda),
      errorDelPromedio: delPromedio,
    );
    _puntos.add(medido);
    debugPrint('[Error] ${medido.descripcion}');
    final total = resumen;
    if (total != null) debugPrint('[Error] $total');
    notifyListeners();
    return medido;
  }

  /// Todos los errores de todos los puntos, en metros.
  List<double> get _todos => [for (final p in _puntos) ...p.errores];

  /// Error medio de todas las lecturas, en metros. Null sin lecturas.
  double? get errorMedio => _media(_todos);

  /// El error que no se supera en el 90 % de las lecturas, en metros. Null
  /// sin lecturas.
  double? get percentil90 {
    final todos = _todos..sort();
    if (todos.isEmpty) return null;
    final i = ((todos.length - 1) * 0.9).round();
    return todos[i];
  }

  /// El total, en una línea. Null sin lecturas.
  String? get resumen {
    final medio = errorMedio;
    if (medio == null) return null;
    final medidos = _puntos.where((p) => p.lecturas > 0).length;
    return 'Total: error medio ${textoMetros(medio)}, 90 % por debajo de '
        '${textoMetros(percentil90!)} ($medidos ${medidos == 1 ? 'punto' : 'puntos'})';
  }

  /// Descarta el punto en curso sin guardarlo (por ejemplo, al salir de la
  /// navegación antes de que termine).
  void descartarEnCurso() {
    if (_enCurso == null) return;
    _enCurso = null;
    notifyListeners();
  }

  /// Borra los puntos medidos y el que esté en curso.
  void borrar() {
    _puntos.clear();
    _enCurso = null;
    notifyListeners();
  }
}

class _PuntoEnCurso {
  _PuntoEnCurso(this.real, this.fuente);

  final Offset real;
  final String fuente;
  final List<double> errores = [];
  final List<double> erroresCelda = [];
  Offset suma = Offset.zero;
  double metrosX = 0;
  double metrosY = 0;
}

double? _media(List<double> valores) => valores.isEmpty
    ? null
    : valores.reduce((a, b) => a + b) / valores.length;

/// Metros con dos decimales y coma: "2,15 m".
String textoMetros(double metros) => '${metros.toStringAsFixed(2).replaceAll('.', ',')} m';
