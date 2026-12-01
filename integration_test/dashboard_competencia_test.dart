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

  Future<void> lancar(String nome, String data, int valor, String tipo,
      {String status = 'PENDENTE'}) async {
    await db.insert('lancamento', {
      'descricao': nome, 'data_prevista': data, 'valor_previsto': valor,
      'tipo': tipo, 'categoria_id': tipo == 'RECEITA' ? 1 : 2,
      'origem': 'MANUAL', 'status': status,
    });
  }

  setUp(() async {
    pasta = await Directory(await getDatabasesPath()).createTemp('dashboard_ciclo_');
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

  Future<void> abrir(WidgetTester tester, {int? ano, int? mes}) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      DashboardScreen(service: service, anoInicial: ano, mesInicial: mes))));
    await tester.pumpAndSettle();
  }

  Finder resumo(String chave, String valor) => find.descendant(
    of: find.byKey(ValueKey(chave)), matching: find.text(valor));

  Future<void> tocar(WidgetTester tester, Finder alvo) async {
    await tester.ensureVisible(alvo);
    await tester.tap(alvo);
    await tester.pumpAndSettle();
  }

  testWidgets('Dashboard abre na competencia atual e permite retornar', (tester) async {
    final atual = CompetenciaService.atual();
    final periodo = CompetenciaService.intervalo(ano: atual.ano, mes: atual.mes);
    await lancar('Receita atual', periodo.inicio, 123400, 'RECEITA');
    await abrir(tester);
    expect(resumo('resumo-Receitas', 'R\$ 1.234,00'), findsOneWidget);
    await tocar(tester, find.byTooltip('Próximo mês'));
    expect(resumo('resumo-Receitas', 'R\$ 0,00'), findsOneWidget);
    await tocar(tester, find.text('Voltar ao mês atual'));
    expect(resumo('resumo-Receitas', 'R\$ 1.234,00'), findsOneWidget);
    expect(find.text('Voltar ao mês atual'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('detalhes de receitas respeitam os dois lados do corte', (tester) async {
    await lancar('Receita anterior', '2026-11-09', 9000, 'RECEITA');
    await lancar('Receita inicial', '2026-11-10', 10000, 'RECEITA');
    await lancar('Receita final', '2026-12-09', 20000, 'RECEITA');
    await lancar('Receita seguinte', '2026-12-10', 40000, 'RECEITA');
    await lancar('Receita cancelada', '2026-12-08', 70000, 'RECEITA',
        status: 'CANCELADO');
    await abrir(tester, ano: 2026, mes: 11);
    expect(find.text('10/11/2026 a 09/12/2026'), findsOneWidget);
    expect(resumo('resumo-Receitas', 'R\$ 300,00'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('resumo-Receitas')));
    expect(find.text('Receitas do mês'), findsOneWidget);
    expect(find.text('R\$ 300,00'), findsOneWidget);
    expect(find.text('2 lançamentos'), findsOneWidget);
    expect(find.text('Receita inicial'), findsOneWidget);
    expect(find.text('Receita final'), findsOneWidget);
    expect(find.text('Receita anterior'), findsNothing);
    expect(find.text('Receita seguinte'), findsNothing);
    expect(find.text('Receita cancelada'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('detalhes de despesas incluem janeiro e navegam sem duplicar', (tester) async {
    await lancar('Despesa dezembro', '2026-12-10', 15000, 'DESPESA');
    await lancar('Despesa janeiro dia nove', '2027-01-09', 25000, 'DESPESA');
    await lancar('Despesa janeiro dia dez', '2027-01-10', 50000, 'DESPESA');
    await abrir(tester, ano: 2026, mes: 12);
    expect(find.text('10/12/2026 a 09/01/2027'), findsOneWidget);
    expect(resumo('resumo-Despesas', 'R\$ 400,00'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('resumo-Despesas')));
    expect(find.text('Despesas do mês'), findsOneWidget);
    expect(find.text('R\$ 400,00'), findsOneWidget);
    expect(find.text('Despesa dezembro'), findsOneWidget);
    expect(find.text('Despesa janeiro dia nove'), findsOneWidget);
    expect(find.text('Despesa janeiro dia dez'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // O Dashboard preserva a posição de rolagem ao retornar dos detalhes.
    // O seletor pode estar fora da árvore de widgets do ListView.
    expect(find.text('Despesas do mês'), findsNothing);
    await tester.scrollUntilVisible(
      find.byTooltip('Próximo mês'), -250,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 20,
    );
    await tocar(tester, find.byTooltip('Próximo mês'));
    expect(find.text('10/01/2027 a 09/02/2027'), findsOneWidget);
    expect(resumo('resumo-Despesas', 'R\$ 500,00'), findsOneWidget);
    await tocar(tester, find.byKey(const ValueKey('resumo-Despesas')));
    expect(find.text('1 lançamentos'), findsOneWidget);
    expect(find.text('Despesa janeiro dia dez'), findsOneWidget);
    expect(find.text('Despesa janeiro dia nove'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
