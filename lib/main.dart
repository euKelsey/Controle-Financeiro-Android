
import 'package:flutter/material.dart';
import 'app/app.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/competencia_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final dia = await SharedPreferencesAsync().getInt(CompetenciaService.chavePreferencia);
    if (dia != null && dia >= 1 && dia <= 31) CompetenciaService.configurar(dia);
  } catch (erro) {
    debugPrint('Erro ao carregar competência: $erro');
  }
  runApp(const ControleFinanceiroApp());
}
