import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/screens/dashboard_screen.dart';
import 'package:controle_financeiro_android/services/competencia_service.dart';
import 'package:controle_financeiro_android/services/dashboard_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory pasta;
  late Database db;
  late DashboardService service;

  Future<void> lancar(String data, int valor, String tipo) async {
    await db.insert('lancamento', {
      'descricao': '$tipo $data', 'data_prevista': data,
      'valor_previsto': valor, 'tipo': tipo,
      'categoria_id': tipo == 'RECEITA' ? 1 : 2,
      'origem': 'MANUAL', 'status': 'PENDENTE',
    });
  }

  setUp(() async {
    pasta = await Directory(await getDatabasesPath()).createTemp('anual_ciclo_');
    final schema = await rootBundle.loadString('assets/sql/schema.sql');
    db = await openDatabase(p.join(pasta.path, 'isolado.db'), version: 1,
      onConfigure: (b) async { await b.execute('PRAGMA foreign_keys = ON'); },
      onCreate: (b, v) async {
        for (final comando in schema.split(';')) {
          if (comando.trim().isNotEmpty) {
            await b.execute(comando.trim());
          }
        }
      });
    await db.insert('categoria', {'id': 1, 'nome': 'Receitas', 'tipo': 'RECEITA'});
    await db.insert('categoria', {'id': 2, 'nome': 'Despesas', 'tipo': 'DESPESA'});
    service = DashboardService(LancamentoRepository(banco: db));
  });

  tearDown(() async {
    await db.close();
    await pasta.delete(recursive: true);
  });

  testWidgets('doze competencias anuais sem lacunas na virada do ano', (_) async {
    await lancar('2026-01-09', 900, 'RECEITA');
    for (var mes = 1; mes <= 12; mes++) {
      final intervalo = CompetenciaService.intervalo(ano: 2026, mes: mes);
      await lancar(intervalo.inicio, 10000, 'RECEITA');
      final fim = DateTime.parse(intervalo.fimExclusivo)
          .subtract(const Duration(days: 1));
      await lancar(fim.toIso8601String().substring(0, 10), 3000, 'DESPESA');
    }
    await lancar('2027-01-10', 20000, 'RECEITA');
    final anual = await service.obterResumoAnual(ano: 2026);
    expect(anual, hasLength(12));
    for (final mes in anual) {
      expect(mes, (receitas: 10000, despesas: 3000, saldoPrevisto: 7000));
    }
    expect(anual.fold<int>(0, (s, m) => s + m.saldoPrevisto), 84000);
    expect((await service.obterResumoAnual(ano: 2025)).last.receitas, 900);
    expect((await service.obterResumoAnual(ano: 2027)).first.receitas, 20000);
    expect((await service.obterResumoAnual(ano: 2027)).first.despesas, 0);
  });

  testWidgets('visao anual destaca competencia atual e navega entre anos', (tester) async {
    final atual = CompetenciaService.atual();
    final ano = atual.ano;
    await lancar('$ano-12-10', 100000, 'RECEITA');
    await lancar('${ano + 1}-01-09', 30000, 'DESPESA');
    await lancar('${ano + 1}-01-10', 20000, 'RECEITA');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
        DashboardScreen(service: service, iniciarAnual: true))));
    await tester.pumpAndSettle();
    String? texto(String chave) =>
        tester.widget<Text>(find.byKey(ValueKey(chave))).data;
    expect(texto('ano-selecionado'), '$ano');
    expect(find.text('10/01/$ano a 09/01/${ano + 1}'), findsOneWidget);
    expect(texto('saldo-anual'), 'R\$ 700,00');
    final mesAtual = find.byKey(ValueKey('mes-${atual.mes}'));
    await tester.scrollUntilVisible(mesAtual, 250,
        scrollable: find.byType(Scrollable).first);
    expect(find.descendant(of: mesAtual, matching: find.text('Atual')), findsOneWidget);
    final dezembro = find.byKey(const ValueKey('mes-12'));
    await tester.scrollUntilVisible(dezembro, 250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(dezembro);
    await tester.pumpAndSettle();
    expect(dezembro.hitTestable(), findsOneWidget);
    await tester.tap(dezembro);
    await tester.pumpAndSettle();
    expect(find.text('Dezembro de $ano'), findsOneWidget);
    expect(find.text('10/12/$ano a 09/01/${ano + 1}'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('resumo-saldo')),
        matching: find.text('R\$ 700,00')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final proximo = find.byTooltip('Próximo ano');
    await tester.scrollUntilVisible(proximo, -250,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(proximo);
    await tester.pumpAndSettle();
    expect(proximo.hitTestable(), findsOneWidget);
    await tester.tap(proximo);
    await tester.pumpAndSettle();
    expect(texto('ano-selecionado'), '${ano + 1}');
    expect(texto('saldo-anual'), 'R\$ 200,00');
    final voltar = find.text('Voltar ao ano atual');
    await tester.ensureVisible(voltar);
    await tester.tap(voltar);
    await tester.pumpAndSettle();
    expect(texto('ano-selecionado'), '$ano');
    expect(texto('saldo-anual'), 'R\$ 700,00');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
