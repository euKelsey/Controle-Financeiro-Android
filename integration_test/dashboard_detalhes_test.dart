import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'package:controle_financeiro_android/repositories/fatura_repository.dart';
import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/repositories/movimentacao_repository.dart';
import 'package:controle_financeiro_android/screens/dashboard_screen.dart';
import 'package:controle_financeiro_android/services/dashboard_service.dart';
import 'package:controle_financeiro_android/services/fatura_service.dart';
import 'package:controle_financeiro_android/theme/app_theme.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Detalhes mensais conciliam receitas, despesas e faturas', (tester) async {
    final pasta = await getDatabasesPath();
    final caminho = join(pasta, 'teste_dashboard_detalhes_67_1.db');
    await deleteDatabase(caminho);

    final schema = await rootBundle.loadString('assets/sql/schema.sql');
    final db = await openDatabase(
      caminho,
      version: 1,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (database, version) async {
        for (final comando in schema.split(';')) {
          final sql = comando.trim();
          if (sql.isNotEmpty) await database.execute(sql);
        }
      },
    );

    try {
      final hoje = DateTime.now();
      final periodo = DateTime(hoje.year, hoje.month + 1, 1);

      String data(int dia) {
        return '${periodo.year.toString().padLeft(4, '0')}-'
            '${periodo.month.toString().padLeft(2, '0')}-'
            '${dia.toString().padLeft(2, '0')}';
      }

      final mesReferencia =
          '${periodo.year}-${periodo.month.toString().padLeft(2, '0')}';
      final categoriaId = await db.insert('categoria', {
        'nome': 'Categoria Teste Faturas UI',
        'tipo': 'DESPESA',
        'status': 'ATIVA',
      });

      Future<int> criarCartao(String nome) => db.insert('cartao', {
        'nome': nome,
        'instituicao': 'Banco Teste',
        'limite_total': 500000,
        'dia_fechamento': 10,
        'dia_vencimento': 20,
        'status': 'ATIVO',
      });

      final cartao1 = await criarCartao('Cartão Principal UI');
      final cartao2 = await criarCartao('Cartão Secundário UI');

      Future<int> criarFatura(int cartaoId, int diaVencimento) =>
          db.insert('fatura', {
            'cartao_id': cartaoId,
            'mes_referencia': mesReferencia,
            'data_fechamento': data(10),
            'data_vencimento': data(diaVencimento),
            'status': 'ABERTA',
          });

      final fatura1 = await criarFatura(cartao1, 20);
      final fatura2 = await criarFatura(cartao2, 25);

      Future<void> criarCompra({
        required int cartaoId,
        required int faturaId,
        required int valor,
        required String descricao,
        String status = 'ATIVA',
      }) async {
        final compraId = await db.insert('compra_cartao', {
          'cartao_id': cartaoId,
          'categoria_id': categoriaId,
          'descricao': descricao,
          'data_compra': data(5),
          'valor_total': valor,
          'quantidade_parcelas': 1,
          'status': status,
        });
        await db.insert('parcela_cartao', {
          'compra_cartao_id': compraId,
          'fatura_id': faturaId,
          'numero_parcela': 1,
          'valor': valor,
          'data_prevista': data(20),
        });
      }

      await criarCompra(
        cartaoId: cartao1,
        faturaId: fatura1,
        valor: 25990,
        descricao: 'Supermercado',
      );
      await criarCompra(
        cartaoId: cartao1,
        faturaId: fatura1,
        valor: 8500,
        descricao: 'Farmácia',
      );
      await criarCompra(
        cartaoId: cartao1,
        faturaId: fatura1,
        valor: 2000,
        descricao: 'Compra cancelada',
        status: 'CANCELADA',
      );
      await criarCompra(
        cartaoId: cartao2,
        faturaId: fatura2,
        valor: 5000,
        descricao: 'Compra segundo cartão',
      );

      final faturaRepo = FaturaRepository(banco: db);
      final lancamentoRepo = LancamentoRepository(banco: db);
      final movimentacaoRepo = MovimentacaoRepository(banco: db);
      final service = DashboardService(
        lancamentoRepo,
        faturaRepository: faturaRepo,
      );

      final receitaId = await db.insert('categoria', {
        'nome': 'Salário', 'tipo': 'RECEITA',
      });
      Future<void> lancar(String tipo, String descricao, int valor,
          int categoria, String dataPrevista, String status) async {
        await db.insert('lancamento', {
          'tipo': tipo, 'descricao': descricao, 'valor_previsto': valor,
          'categoria_id': categoria, 'data_prevista': dataPrevista,
          'status': status, 'origem': 'MANUAL',
        });
      }
      await lancar('RECEITA', 'Salário teste', 500000, receitaId, data(10), 'EFETIVADO');
      await lancar('RECEITA', 'Receita cancelada', 1000, receitaId, data(11), 'CANCELADO');
      await lancar('DESPESA', 'Despesa teste', 10000, categoriaId, data(10), 'EFETIVADO');
      await lancar('DESPESA', 'Despesa cancelada', 1000, categoriaId, data(11), 'CANCELADO');
      final outroMes = DateTime(periodo.year, periodo.month + 1, 20);
      final vencimento = outroMes.toIso8601String().substring(0, 10);
      await db.update('fatura', {'data_vencimento': vencimento}, where: 'id = ?', whereArgs: [fatura1]);

      Future<void> conferirTotais() async {
        final resumo = await service.obterResumoMensal(ano: periodo.year, mes: periodo.month);
        final receitas = await service.listarDetalhesReceitas(ano: periodo.year, mes: periodo.month);
        final despesas = await service.listarDetalhesDespesas(ano: periodo.year, mes: periodo.month);
        expect(receitas.map((i) => i.descricao), ['Salário teste']);
        expect(receitas.single.categoria, 'Salário');
        expect(receitas.fold<int>(0, (s, i) => s + i.valor), resumo.receitas);
        expect(resumo.receitas, 500000);
        expect(despesas.length, 3);
        expect(despesas.fold<int>(0, (s, i) => s + i.valor), resumo.despesas);
        expect(resumo.despesas, 49490);
        expect(despesas.where((i) => i.origem == 'FATURA').length, 2);
      }
      await conferirTotais();

      final faturaService = FaturaService(
        faturaRepo,
        lancamentoRepository: lancamentoRepo,
        movimentacaoRepository: movimentacaoRepo,
      );
      final fechamento = await faturaService.atualizarFaturasAutomaticamente(
        dataReferencia: data(11),
      );
      expect(fechamento.faturasFechadas, 2);
      expect(fechamento.lancamentosGerados, 2);

      await conferirTotais();
      await faturaService.pagarFatura(
        faturaId: fatura1,
        dataPagamento: data(12),
        forma: 'PIX',
      );
      await conferirTotais();
      final detalhes = await service.listarDetalhesDespesas(
        ano: periodo.year, mes: periodo.month);
      expect(detalhes.singleWhere((i) => i.descricao == 'Fatura - Cartão Principal UI').status, 'PAGA');
      expect(detalhes.singleWhere((i) => i.descricao == 'Fatura - Cartão Principal UI').data, vencimento);

      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.temaClaro,
        home: Scaffold(body: DashboardScreen(service: service,
          anoInicial: periodo.year, mesInicial: periodo.month)),
      ));
      await tester.pumpAndSettle();
      final receitasCard = find.byKey(const ValueKey('resumo-Receitas'));
      await tester.ensureVisible(receitasCard);
      await tester.tap(receitasCard);
      await tester.pumpAndSettle();
      expect(find.text('Receitas do mês'), findsOneWidget);
      expect(find.text('Salário teste'), findsOneWidget);
      expect(find.text('Despesa teste'), findsNothing);
      expect(find.text('R\$ 5.000,00'), findsNWidgets(2));
      await tester.pageBack();
      await tester.pumpAndSettle();
      final despesasCard = find.byKey(const ValueKey('resumo-Despesas'));
      await tester.ensureVisible(despesasCard);
      await tester.tap(despesasCard);
      await tester.pumpAndSettle();
      expect(find.text('Despesas do mês'), findsOneWidget);
      expect(find.text('R\$ 494,90'), findsOneWidget);
      expect(find.text('Despesa teste'), findsOneWidget);
      expect(find.text('Salário teste'), findsNothing);
      expect(find.text('Despesa cancelada'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.descendant(of: despesasCard, matching: find.text('R\$ 494,90')), findsOneWidget);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await db.close();
      await deleteDatabase(caminho);
    }
  });
}
