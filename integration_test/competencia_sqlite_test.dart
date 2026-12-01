import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/repositories/movimentacao_repository.dart';
import 'package:controle_financeiro_android/models/movimentacao_model.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory pasta;
  late Database db;
  late LancamentoRepository repo;

  Future<int> lancar(String data, int valor, {
    String tipo = 'DESPESA', String status = 'PENDENTE',
  }) => db.insert('lancamento', {
    'tipo': tipo, 'descricao': '$tipo $data', 'valor_previsto': valor,
    'data_prevista': data, 'categoria_id': tipo == 'RECEITA' ? 2 : 1,
    'origem': 'MANUAL', 'status': status,
  });

  setUp(() async {
    pasta = await Directory(await getDatabasesPath()).createTemp('competencia_67_7_');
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
    repo = LancamentoRepository(banco: db);
    await db.insert('categoria', {'id': 1, 'nome': 'Contas', 'tipo': 'DESPESA'});
    await db.insert('categoria', {'id': 2, 'nome': 'Salario', 'tipo': 'RECEITA'});
  });

  tearDown(() async {
    await db.close();
    await pasta.delete(recursive: true);
  });

  testWidgets('resumo inclui dia 10 inicial e exclui dia 10 seguinte', (_) async {
    await lancar('2026-11-09', 900);
    await lancar('2026-11-10', 1000);
    await lancar('2026-12-09', 2000);
    await lancar('2026-12-10', 3000);
    await lancar('2026-12-01', 10000, tipo: 'RECEITA');
    expect(await repo.obterResumoMensal(ano: 2026, mes: 11),
        (receitas: 10000, despesas: 3000, saldoPrevisto: 7000));
    expect((await repo.obterResumoMensal(ano: 2026, mes: 10)).despesas, 900);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 3000);
  });

  testWidgets('dezembro inclui janeiro ate o dia nove', (_) async {
    await lancar('2026-12-10', 100);
    await lancar('2027-01-01', 200);
    await lancar('2027-01-09', 300);
    await lancar('2027-01-10', 400);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 600);
    expect((await repo.obterResumoMensal(ano: 2027, mes: 1)).despesas, 400);
  });

  testWidgets('detalhes conciliam com resumo e excluem cancelados', (_) async {
    await lancar('2026-12-09', 5000, tipo: 'RECEITA', status: 'EFETIVADO');
    await lancar('2026-11-10', 7000, tipo: 'RECEITA');
    await lancar('2026-12-10', 9000, tipo: 'RECEITA');
    await lancar('2026-12-08', 1000, tipo: 'RECEITA', status: 'CANCELADO');
    await lancar('2026-12-01', 2000);
    await lancar('2026-12-02', 3000, status: 'EFETIVADO');
    await lancar('2026-12-03', 4000, status: 'CANCELADO');
    final receitas = await repo.listarDetalhesReceitas(ano: 2026, mes: 11);
    final despesas = await repo.listarDetalhesDespesas(ano: 2026, mes: 11);
    final resumo = await repo.obterResumoMensal(ano: 2026, mes: 11);
    expect(receitas.map((i) => i.data), ['2026-11-10', '2026-12-09']);
    expect(despesas.map((i) => i.data), ['2026-12-01', '2026-12-02']);
    expect(receitas.fold<int>(0, (s, i) => s + i.valor), resumo.receitas);
    expect(despesas.fold<int>(0, (s, i) => s + i.valor), resumo.despesas);
    expect(resumo, (receitas: 12000, despesas: 5000, saldoPrevisto: 7000));
  });

  testWidgets('listagem respeita filtros e paginacao no novo ciclo', (_) async {
    final a = await lancar('2026-11-10', 100);
    final b = await lancar('2026-12-09', 200);
    final c = await lancar('2026-12-08', 300, status: 'CANCELADO');
    await lancar('2026-12-07', 400, tipo: 'RECEITA');
    await lancar('2026-12-10', 500);
    final pagina1 = await repo.listarPorPeriodo(ano: 2026, mes: 11,
        tipo: 'DESPESA', limite: 2);
    final pagina2 = await repo.listarPorPeriodo(ano: 2026, mes: 11,
        tipo: 'DESPESA', limite: 2, deslocamento: 2);
    expect(pagina1.map((i) => i.id), [b, c]);
    expect(pagina2.map((i) => i.id), [a]);
    final cancelados = await repo.listarPorPeriodo(ano: 2026, mes: 11,
        status: 'CANCELADO');
    expect(cancelados.single.id, c);
  });

  testWidgets('vencimentos filtram pendentes antes de aplicar limite', (_) async {
    await lancar('2026-11-09', 100);
    final a = await lancar('2026-11-10', 200);
    await lancar('2026-11-11', 300, status: 'EFETIVADO');
    await lancar('2026-11-12', 400, status: 'CANCELADO');
    final b = await lancar('2026-12-09', 500);
    await lancar('2026-12-10', 600);
    final lista = await repo.listarVencimentosPorPeriodo(
        ano: 2026, mes: 11, limite: 2);
    expect(lista.map((i) => i.id), [a, b]);
    expect((await repo.listarVencimentosPorPeriodo(
        ano: 2026, mes: 11, limite: 1)).single.id, a);
  });

  testWidgets('periodos consecutivos nao repetem nem perdem registros', (_) async {
    final ids = <int>[];
    for (final data in ['2024-02-10', '2024-02-29', '2024-03-09',
        '2024-03-10', '2024-04-09']) {
      ids.add(await lancar(data, 100));
    }
    final fev = await repo.listarPorPeriodo(ano: 2024, mes: 2);
    final mar = await repo.listarPorPeriodo(ano: 2024, mes: 3);
    expect(fev, hasLength(3));
    expect(mar, hasLength(2));
    final todos = [...fev, ...mar].map((i) => i.id).toList();
    expect(todos, unorderedEquals(ids));
    expect(todos.toSet(), hasLength(ids.length));
  });

  testWidgets('consultas nao modificam registros nem suas datas originais', (_) async {
    await lancar('2026-12-01', 12345, status: 'EFETIVADO');
    await lancar('2026-12-09', 500);
    final antes = await db.query('lancamento', orderBy: 'id ASC');
    for (final mes in [11, 12]) {
      await repo.obterResumoMensal(ano: 2026, mes: mes);
      await repo.listarPorPeriodo(ano: 2026, mes: mes);
      await repo.listarDetalhesReceitas(ano: 2026, mes: mes);
      await repo.listarDetalhesDespesas(ano: 2026, mes: mes);
      await repo.listarVencimentosPorPeriodo(ano: 2026, mes: mes);
    }
    expect(await db.query('lancamento', orderBy: 'id ASC'), antes);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('pagamento antecipado nao desloca competencia da despesa', (_) async {
    final id = await lancar('2026-12-10', 15000);
    final anterior = await repo.buscarPorId(id);
    final movimentos = MovimentacaoRepository(banco: db);
    final pagamento = await movimentos.inserirEEfetivar(MovimentacaoModel(
      lancamentoId: id, valor: 15000, dataMovimentacao: '2026-12-09',
      forma: 'PIX'));
    final depois = (await repo.buscarPorId(id))!;
    expect(depois.id, anterior!.id);
    expect(depois.dataPrevista, anterior.dataPrevista);
    expect(depois.valorPrevisto, anterior.valorPrevisto);
    expect(depois.status, 'EFETIVADO');
    expect((await repo.obterResumoMensal(ano: 2026, mes: 11)).despesas, 0);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 15000);
    expect((await movimentos.buscarPorLancamentoId(id))!.id, pagamento.id);
    expect(pagamento.dataMovimentacao, '2026-12-09');
    expect(await repo.listarVencimentosPorPeriodo(ano: 2026, mes: 12), isEmpty);
  });

  testWidgets('pagamento atrasado preserva competencia na virada do ano', (_) async {
    final id = await lancar('2027-01-09', 20000);
    final movimentos = MovimentacaoRepository(banco: db);
    await movimentos.inserirEEfetivar(MovimentacaoModel(
      lancamentoId: id, valor: 20000, dataMovimentacao: '2027-02-15',
      forma: 'BOLETO'));
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 20000);
    expect((await repo.obterResumoMensal(ano: 2027, mes: 1)).despesas, 0);
    expect((await repo.obterResumoMensal(ano: 2027, mes: 2)).despesas, 0);
    expect((await repo.buscarPorId(id))!.dataPrevista, '2027-01-09');
    expect((await movimentos.buscarPorLancamentoId(id))!.dataMovimentacao,
        '2027-02-15');
  });

  testWidgets('receita antecipada conserva periodo previsto', (_) async {
    final id = await lancar('2027-01-10', 50000, tipo: 'RECEITA');
    final movimentos = MovimentacaoRepository(banco: db);
    await movimentos.inserirEEfetivar(MovimentacaoModel(
      lancamentoId: id, valor: 50000, dataMovimentacao: '2026-12-31',
      forma: 'TRANSFERENCIA'));
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).receitas, 0);
    expect((await repo.obterResumoMensal(ano: 2027, mes: 1)).receitas, 50000);
    expect((await repo.listarDetalhesReceitas(ano: 2027, mes: 1)).single.data,
        '2027-01-10');
  });

  testWidgets('consultas preservam historico de pagamentos e relacionamentos', (_) async {
    final id = await lancar('2026-12-05', 8000);
    final movimentos = MovimentacaoRepository(banco: db);
    await movimentos.inserirEEfetivar(MovimentacaoModel(
      lancamentoId: id, valor: 8000, dataMovimentacao: '2026-12-12',
      forma: 'PIX', observacao: 'Pagamento historico'));
    final cancelado = await lancar('2026-12-06', 9000);
    await movimentos.inserirEEfetivar(MovimentacaoModel(
      lancamentoId: cancelado, valor: 9000, dataMovimentacao: '2026-12-06',
      forma: 'PIX'));
    await repo.cancelarRegistrado(cancelado);
    final antesLancamentos = await db.query('lancamento', orderBy: 'id ASC');
    final antesMovimentos = await db.query('movimentacao', orderBy: 'id ASC');
    final antesCategorias = await db.query('categoria', orderBy: 'id ASC');
    for (final mes in [11, 12]) {
      await repo.obterResumoMensal(ano: 2026, mes: mes);
      await repo.listarPorPeriodo(ano: 2026, mes: mes);
      await repo.listarDetalhesDespesas(ano: 2026, mes: mes);
      await repo.listarVencimentosPorPeriodo(ano: 2026, mes: mes);
    }
    expect(await db.query('lancamento', orderBy: 'id ASC'), antesLancamentos);
    expect(await db.query('movimentacao', orderBy: 'id ASC'), antesMovimentos);
    expect(await db.query('categoria', orderBy: 'id ASC'), antesCategorias);
    expect((await movimentos.listar()).single.lancamentoId, id);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 11)).despesas, 8000);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('periodo vazio retorna totais zerados e listas vazias', (_) async {
    expect(await repo.obterResumoMensal(ano: 2026, mes: 11),
        (receitas: 0, despesas: 0, saldoPrevisto: 0));
    expect(await repo.listarPorPeriodo(ano: 2026, mes: 11), isEmpty);
    expect(await repo.listarDetalhesReceitas(ano: 2026, mes: 11), isEmpty);
    expect(await repo.listarDetalhesDespesas(ano: 2026, mes: 11), isEmpty);
    expect(await repo.listarVencimentosPorPeriodo(ano: 2026, mes: 11), isEmpty);
  });
}
