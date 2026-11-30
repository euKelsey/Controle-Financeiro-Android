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

  testWidgets('Limites dos cartoes refletem compras e pagamentos em qualquer competencia', (tester) async {
    final caminho = join(await getDatabasesPath(), 'teste_cartao_limite_67_3.db');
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
      await compra(a.id!, fa, 'Mercado Alfa', 12345, atual);
      await compra(a.id!, fa, 'Cancelada Alfa', 2000, atual, status: 'CANCELADA');
      await compra(b.id!, fb, 'Exclusiva Beta', 7000, atual);
      final idCompraFutura = await compra(a.id!, futura, 'Compra próxima fatura', 9000, seguinte);

      Future<void> conferir(int id, int total, int utilizado) async {
        final limites = await cartaoService.obterLimites(id);
        expect(limites.total, total);
        expect(limites.utilizado, utilizado);
        expect(limites.disponivel, total - utilizado);
      }

      await conferir(a.id!, 500000, 21345);
      await conferir(b.id!, 200000, 7000);
      await expectLater(cartaoService.obterLimites(0), throwsArgumentError);
      await expectLater(cartaoService.obterLimites(999999), throwsArgumentError);

      final zero = await cartaoService.cadastrarCartao(nome: 'Cartão Zero',
        instituicao: 'Banco Zero', limiteTotal: 0, diaFechamento: 10, diaVencimento: 20);
      await conferir(zero.id!, 0, 0);
      final fz = await fatura(zero.id!, seguinte);
      await compra(zero.id!, fz, 'Compra acima do limite', 500, seguinte);
      await conferir(zero.id!, 0, 500);

      await compraService.atualizarCompra(
        compraId: idCompraFutura, categoriaId: categoria,
        descricao: 'Compra próxima fatura', dataCompra: data(atual, 1),
        valorTotal: 10000,
      );
      await conferir(a.id!, 500000, 22345);

      final idCancelamento = await compra(a.id!, futura, 'Compra para cancelar', 3000, seguinte);
      await conferir(a.id!, 500000, 25345);
      await compraService.cancelarCompra(idCancelamento);
      await conferir(a.id!, 500000, 22345);

      await tester.pumpWidget(MaterialApp(theme: AppTheme.temaClaro,
        home: Scaffold(body: CartoesScreen(
          cartaoService: cartaoService, compraService: compraService,
          faturaService: faturaService, faturaRepository: faturaRepo,
        )),
      ));
      await tester.pumpAndSettle();
      final chaveLista = find.byKey(ValueKey('limite-disponivel-cartao-${a.id}'));
      final chaveDetalhes = find.byKey(const ValueKey('limite-disponivel'));
      void valor(Finder finder, String esperado) {
        expect(tester.widget<Text>(finder).data, esperado);
      }
      valor(chaveLista, 'R\$ 4.776,55');
      final tile = find.byKey(ValueKey('detalhes-cartao-${a.id}'));
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byType(CartaoDetalhesScreen), findsOneWidget);
      valor(chaveDetalhes, 'R\$ 4.776,55');
      valor(find.byKey(const ValueKey('limite-utilizado')), 'R\$ 223,45');
      valor(find.byKey(const ValueKey('limite-total')), 'R\$ 5.000,00');
      final lista = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byTooltip('Próximo mês'), 180, scrollable: lista);
      await tester.tap(find.byTooltip('Próximo mês'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(chaveDetalhes, -180, scrollable: lista);
      valor(chaveDetalhes, 'R\$ 4.776,55');
      await tester.scrollUntilVisible(find.text('Histórico completo'), 180, scrollable: lista);
      await tester.tap(find.text('Histórico completo'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(chaveDetalhes, -180, scrollable: lista);
      valor(chaveDetalhes, 'R\$ 4.776,55');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await faturaService.atualizarFaturasAutomaticamente(dataReferencia: data(atual, 11));
      await conferir(a.id!, 500000, 22345);
      await faturaService.pagarFatura(faturaId: fa, dataPagamento: data(atual, 12), forma: 'PIX');
      await conferir(a.id!, 500000, 10000);
      await conferir(b.id!, 200000, 7000);
      await tester.tap(find.byTooltip('Atualizar cartões e faturas'));
      await tester.pumpAndSettle();
      valor(chaveLista, 'R\$ 4.900,00');
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      valor(chaveDetalhes, 'R\$ 4.900,00');
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(ValueKey('detalhes-cartao-${zero.id}')));
      await tester.tap(find.byKey(ValueKey('detalhes-cartao-${zero.id}')));
      await tester.pumpAndSettle();
      valor(chaveDetalhes, '-R\$ 5,00');
      expect(find.text('Limite excedido'), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, 1.0);
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      await db.close();
      await deleteDatabase(caminho);
    }
  });
}
