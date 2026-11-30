import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'package:controle_financeiro_android/repositories/cartao_repository.dart';
import 'package:controle_financeiro_android/repositories/categoria_repository.dart';
import 'package:controle_financeiro_android/repositories/compra_cartao_repository.dart';
import 'package:controle_financeiro_android/repositories/fatura_repository.dart';
import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/repositories/movimentacao_repository.dart';
import 'package:controle_financeiro_android/screens/cartoes_screen.dart';
import 'package:controle_financeiro_android/screens/cartao_detalhes_screen.dart';
import 'package:controle_financeiro_android/services/cartao_service.dart';
import 'package:controle_financeiro_android/services/compra_cartao_service.dart';
import 'package:controle_financeiro_android/services/fatura_service.dart';
import 'package:controle_financeiro_android/theme/app_theme.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Detalhes do cartao isolam compras, faturas e competencias', (tester) async {
    final caminho = join(await getDatabasesPath(), 'teste_cartao_detalhes_67_2.db');
    await deleteDatabase(caminho);
    final schema = await rootBundle.loadString('assets/sql/schema.sql');
    final db = await openDatabase(caminho, version: 1,
      onConfigure: (b) async { await b.execute('PRAGMA foreign_keys = ON'); },
      onCreate: (b, v) async {
        for (final comando in schema.split(';')) {
          if (comando.trim().isNotEmpty) {
            await b.execute(comando.trim());
          }
        }
      });
    try {
      final hoje = DateTime.now();
      final atual = DateTime(hoje.year, hoje.month, 1);
      final seguinte = DateTime(hoje.year, hoje.month + 1, 1);
      final terceiro = DateTime(hoje.year, hoje.month + 2, 1);
      String data(DateTime p, int dia) =>
          DateTime(p.year, p.month, dia).toIso8601String().substring(0, 10);
      String competencia(DateTime p) => data(p, 1).substring(0, 7);
      final cartaoRepo = CartaoRepository(banco: db);
      final cartaoService = CartaoService(cartaoRepo);
      final compraService = CompraCartaoService(
        CompraCartaoRepository(banco: db), cartaoRepository: cartaoRepo,
        categoriaRepository: CategoriaRepository(banco: db),
      );
      final faturaRepo = FaturaRepository(banco: db);
      final faturaService = FaturaService(faturaRepo,
        lancamentoRepository: LancamentoRepository(banco: db),
        movimentacaoRepository: MovimentacaoRepository(banco: db),
      );
      final a = await cartaoService.cadastrarCartao(nome: 'Cartão Alfa',
        instituicao: 'Banco Alfa', limiteTotal: 500000, diaFechamento: 10, diaVencimento: 20);
      final b = await cartaoService.cadastrarCartao(nome: 'Cartão Beta',
        instituicao: 'Banco Beta', limiteTotal: 200000, diaFechamento: 10, diaVencimento: 20);
      final categoria = await db.insert('categoria', {
        'nome': 'Compras teste', 'tipo': 'DESPESA', 'status': 'ATIVA',
      });
      Future<int> fatura(int id, DateTime p) => db.insert('fatura', {
        'cartao_id': id, 'mes_referencia': competencia(p),
        'data_fechamento': data(p, 10), 'data_vencimento': data(p, 20),
        'status': 'ABERTA',
      });
      final fa = await fatura(a.id!, atual);
      final fb = await fatura(b.id!, atual);
      final futura = await fatura(a.id!, seguinte);
      Future<int> compra(int id, int fat, String nome, int valor, DateTime p,
          {String status = 'ATIVA'}) async {
        final compraId = await db.insert('compra_cartao', {
          'cartao_id': id, 'categoria_id': categoria, 'descricao': nome,
          'data_compra': data(atual, 1), 'valor_total': valor,
          'quantidade_parcelas': 1, 'status': status,
        });
        await db.insert('parcela_cartao', {
          'compra_cartao_id': compraId, 'fatura_id': fat, 'numero_parcela': 1,
          'valor': valor, 'data_prevista': data(p, 20),
        });
        return compraId;
      }
      final idCompra = await compra(a.id!, fa, 'Mercado Alfa', 12345, atual);
      await compra(a.id!, fa, 'Cancelada Alfa', 2000, atual, status: 'CANCELADA');
      await compra(b.id!, fb, 'Exclusiva Beta', 7000, atual);
      final idCompraFutura = await compra(a.id!, futura, 'Compra próxima fatura', 9000, seguinte);

      final mes = await compraService.listarComprasPorCartao(
        cartaoId: a.id!, ano: atual.year, mes: atual.month);
      expect(mes.map((c) => c.descricao), unorderedEquals(['Mercado Alfa', 'Cancelada Alfa']));
      expect((await compraService.listarComprasPorCartao(cartaoId: a.id!)).length, 3);
      expect((await compraService.listarComprasPorCartao(
        cartaoId: a.id!, ano: seguinte.year, mes: seguinte.month)).single.descricao,
        'Compra próxima fatura');
      expect((await compraService.listarComprasPorCartao(
        cartaoId: b.id!, ano: atual.year, mes: atual.month)).single.descricao, 'Exclusiva Beta');
      expect(await compraService.listarComprasPorCartao(
        cartaoId: a.id!, ano: terceiro.year, mes: terceiro.month), isEmpty);
      await expectLater(compraService.listarComprasPorCartao(
        cartaoId: a.id!, ano: atual.year), throwsArgumentError);

      final resumo = await faturaService.listarResumoPorCartao(
        cartaoId: a.id!, ano: atual.year, mes: atual.month);
      expect(resumo.single.valorTotal, 12345);
      expect(resumo.single.situacaoPagamento, 'ABERTA');
      expect((await faturaService.listarResumoPorCartao(cartaoId: a.id!))
        .map((f) => f.id), [futura, fa]);
      expect((await faturaService.listarResumoPorCartao(cartaoId: b.id!)).single.valorTotal, 7000);
      // Fatura aberta não implica edição permitida: o fechamento
      // precisa estar no futuro em relação à data real do aparelho.
      final fechamentoAtual = DateTime(atual.year, atual.month, 10);
      final hojeSemHora = DateTime(hoje.year, hoje.month, hoje.day);
      expect(await compraService.podeAlterarCompra(idCompra),
        fechamentoAtual.isAfter(hojeSemHora));
      expect(await compraService.podeAlterarCompra(idCompraFutura), isTrue);

      await tester.pumpWidget(MaterialApp(theme: AppTheme.temaClaro,
        home: Scaffold(body: CartoesScreen(
          cartaoService: cartaoService, compraService: compraService,
          faturaService: faturaService, faturaRepository: faturaRepo,
        )),
      ));
      await tester.pumpAndSettle();
      final tile = find.byKey(ValueKey('detalhes-cartao-${a.id}'));
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(CartaoDetalhesScreen), findsOneWidget);
      expect(find.text('Cartão Alfa'), findsOneWidget);
      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.text('Mercado Alfa'), 200, scrollable: lista);
      expect(find.text('Mercado Alfa'), findsOneWidget);
      expect(find.text('Exclusiva Beta'), findsNothing);
      expect(find.text('Compra próxima fatura'), findsNothing);
      await tester.scrollUntilVisible(find.text('Por mês'), -200, scrollable: lista);
      await tester.tap(find.byTooltip('Próximo mês'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Compra próxima fatura'), 200, scrollable: lista);
      expect(find.text('Mercado Alfa'), findsNothing);
      await tester.scrollUntilVisible(find.text('Histórico completo'), -200, scrollable: lista);
      await tester.tap(find.text('Histórico completo'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Mercado Alfa'), 200, scrollable: lista);
      expect(find.text('Exclusiva Beta'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(CartaoDetalhesScreen), findsNothing);
      expect(find.text('Meus cartões'), findsOneWidget);

      await faturaService.atualizarFaturasAutomaticamente(dataReferencia: data(atual, 11));
      expect((await faturaService.listarResumoPorCartao(
        cartaoId: a.id!, ano: atual.year, mes: atual.month)).single.situacaoPagamento, 'PENDENTE');
      expect(await compraService.podeAlterarCompra(idCompra), isFalse);
      await faturaService.pagarFatura(faturaId: fa, dataPagamento: data(atual, 12), forma: 'PIX');
      final paga = (await faturaService.listarResumoPorCartao(
        cartaoId: a.id!, ano: atual.year, mes: atual.month)).single;
      expect(paga.situacaoPagamento, 'PAGA');
      expect(paga.valorTotal, 12345);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await db.close();
      await deleteDatabase(caminho);
    }
  });
}
