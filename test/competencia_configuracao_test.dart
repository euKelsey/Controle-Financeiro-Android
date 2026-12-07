import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:controle_financeiro_android/screens/mais_screen.dart';
import 'package:controle_financeiro_android/services/competencia_service.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    CompetenciaService.configurar(10);
  });
  tearDown(() => CompetenciaService.configurar(10));

  testWidgets('Salvar altera competência e persiste preferência', (tester) async {
    var alteracoes = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      MaisScreen(onCompetenciaAlterada: () => alteracoes++))));
    await tester.tap(find.text('Competência financeira'));
    await tester.pumpAndSettle();
    final dropdown = tester.widget<DropdownButton<int>>(find.byType(DropdownButton<int>));
    dropdown.onChanged!(15);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(CompetenciaService.diaInicio, 15);
    expect(await SharedPreferencesAsync().getInt(CompetenciaService.chavePreferencia), 15);
    expect(alteracoes, 1);
    expect(CompetenciaService.intervalo(ano: 2026, mes: 12).inicio, '2026-12-15');
  });

  testWidgets('Cancelar mantém configuração anterior', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: MaisScreen())));
    await tester.tap(find.text('Competência financeira'));
    await tester.pumpAndSettle();
    tester.widget<DropdownButton<int>>(find.byType(DropdownButton<int>)).onChanged!(20);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(CompetenciaService.diaInicio, 10);
    expect(await SharedPreferencesAsync().getInt(CompetenciaService.chavePreferencia), isNull);
  });
}
