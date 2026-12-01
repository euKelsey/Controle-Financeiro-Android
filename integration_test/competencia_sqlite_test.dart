import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/repositories/movimentacao_repository.dart';
import 'package:controle_financeiro_android/models/movimentacao_model.dart';
import 'package:controle_financeiro_android/repositories/recorrencia_repository.dart';
import 'package:controle_financeiro_android/services/dashboard_service.dart';
import 'package:controle_financeiro_android/services/lancamento_service.dart';
import 'package:controle_financeiro_android/repositories/cartao_repository.dart';
import 'package:controle_financeiro_android/repositories/categoria_repository.dart';
import 'package:controle_financeiro_android/repositories/compra_cartao_repository.dart';
import 'package:controle_financeiro_android/repositories/fatura_repository.dart';
import 'package:controle_financeiro_android/services/compra_cartao_service.dart';
import 'package:controle_financeiro_android/services/fatura_service.dart';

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

  testWidgets('cadastro recorrente no dia cinco inclui janeiro no ano financeiro', (_) async {
    final rec = RecorrenciaRepository(banco: db);
    final ano = DateTime.now().year + 1;
    final id = await rec.cadastrar(tipo: 'DESPESA', descricao: 'Internet',
        valor: 10000, categoriaId: 1, inicio: DateTime(ano, 12, 5),
        quantidadeMeses: 3);
    final registros = await db.query('lancamento', where: 'recorrencia_id = ?',
        whereArgs: [id], orderBy: 'data_prevista');
    expect(registros.map((r) => r['data_prevista']),
        ['$ano-12-05', '${ano + 1}-01-05']);
    expect((await repo.obterResumoMensal(ano: ano, mes: 11)).despesas, 10000);
    expect((await repo.obterResumoMensal(ano: ano, mes: 12)).despesas, 10000);
  });

  testWidgets('cadastro no dia dez nao gera janeiro fora do horizonte', (_) async {
    final rec = RecorrenciaRepository(banco: db);
    final ano = DateTime.now().year + 1;
    final id = await rec.cadastrar(tipo: 'RECEITA', descricao: 'Salario',
        valor: 50000, categoriaId: 2, inicio: DateTime(ano, 12, 10),
        quantidadeMeses: 3);
    final registros = await db.query('lancamento', where: 'recorrencia_id = ?',
        whereArgs: [id]);
    expect(registros.single['data_prevista'], '$ano-12-10');
    expect((await repo.obterResumoMensal(ano: ano, mes: 12)).receitas, 50000);
  });

  testWidgets('dashboard gera ocorrencia legada de janeiro sem duplicar dezembro', (_) async {
    await db.insert('recorrencia', {
      'id': 101, 'tipo_lancamento': 'DESPESA', 'descricao': 'Conta legada',
      'valor': 10000, 'categoria_id': 1, 'periodicidade': 'MENSAL',
      'data_inicio': '2026-12-09', 'dia_referencia': 9,
    });
    await db.insert('lancamento', {
      'id': 201, 'tipo': 'DESPESA', 'descricao': 'Conta legada',
      'valor_previsto': 10000, 'categoria_id': 1,
      'data_prevista': '2026-12-09', 'recorrencia_id': 101,
      'origem': 'RECORRENCIA', 'status': 'PENDENTE',
    });
    final rec = RecorrenciaRepository(banco: db);
    final dashboard = DashboardService(repo, recorrencias: rec);
    expect((await dashboard.obterResumoAnual(ano: 2026)).last.despesas, 10000);
    expect((await dashboard.listarDetalhesDespesas(ano: 2026, mes: 12)).single.data,
        '2027-01-09');
    expect((await dashboard.listarLancamentosMes(ano: 2026, mes: 12)).single.dataPrevista,
        '2027-01-09');
    expect((await dashboard.listarVencimentosMes(ano: 2026, mes: 12)).single.dataPrevista,
        '2027-01-09');
    expect(await rec.gerarAte(DateTime(2027, 1, 9)), 0);
    final registros = await db.query('lancamento', orderBy: 'data_prevista');
    expect(registros, hasLength(2));
    expect(registros.first['id'], 201);
  });

  testWidgets('geracao preserva ocorrencias pagas e canceladas', (_) async {
    final rec = RecorrenciaRepository(banco: db);
    final id = await rec.cadastrar(tipo: 'DESPESA', descricao: 'Conta mensal',
        valor: 10000, categoriaId: 1, inicio: DateTime(2026, 11, 5),
        quantidadeMeses: 3);
    await rec.gerarAte(DateTime(2027, 1, 9));
    final registros = await db.query('lancamento', where: 'recorrencia_id = ?',
        whereArgs: [id], orderBy: 'data_prevista');
    expect(registros, hasLength(3));
    final movimentos = MovimentacaoRepository(banco: db);
    await movimentos.inserirEEfetivar(MovimentacaoModel(
        lancamentoId: registros.first['id'] as int, valor: 10000,
        dataMovimentacao: '2026-11-04', forma: 'PIX'));
    await repo.cancelar(registros[1]['id'] as int);
    final antes = await db.query('lancamento', orderBy: 'id ASC');
    expect(await rec.gerarAte(DateTime(2027, 12, 31)), 0);
    expect(await db.query('lancamento', orderBy: 'id ASC'), antes);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 10)).despesas, 10000);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 11)).despesas, 0);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 10000);
    expect(await db.query('movimentacao'), hasLength(1));
  });

  testWidgets('edicao no mesmo mes civil cruza corte sem recriar ocorrencia', (_) async {
    final rec = RecorrenciaRepository(banco: db);
    final id = await rec.cadastrar(tipo: 'DESPESA', descricao: 'Conta editada',
        valor: 10000, categoriaId: 1, inicio: DateTime(2026, 12, 9),
        quantidadeMeses: 1);
    final registro = (await db.query('lancamento', where: 'recorrencia_id = ?',
        whereArgs: [id])).single;
    await rec.editarOcorrencia(id: registro['id'] as int, tipo: 'DESPESA',
        descricao: 'Conta editada', valor: 10000, categoriaId: 1,
        data: DateTime(2026, 12, 10), futuros: false);
    expect(await rec.gerarAte(DateTime(2027, 12, 31)), 0);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 11)).despesas, 0);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 10000);
    expect((await db.query('lancamento')).single['id'], registro['id']);
  });

  testWidgets('service de lancamentos completa horizonte anual de recorrencia', (_) async {
    await db.insert('recorrencia', {
      'tipo_lancamento': 'RECEITA', 'descricao': 'Receita recorrente',
      'valor': 50000, 'categoria_id': 2, 'periodicidade': 'MENSAL',
      'data_inicio': '2026-12-05', 'dia_referencia': 5,
    });
    final rec = RecorrenciaRepository(banco: db);
    final service = LancamentoService(repo, recorrencias: rec);
    final registros = await service.listarPorPeriodo(ano: 2026, mes: 12);
    expect(registros.single.dataPrevista, '2027-01-05');
    expect(registros.single.origem, 'RECORRENCIA');
    expect(registros.single.status, 'PENDENTE');
    expect(await db.query('movimentacao'), isEmpty);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  Future<void> criarCartao() async {
    await db.insert('cartao', {
      'id': 10, 'nome': 'Cartao ciclo', 'instituicao': 'Banco teste',
      'limite_total': 100000, 'dia_fechamento': 25, 'dia_vencimento': 5,
    });
  }

  CompraCartaoService compras() => CompraCartaoService(
      CompraCartaoRepository(banco: db),
      cartaoRepository: CartaoRepository(banco: db),
      categoriaRepository: CategoriaRepository(banco: db));

  FaturaService faturas() => FaturaService(FaturaRepository(banco: db),
      lancamentoRepository: repo,
      movimentacaoRepository: MovimentacaoRepository(banco: db));

  Future<void> comprar(String data, int valor) async {
    await compras().cadastrarCompra(cartaoId: 10, categoriaId: 1,
        descricao: 'Compra $data', dataCompra: data, valorTotal: valor);
  }

  testWidgets('dia dez nao modifica competencia de compras no cartao', (_) async {
    await criarCartao();
    await comprar('2026-12-09', 10000);
    await comprar('2026-12-10', 20000);
    await lancar('2026-12-09', 3000);
    await lancar('2026-12-10', 4000);
    final lista = await faturas().listarFaturas();
    expect(lista, hasLength(1));
    expect(lista.single.mesReferencia, '2026-12');
    expect(lista.single.dataFechamento, '2026-12-25');
    expect(lista.single.dataVencimento, '2027-01-05');
    expect(await faturas().obterTotalFatura(lista.single.id!), 30000);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 11)).despesas, 3000);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 34000);
  });

  testWidgets('fechamento proprio do cartao determina virada de competencia', (_) async {
    await criarCartao();
    await comprar('2026-12-24', 10000);
    await comprar('2026-12-25', 20000);
    final lista = await faturas().listarFaturas();
    expect(lista.map((f) => f.mesReferencia), ['2026-12', '2027-01']);
    expect(lista.map((f) => f.dataVencimento), ['2027-01-05', '2027-02-05']);
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 10000);
    expect((await repo.obterResumoMensal(ano: 2027, mes: 1)).despesas, 20000);
  });

  testWidgets('fechamento e pagamento nao duplicam nem deslocam total da fatura', (_) async {
    await criarCartao();
    await comprar('2026-12-09', 15000);
    final service = faturas();
    final fatura = (await service.listarFaturas()).single;
    final id = fatura.id!;
    Future<void> conferir(String status) async {
      final detalhes = await repo.listarDetalhesDespesas(ano: 2026, mes: 12);
      expect(detalhes, hasLength(1));
      expect(detalhes.single.origem, 'FATURA');
      expect(detalhes.single.status, status);
      expect(detalhes.single.data, '2027-01-05');
      expect(detalhes.single.valor, 15000);
      expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 15000);
      expect((await repo.obterResumoMensal(ano: 2027, mes: 1)).despesas, 0);
    }
    await conferir('ABERTA');
    final antes = await service.atualizarFaturasAutomaticamente(dataReferencia: '2026-12-24');
    expect(antes.faturasFechadas, 0);
    final fechamento = await service.atualizarFaturasAutomaticamente(dataReferencia: '2026-12-25');
    expect(fechamento.faturasFechadas, 1);
    expect(fechamento.lancamentosGerados, 1);
    await conferir('PENDENTE');
    final pagamento = await service.pagarFatura(faturaId: id,
        dataPagamento: '2027-01-12', forma: 'PIX');
    expect(pagamento.valor, 15000);
    expect(pagamento.dataMovimentacao, '2027-01-12');
    await conferir('PAGA');
    await expectLater(service.pagarFatura(faturaId: id,
        dataPagamento: '2027-01-12', forma: 'PIX'), throwsArgumentError);
    expect(await db.query('movimentacao'), hasLength(1));
    expect(await db.query('lancamento'), hasLength(1));
  });

  testWidgets('limite soma faturas de anos distintos e libera apenas a paga', (_) async {
    await criarCartao();
    await comprar('2026-12-09', 15000);
    await comprar('2026-12-25', 25000);
    final cartao = CartaoRepository(banco: db);
    final service = faturas();
    expect(await cartao.calcularLimiteUtilizado(10), 40000);
    await service.atualizarFaturasAutomaticamente(dataReferencia: '2026-12-25');
    expect(await cartao.calcularLimiteUtilizado(10), 40000);
    final lista = await service.listarFaturas();
    await service.pagarFatura(faturaId: lista.first.id!,
        dataPagamento: '2027-01-03', forma: 'PIX');
    expect(await cartao.calcularLimiteUtilizado(10), 25000);
    final dashboard = DashboardService(repo);
    await dashboard.obterResumoAnual(ano: 2026);
    await dashboard.obterResumoAnual(ano: 2027);
    expect(await cartao.calcularLimiteUtilizado(10), 25000);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('listagem de faturas conserva mes civil do vencimento', (_) async {
    await criarCartao();
    await comprar('2026-12-09', 15000);
    await faturas().atualizarFaturasAutomaticamente(dataReferencia: '2026-12-25');
    await lancar('2027-01-05', 3000);
    final dezembro = await repo.listarPorPeriodo(ano: 2026, mes: 12);
    final janeiro = await repo.listarPorPeriodo(ano: 2027, mes: 1);
    expect(dezembro.single.origem, 'MANUAL');
    expect(janeiro.single.origem, 'FATURA');
    expect(janeiro.single.dataPrevista, '2027-01-05');
    expect((await repo.listarVencimentosPorPeriodo(ano: 2026, mes: 12)).single.origem,
        'MANUAL');
    expect((await repo.listarVencimentosPorPeriodo(ano: 2027, mes: 1)).single.origem,
        'FATURA');
    expect((await repo.obterResumoMensal(ano: 2026, mes: 12)).despesas, 18000);
    expect((await repo.obterResumoMensal(ano: 2027, mes: 1)).despesas, 0);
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
