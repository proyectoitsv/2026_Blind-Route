// Hoja del diagnóstico de UWB (app del administrador).
//
// Se abre desde la barra de la lista de edificios. Al abrirse le pregunta al
// teléfono (DiagnosticoUwb.consultar, que puede tardar hasta 3 s) y muestra
// la conclusión, que TalkBack anuncia, y los datos en un GrupoFilas. "Volver
// a consultar" sirve después de activar UWB en los ajustes del teléfono. La
// consulta y los textos de cada resultado están en diagnostico_uwb.dart.

import 'package:flutter/material.dart';

import 'design/design.dart';
import 'diagnostico_uwb.dart';

/// Abre la hoja del diagnóstico de UWB.
Future<void> mostrarDiagnosticoUwb(BuildContext context) => mostrarHoja<void>(
  context,
  titulo: 'Diagnóstico de UWB',
  contenido: (_) => const _HojaDiagnosticoUwb(),
);

class _HojaDiagnosticoUwb extends StatefulWidget {
  const _HojaDiagnosticoUwb();

  @override
  State<_HojaDiagnosticoUwb> createState() => _HojaDiagnosticoUwbState();
}

class _HojaDiagnosticoUwbState extends State<_HojaDiagnosticoUwb> {
  bool _consultando = true;
  ResultadoUwb? _resultado;

  @override
  void initState() {
    super.initState();
    _consultar();
  }

  Future<void> _consultar() async {
    if (mounted && !_consultando) setState(() => _consultando = true);
    final resultado = await DiagnosticoUwb.consultar();
    if (!mounted) return;
    setState(() {
      _resultado = resultado;
      _consultando = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = EstiloApp.de(context);
    final resultado = _resultado;
    final String conclusion;
    if (_consultando) {
      conclusion = 'Consultando al teléfono…';
    } else if (resultado == null) {
      conclusion = 'No se pudo consultar: el diagnóstico sólo funciona en '
          'un teléfono Android.';
    } else {
      conclusion = resultado.conclusion;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            conclusion,
            style: TipografiaApp.cuerpo.copyWith(color: e.textoPrincipal),
          ),
        ),
        if (resultado != null && !_consultando) ...[
          const SizedBox(height: EspaciadoApp.medio),
          GrupoFilas(
            filas: [
              for (final (titulo, valor) in resultado.filas)
                FilaGrupo(titulo: titulo, valor: valor),
            ],
          ),
        ],
        const SizedBox(height: EspaciadoApp.medio),
        BotonSecundario(
          texto: 'Volver a consultar',
          icono: Icons.refresh_rounded,
          alPresionar: _consultando ? null : _consultar,
        ),
      ],
    );
  }
}
