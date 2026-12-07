import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/services/lancamento_service.dart';
import 'package:controle_financeiro_android/services/competencia_service.dart';
import 'package:controle_financeiro_android/screens/lancamentos_screen.dart';
import 'package:controle_financeiro_android/theme/app_theme.dart';
import 'package:controle_financeiro_android/screens/dashboard_screen.dart';
import 'package:controle_financeiro_android/services/dashboard_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory pasta;
  late Database db;
  late LancamentoRepository repo;
  late LancamentoService service;
  late int ano;
  late int mes;
  late String data;

  Future<int> lancar(String nome, {String tipo = 'DESPESA',
      String status = 'PENDENTE', int valor = 15000,
      int? faturaId, String? vencimento}) => db.insert('lancamento', {
    'descricao': nome, 'tipo': tipo, 'status': status,
    'valor_previsto': valor, 'data_prevista': vencimento ?? data,
    'categoria_id': tipo == 'RECEITA' ? 2 : 1,
    'origem': faturaId == null ? 'MANUAL' : 'FATURA', 'fatura_id': faturaId,
  });

  setUp(() async {
    pasta = await Directory(await getDatabasesPath()).createTemp('marcacao_ui_');
    final schema = await rootBundle.loadString('assets/sql/schema.sql');
    db = await openDatabase(p.join(pasta.path, 'isolado.db'), version: 1,
      onConfigure: (b) async { await b.execute('PRAGMA foreign_keys = ON'); },
      onCreate: (b, v) async {
        for (final comando in schema.split(';')) {
          if (comando.trim().isNotEmpty) await b.execute(comando.trim());
        }
      });
    repo = LancamentoRepository(banco: db);
    service = LancamentoService(repo);
    final periodo = CompetenciaService.atual();
    ano = periodo.ano;
    mes = periodo.mes;
    data = CompetenciaService.intervalo(ano: ano, mes: mes).inicio;
    await db.insert('categoria', {'id': 1, 'nome': 'Contas', 'tipo': 'DESPESA'});
    await db.insert('categoria', {'id': 2, 'nome': 'Salário', 'tipo': 'RECEITA'});
  });

  tearDown(() async {
    await db.close();
    await pasta.delete(recursive: true);
  });


  testWidgets('Dashboard recebe revisão após marcação e reversão sem navegar', (t) async {
    final id = await lancar('Energia teste');
    final dashboard = DashboardService(repo);
    await t.binding.setSurfaceSize(const Size(430, 1500));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final revisao = ValueNotifier<int>(0);
    addTearDown(revisao.dispose);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.temaClaro,
      home: Scaffold(body: ValueListenableBuilder<int>(
        valueListenable: revisao,
        builder: (_, r, _) => Column(children: [
          Expanded(child: DashboardScreen(service: dashboard, revisaoDados: r)),
          Expanded(child: LancamentosScreen(service: service,
            onDadosAlterados: () => revisao.value++)),
        ]),
      )),
    ));
    await t.pumpAndSettle();
    final caixa = find.byKey(ValueKey('efetivacao-$id'));
    final painel = find.byType(DashboardScreen);
    Finder noPainel(String texto) =>
      find.descendant(of: painel, matching: find.text(texto));
    final dataVisual = data.split('-').reversed.join('/');
    expect(noPainel('Vence em $dataVisual'), findsOneWidget);
    final resumoAntes = await dashboard.obterResumoMensal(ano: ano, mes: mes);
    await t.ensureVisible(caixa);
    await t.tap(caixa);
    await t.pumpAndSettle();
    await t.tap(find.text('Confirmar pagamento'));
    await t.pumpAndSettle();
    expect(revisao.value, 1);
    expect(noPainel('Vence em $dataVisual'), findsNothing);
    expect(noPainel('Nenhum vencimento pendente neste mês.'), findsOneWidget);
    expect(await dashboard.obterResumoMensal(ano: ano, mes: mes), resumoAntes);
    await t.ensureVisible(caixa);
    await t.tap(caixa);
    await t.pumpAndSettle();
    await t.tap(find.text('Confirmar reversão'));
    await t.pumpAndSettle();
    expect(revisao.value, 2);
    expect(noPainel('Vence em $dataVisual'), findsOneWidget);
    expect(await dashboard.obterResumoMensal(ano: ano, mes: mes), resumoAntes);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('recebimento mantém resumo mensal e anual e atualiza detalhes', (_) async {
    final id = await lancar('Salário teste', tipo: 'RECEITA', valor: 500000);
    final dashboard = DashboardService(repo);
    final antes = await dashboard.obterResumoMensal(ano: ano, mes: mes);
    final anual = await dashboard.obterResumoAnual(ano: ano);
    final movimentos = service.criarServicoMovimentacao();
    expect((await dashboard.listarDetalhesReceitas(ano: ano, mes: mes)).single.status, 'PENDENTE');
    await movimentos.efetivarRapidamente(id);
    expect(await dashboard.obterResumoMensal(ano: ano, mes: mes), antes);
    expect(await dashboard.obterResumoAnual(ano: ano), anual);
    expect(await dashboard.listarVencimentosMes(ano: ano, mes: mes), isEmpty);
    expect((await dashboard.listarDetalhesReceitas(ano: ano, mes: mes)).single.status, 'EFETIVADO');
    await movimentos.reverterEfetivacao(id);
    expect((await dashboard.listarDetalhesReceitas(ano: ano, mes: mes)).single.status, 'PENDENTE');
    expect((await dashboard.listarVencimentosMes(ano: ano, mes: mes)).single.id, id);
    expect(await dashboard.obterResumoAnual(ano: ano), anual);
  });

  testWidgets('pagamento de despesa não altera outras pendências nem saldo previsto', (_) async {
    final id = await lancar('Energia teste');
    final outra = await lancar('Internet teste', valor: 10000);
    final dashboard = DashboardService(repo);
    final movimentos = service.criarServicoMovimentacao();
    final antes = await dashboard.obterResumoMensal(ano: ano, mes: mes);
    expect(antes.despesas, 25000);
    await movimentos.efetivarRapidamente(id);
    expect((await dashboard.listarVencimentosMes(ano: ano, mes: mes)).single.id, outra);
    final detalhes = await dashboard.listarDetalhesDespesas(ano: ano, mes: mes);
    expect(detalhes.singleWhere((d) => d.descricao == 'Energia teste').status, 'EFETIVADO');
    expect(await dashboard.obterResumoMensal(ano: ano, mes: mes), antes);
    await movimentos.reverterEfetivacao(id);
    expect((await dashboard.listarVencimentosMes(ano: ano, mes: mes)).map((l) => l.id),
      unorderedEquals([id, outra]));
    expect(await dashboard.obterResumoMensal(ano: ano, mes: mes), antes);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });
}
