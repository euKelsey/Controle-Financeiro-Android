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

  Future<void> abrir(WidgetTester t, {bool escuro = false, VoidCallback? onAlteracao}) async {
    // Viewport estável para validar os controles sem depender do modelo do emulador.
    await t.binding.setSurfaceSize(const Size(430, 1000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.temaClaro,
      darkTheme: AppTheme.temaEscuro,
      themeMode: escuro ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(body: LancamentosScreen(service: service, onDadosAlterados: onAlteracao)),
    ));
    await t.pumpAndSettle();
  }

  Finder caixa(int id) => find.byKey(ValueKey('efetivacao-$id'));
  Finder filtro(String status) => find.byKey(ValueKey('filtro-status-$status'));
  Future<void> tocar(WidgetTester t, Finder alvo) async {
    await t.ensureVisible(alvo);
    await t.tap(alvo);
    await t.pumpAndSettle();
  }

  void total(WidgetTester t, String titulo, String valor) {
    final coluna = find.ancestor(of: find.text(titulo), matching: find.byType(Column)).first;
    expect(find.descendant(of: coluna, matching: find.text(valor)), findsOneWidget);
  }

  testWidgets('marca despesa e atualiza indicadores e banco', (t) async {
    final id = await lancar('Energia teste');
    var notificacoes = 0;
    await abrir(t, onAlteracao: () => notificacoes++);
    expect(t.widget<Checkbox>(caixa(id)).value, false);
    total(t, 'Despesas pendentes', r'R$ 150,00');
    await tocar(t, caixa(id));
    expect(find.text('Confirmar pagamento?'), findsOneWidget);
    await tocar(t, find.text('Voltar'));
    expect(t.widget<Checkbox>(caixa(id)).value, false);
    expect(await db.query('movimentacao'), isEmpty);
    expect(notificacoes, 0);
    await tocar(t, caixa(id));
    await tocar(t, find.text('Confirmar pagamento'));
    expect(t.widget<Checkbox>(caixa(id)).value, true);
    expect(t.widget<Checkbox>(caixa(id)).shape, isA<CircleBorder>());
    total(t, 'Despesas pagas', r'R$ 150,00');
    total(t, 'Despesas pendentes', r'R$ 0,00');
    expect((await repo.buscarPorId(id))!.status, 'EFETIVADO');
    expect(await db.query('movimentacao'), hasLength(1));
    expect(notificacoes, 1);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('cancelar confirmação mantém pagamento e confirmar reverte', (t) async {
    final id = await lancar('Internet teste');
    await service.criarServicoMovimentacao().efetivarRapidamente(id);
    await abrir(t);
    await tocar(t, caixa(id));
    expect(find.text('Desfazer pagamento?'), findsOneWidget);
    await tocar(t, find.text('Voltar'));
    expect(t.widget<Checkbox>(caixa(id)).value, true);
    expect(await db.query('movimentacao'), hasLength(1));
    await tocar(t, caixa(id));
    await tocar(t, find.text('Confirmar reversão'));
    expect(t.widget<Checkbox>(caixa(id)).value, false);
    expect((await repo.buscarPorId(id))!.status, 'PENDENTE');
    expect(await db.query('movimentacao'), isEmpty);
    total(t, 'Despesas pendentes', r'R$ 150,00');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('recebimento e reversão funcionam no tema escuro', (t) async {
    final id = await lancar('Salário teste', tipo: 'RECEITA', valor: 500000);
    await abrir(t, escuro: true);
    await tocar(t, caixa(id));
    expect(find.text('Confirmar recebimento?'), findsOneWidget);
    await tocar(t, find.text('Confirmar recebimento'));
    total(t, 'Receitas recebidas', r'R$ 5.000,00');
    await tocar(t, caixa(id));
    expect(find.text('Desfazer recebimento?'), findsOneWidget);
    await tocar(t, find.text('Confirmar reversão'));
    total(t, 'Receitas pendentes', r'R$ 5.000,00');
    expect(await db.query('movimentacao'), isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('filtros refletem mudança de situação e mantêm totais gerais', (t) async {
    final id = await lancar('Energia teste');
    await lancar('Cancelada teste', status: 'CANCELADO');
    await abrir(t);
    await tocar(t, filtro('PENDENTE'));
    expect(find.text('Cancelada teste'), findsNothing);
    await tocar(t, caixa(id));
    await tocar(t, find.text('Confirmar pagamento'));
    expect(find.text('Energia teste'), findsNothing);
    total(t, 'Despesas pagas', r'R$ 150,00');
    await tocar(t, filtro('EFETIVADO'));
    expect(find.text('Energia teste'), findsOneWidget);
    await tocar(t, caixa(id));
    await tocar(t, find.text('Confirmar reversão'));
    expect(find.text('Energia teste'), findsNothing);
    await tocar(t, filtro('CANCELADO'));
    expect(find.text('Cancelada teste'), findsOneWidget);
    await tocar(t, filtro('TODOS'));
    expect(find.text('Energia teste'), findsOneWidget);
    expect(find.text('Cancelada teste'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('faturas e cancelados não possuem caixa de efetivação', (t) async {
    final cancelado = await lancar('Cancelada teste', status: 'CANCELADO');
    final cartao = await db.insert('cartao', {
      'nome': 'Teste', 'instituicao': 'Teste', 'limite_total': 100000,
      'dia_fechamento': 20, 'dia_vencimento': 10,
    });
    final competencia = CompetenciaService.chave(ano: ano, mes: mes);
    final fatura = await db.insert('fatura', {
      'cartao_id': cartao, 'mes_referencia': competencia,
      'data_fechamento': '$competencia-01', 'data_vencimento': data,
      'status': 'FECHADA',
    });
    final id = await lancar('Fatura teste', faturaId: fatura);
    await abrir(t);
    expect(find.text('Fatura teste'), findsOneWidget);
    expect(find.text('Cancelada teste'), findsOneWidget);
    expect(caixa(id), findsNothing);
    expect(caixa(cancelado), findsNothing);
    expect(await db.query('movimentacao'), isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('falha no banco mantém caixa desmarcada e exibe mensagem', (t) async {
    final id = await lancar('Energia teste');
    await db.execute("""
      CREATE TRIGGER falha_ui BEFORE INSERT ON movimentacao
      BEGIN SELECT RAISE(ABORT, 'falha simulada'); END
    """);
    await abrir(t);
    await tocar(t, caixa(id));
    await tocar(t, find.text('Confirmar pagamento'));
    expect(find.textContaining('Não foi possível alterar a situação:'), findsOneWidget);
    expect(t.widget<Checkbox>(caixa(id)).value, false);
    expect((await repo.buscarPorId(id))!.status, 'PENDENTE');
    expect(await db.query('movimentacao'), isEmpty);
    total(t, 'Despesas pendentes', r'R$ 150,00');
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('mantém rolagem ao confirmar pagamento e reversão', (t) async {
    final id = await lancar('Conta no fim da lista');
    for (var i = 0; i < 25; i++) {
      await lancar('Conta adicional $i');
    }
    await abrir(t);
    final lista = find.descendant(of: find.byType(LancamentosScreen),
      matching: find.byType(ListView));
    final controller = t.widget<ListView>(lista).controller!;
    controller.jumpTo(controller.position.maxScrollExtent);
    await t.pumpAndSettle();
    await t.ensureVisible(caixa(id));
    await t.pumpAndSettle();
    final antes = controller.offset;
    expect(antes, greaterThan(0));
    await tocar(t, caixa(id));
    await tocar(t, find.text('Confirmar pagamento'));
    expect(controller.offset, closeTo(antes, 2));
    expect(t.widget<Checkbox>(caixa(id)).value, true);
    await tocar(t, caixa(id));
    await tocar(t, find.text('Confirmar reversão'));
    expect(controller.offset, closeTo(antes, 2));
    expect(t.widget<Checkbox>(caixa(id)).value, false);
    await t.pumpWidget(const SizedBox.shrink());
  });

}
