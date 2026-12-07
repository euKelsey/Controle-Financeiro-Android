import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:controle_financeiro_android/screens/visao_geral_screen.dart';
import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/services/dashboard_service.dart';

class _Repo extends LancamentoRepository {
  int receitas = 500000;
  int despesas = 300000;
  bool falhar = false;
  @override
  Future<({int receitas, int despesas, int saldoPrevisto})> obterResumoMensal({
    required int ano, required int mes,
  }) async {
    if (falhar) throw StateError('Falha simulada');
    return (receitas: receitas, despesas: despesas, saldoPrevisto: receitas - despesas);
  }

  @override
  Future<({int receitasRecebidas, int receitasPendentes, int despesasPagas, int despesasPendentes})>
      obterTotaisPainel({required int ano, required int mes}) async =>
          (receitasRecebidas: 400000, receitasPendentes: 100000,
           despesasPagas: 100000, despesasPendentes: 200000);

  @override
  Future<List<DetalheFinanceiroMensal>> listarDetalhesDespesas({
    required int ano, required int mes,
  }) async => [
    (descricao: 'Conta pendente', categoria: null, data: '2026-12-15',
      valor: 200000, origem: 'MANUAL', status: 'PENDENTE'),
    (descricao: 'Conta paga', categoria: null, data: '2026-12-16',
      valor: 100000, origem: 'MANUAL', status: 'EFETIVADO'),
  ];
}

void main() {
  late _Repo repo;
  late DashboardService service;
  setUp(() {
    repo = _Repo();
    service = DashboardService(repo);
  });

  Widget app([int revisao = 0]) => MaterialApp(home: Scaffold(body:
    VisaoGeralScreen(revisaoDados: revisao, repository: repo, service: service)));

  Future<void> montar(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
  }

  testWidgets('Exibe saldos, comprometimento e apenas pendências', (tester) async {
    await montar(tester);
    expect(find.text('Visão geral'), findsOneWidget);
    expect(find.text('Saldo previsto do período'), findsOneWidget);
    expect(find.text('R\$ 2.000,00'), findsWidgets);
    expect(find.text('R\$ 3.000,00'), findsWidgets);
    expect(find.text('60,0%'), findsOneWidget);
    expect(find.text('Conta pendente'), findsOneWidget);
    expect(find.text('Conta paga'), findsNothing);
    expect(find.text('Saldo previsto anual'), findsNothing);
  });

  testWidgets('Sem receita não divide por zero', (tester) async {
    repo.receitas = 0;
    await montar(tester);
    expect(find.text('Sem receitas previstas para calcular o indicador.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('Comprometimento acima de 100% limita barra', (tester) async {
    repo.despesas = 750000;
    await montar(tester);
    expect(find.text('150,0%'), findsOneWidget);
    expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 1.0);
  });

  testWidgets('Atualiza ao mudar revisão dos dados', (tester) async {
    await montar(tester);
    repo.despesas = 100000;
    await tester.pumpWidget(app(1));
    await tester.pumpAndSettle();
    expect(find.text('20,0%'), findsOneWidget);
  });

  testWidgets('Permite recuperar de falha de consulta', (tester) async {
    repo.falhar = true;
    await montar(tester);
    expect(find.text('Não foi possível carregar a visão geral.'), findsOneWidget);
    repo.falhar = false;
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(find.text('60,0%'), findsOneWidget);
  });

  testWidgets('Planejamento anual abre em página dedicada', (tester) async {
    await montar(tester);
    await tester.ensureVisible(find.text('Planejamento anual'));
    await tester.tap(find.text('Planejamento anual'));
    await tester.pumpAndSettle();
    expect(find.text('Saldo previsto anual'), findsOneWidget);
  });
}
