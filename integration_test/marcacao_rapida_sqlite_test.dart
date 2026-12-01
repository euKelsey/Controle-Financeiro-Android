import 'dart:io';

import 'package:controle_financeiro_android/services/lancamento_service.dart';
import 'package:controle_financeiro_android/repositories/recorrencia_repository.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/repositories/movimentacao_repository.dart';
import 'package:controle_financeiro_android/services/movimentacao_service.dart';
import 'package:controle_financeiro_android/models/movimentacao_model.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory pasta;
  late Database db;
  late LancamentoRepository lancamentos;
  late MovimentacaoRepository movimentos;
  late MovimentacaoService service;

  Future<int> lancar({
    String tipo = 'DESPESA',
    String status = 'PENDENTE',
    String data = '2026-12-09',
    int valor = 15000,
    int? recorrenciaId,
    int? faturaId,
  }) => db.insert('lancamento', {
    'tipo': tipo, 'descricao': 'Conta teste', 'valor_previsto': valor,
    'data_prevista': data, 'categoria_id': tipo == 'RECEITA' ? 2 : 1,
    'origem': faturaId != null ? 'FATURA' :
        recorrenciaId != null ? 'RECORRENCIA' : 'MANUAL',
    'status': status, 'recorrencia_id': recorrenciaId, 'fatura_id': faturaId,
    'observacao': 'Preservar observação',
  });

  setUp(() async {
    pasta = await Directory(await getDatabasesPath()).createTemp('marcacao_67_8_');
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
    lancamentos = LancamentoRepository(banco: db);
    movimentos = MovimentacaoRepository(banco: db);
    service = MovimentacaoService(movimentos, lancamentoRepository: lancamentos);
    await db.insert('categoria', {'id': 1, 'nome': 'Contas', 'tipo': 'DESPESA'});
    await db.insert('categoria', {'id': 2, 'nome': 'Salário', 'tipo': 'RECEITA'});
  });

  tearDown(() async {
    await db.close();
    await pasta.delete(recursive: true);
  });

  testWidgets('efetiva despesa integral preservando lançamento e competência', (_) async {
    final id = await lancar();
    final antes = (await lancamentos.buscarPorId(id))!.toMap();
    final diaAntes = DateTime.now().toIso8601String().substring(0, 10);
    final mov = await service.efetivarRapidamente(id);
    final diaDepois = DateTime.now().toIso8601String().substring(0, 10);
    expect(mov.valor, 15000);
    expect(mov.lancamentoId, id);
    expect(mov.forma, 'OUTRO');
    expect(mov.dataMovimentacao, isIn([diaAntes, diaDepois]));
    expect((await lancamentos.buscarPorId(id))!.toMap(),
        {...antes, 'status': 'EFETIVADO'});
    expect((await movimentos.buscarPorLancamentoId(id))!.toMap(), mov.toMap());
    expect((await lancamentos.obterResumoMensal(ano: 2026, mes: 11)).despesas, 15000);
    expect((await lancamentos.obterResumoMensal(ano: 2026, mes: 12)).despesas, 0);
  });

  testWidgets('efetiva receita integral', (_) async {
    final id = await lancar(tipo: 'RECEITA', valor: 500000);
    final mov = await service.efetivarRapidamente(id);
    expect(mov.valor, 500000);
    expect((await lancamentos.buscarPorId(id))!.status, 'EFETIVADO');
    expect(await movimentos.listar(), hasLength(1));
  });

  testWidgets('efetiva somente a ocorrência recorrente selecionada', (_) async {
    final regra = await db.insert('recorrencia', {
      'tipo_lancamento': 'DESPESA', 'descricao': 'Internet', 'valor': 15000,
      'categoria_id': 1, 'periodicidade': 'MENSAL', 'data_inicio': '2026-12-09',
      'dia_referencia': 9,
    });
    final id = await lancar(recorrenciaId: regra);
    final futura = await lancar(recorrenciaId: regra, data: '2027-01-09');
    final antes = await db.query('recorrencia');
    await service.efetivarRapidamente(id);
    expect((await lancamentos.buscarPorId(id))!.status, 'EFETIVADO');
    expect((await lancamentos.buscarPorId(futura))!.status, 'PENDENTE');
    expect(await movimentos.buscarPorLancamentoId(futura), isNull);
    expect(await db.query('recorrencia'), antes);
  });

  testWidgets('bloqueia lançamento inexistente e identificador inválido', (_) async {
    expect(() => service.efetivarRapidamente(0), throwsArgumentError);
    await expectLater(service.efetivarRapidamente(999), throwsArgumentError);
    expect(await db.query('movimentacao'), isEmpty);
  });

  testWidgets('bloqueia lançamento cancelado', (_) async {
    final id = await lancar(status: 'CANCELADO');
    await expectLater(service.efetivarRapidamente(id), throwsArgumentError);
    expect((await lancamentos.buscarPorId(id))!.status, 'CANCELADO');
    expect(await db.query('movimentacao'), isEmpty);
  });

  testWidgets('bloqueia efetivação repetida sem modificar movimentação', (_) async {
    final id = await lancar();
    await service.efetivarRapidamente(id);
    final antes = await db.query('movimentacao');
    await expectLater(service.efetivarRapidamente(id), throwsArgumentError);
    expect(await db.query('movimentacao'), antes);
    expect(antes, hasLength(1));
  });

  testWidgets('bloqueia pendente que já possui movimentação inconsistente', (_) async {
    final id = await lancar();
    await movimentos.inserir(MovimentacaoModel(
      lancamentoId: id, valor: 15000, dataMovimentacao: '2026-12-01', forma: 'PIX'));
    final antes = await db.query('movimentacao');
    await expectLater(service.efetivarRapidamente(id), throwsStateError);
    expect(await db.query('movimentacao'), antes);
    expect((await lancamentos.buscarPorId(id))!.status, 'PENDENTE');
  });

  testWidgets('bloqueia fatura pendente sem modificar registros', (_) async {
    final cartao = await db.insert('cartao', {
      'nome': 'Teste', 'instituicao': 'Teste', 'limite_total': 100000,
      'dia_fechamento': 20, 'dia_vencimento': 5,
    });
    final fatura = await db.insert('fatura', {
      'cartao_id': cartao, 'mes_referencia': '2026-12',
      'data_fechamento': '2026-11-20', 'data_vencimento': '2026-12-05',
      'status': 'FECHADA',
    });
    final id = await lancar(faturaId: fatura, data: '2026-12-05');
    final antes = await db.query('fatura');
    await expectLater(service.efetivarRapidamente(id), throwsArgumentError);
    expect(await db.query('fatura'), antes);
    expect((await lancamentos.buscarPorId(id))!.status, 'PENDENTE');
    expect(await db.query('movimentacao'), isEmpty);
  });

  testWidgets('repository rejeita data impossível e formato incorreto', (_) async {
    final id = await lancar();
    for (final data in ['2026-02-30', '01/12/2026', '2026-12-01T10:00:00']) {
      await expectLater(movimentos.efetivarRapidamente(
        lancamentoId: id, dataMovimentacao: data), throwsArgumentError);
    }
    expect(await db.query('movimentacao'), isEmpty);
    expect((await lancamentos.buscarPorId(id))!.status, 'PENDENTE');
  });

  testWidgets('reverte despesa preservando todos os dados do lançamento', (_) async {
    final id = await lancar();
    final antes = (await lancamentos.buscarPorId(id))!.toMap();
    await service.efetivarRapidamente(id);
    await service.reverterEfetivacao(id);
    expect((await lancamentos.buscarPorId(id))!.toMap(), antes);
    expect(await movimentos.buscarPorLancamentoId(id), isNull);
    expect(await movimentos.listar(), isEmpty);
    expect((await lancamentos.obterResumoMensal(ano: 2026, mes: 11)).despesas, 15000);
    expect((await lancamentos.listarVencimentosPorPeriodo(ano: 2026, mes: 11)).single.id, id);
  });

  testWidgets('reverte receita registrada pelo fluxo convencional', (_) async {
    final id = await lancar(tipo: 'RECEITA', valor: 500000);
    await service.cadastrarMovimentacao(
      lancamentoId: id, valor: 500000, dataMovimentacao: '2026-12-01',
      forma: 'PIX', observacao: 'Recebimento original',
    );
    await service.reverterEfetivacao(id);
    expect((await lancamentos.buscarPorId(id))!.status, 'PENDENTE');
    expect(await movimentos.buscarPorLancamentoId(id), isNull);
    expect((await lancamentos.obterResumoMensal(ano: 2026, mes: 11)).receitas, 500000);
  });

  testWidgets('reverte apenas a ocorrência recorrente selecionada', (_) async {
    final regra = await db.insert('recorrencia', {
      'tipo_lancamento': 'DESPESA', 'descricao': 'Internet', 'valor': 15000,
      'categoria_id': 1, 'periodicidade': 'MENSAL', 'data_inicio': '2026-12-09',
      'dia_referencia': 9,
    });
    final id = await lancar(recorrenciaId: regra);
    final futura = await lancar(recorrenciaId: regra, data: '2027-01-09');
    final outra = await lancar(valor: 25000);
    await service.efetivarRapidamente(id);
    await service.efetivarRapidamente(outra);
    final antesRegra = await db.query('recorrencia');
    final antesFutura = (await lancamentos.buscarPorId(futura))!.toMap();
    final antesOutra = (await lancamentos.buscarPorId(outra))!.toMap();
    final antesMov = (await movimentos.buscarPorLancamentoId(outra))!.toMap();
    await service.reverterEfetivacao(id);
    expect((await lancamentos.buscarPorId(id))!.status, 'PENDENTE');
    expect(await movimentos.buscarPorLancamentoId(id), isNull);
    expect(await db.query('recorrencia'), antesRegra);
    expect((await lancamentos.buscarPorId(futura))!.toMap(), antesFutura);
    expect((await lancamentos.buscarPorId(outra))!.toMap(), antesOutra);
    expect((await movimentos.buscarPorLancamentoId(outra))!.toMap(), antesMov);
  });

  testWidgets('permite efetivar novamente após reversão sem duplicar', (_) async {
    final id = await lancar();
    await service.efetivarRapidamente(id);
    await service.reverterEfetivacao(id);
    final nova = await service.efetivarRapidamente(id);
    expect(nova.valor, 15000);
    expect(await db.query('movimentacao'), hasLength(1));
    expect((await lancamentos.buscarPorId(id))!.status, 'EFETIVADO');
  });

  testWidgets('bloqueia reversão de pendente, cancelado e inexistente', (_) async {
    final pendente = await lancar();
    final cancelado = await lancar(status: 'CANCELADO');
    final antes = await db.query('lancamento', orderBy: 'id');
    for (final id in [pendente, cancelado, 999, 0]) {
      await expectLater(service.reverterEfetivacao(id), throwsArgumentError);
    }
    expect(await db.query('lancamento', orderBy: 'id'), antes);
    expect(await db.query('movimentacao'), isEmpty);
  });

  testWidgets('bloqueia reversão repetida', (_) async {
    final id = await lancar();
    await service.efetivarRapidamente(id);
    await service.reverterEfetivacao(id);
    await expectLater(service.reverterEfetivacao(id), throwsArgumentError);
    expect((await lancamentos.buscarPorId(id))!.status, 'PENDENTE');
    expect(await db.query('movimentacao'), isEmpty);
  });

  testWidgets('bloqueia reversão quando movimentação está ausente ou inconsistente', (_) async {
    final ausente = await lancar(status: 'EFETIVADO');
    final divergente = await lancar(status: 'EFETIVADO');
    await movimentos.inserir(MovimentacaoModel(
      lancamentoId: divergente, valor: 100, dataMovimentacao: '2026-12-01', forma: 'PIX'));
    final antes = await db.query('lancamento', orderBy: 'id');
    final antesMov = await db.query('movimentacao');
    for (final id in [ausente, divergente]) {
      await expectLater(service.reverterEfetivacao(id), throwsStateError);
    }
    expect(await db.query('lancamento', orderBy: 'id'), antes);
    expect(await db.query('movimentacao'), antesMov);
  });

  testWidgets('bloqueia reversão de fatura efetivada preservando seu pagamento', (_) async {
    final cartao = await db.insert('cartao', {
      'nome': 'Teste', 'instituicao': 'Teste', 'limite_total': 100000,
      'dia_fechamento': 20, 'dia_vencimento': 5,
    });
    final fatura = await db.insert('fatura', {
      'cartao_id': cartao, 'mes_referencia': '2026-12',
      'data_fechamento': '2026-11-20', 'data_vencimento': '2026-12-05',
      'status': 'FECHADA',
    });
    final id = await lancar(faturaId: fatura, data: '2026-12-05', status: 'EFETIVADO');
    await movimentos.inserir(MovimentacaoModel(
      lancamentoId: id, valor: 15000, dataMovimentacao: '2026-12-05', forma: 'PIX'));
    final antes = await db.query('fatura');
    final antesMov = await db.query('movimentacao');
    await expectLater(service.reverterEfetivacao(id), throwsArgumentError);
    expect(await db.query('fatura'), antes);
    expect(await db.query('movimentacao'), antesMov);
    expect((await lancamentos.buscarPorId(id))!.status, 'EFETIVADO');
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('rollback da efetivação quando atualização de status falha', (_) async {
    final id = await lancar();
    final antes = await db.query('lancamento');
    await db.execute("""
      CREATE TRIGGER falha_efetivacao BEFORE UPDATE OF status ON lancamento
      WHEN NEW.status = 'EFETIVADO'
      BEGIN SELECT RAISE(ABORT, 'falha de teste'); END
    """);
    await expectLater(service.efetivarRapidamente(id), throwsA(isA<DatabaseException>()));
    expect(await db.query('lancamento'), antes);
    expect(await db.query('movimentacao'), isEmpty);
    await db.execute('DROP TRIGGER falha_efetivacao');
    await service.efetivarRapidamente(id);
    expect(await db.query('movimentacao'), hasLength(1));
  });

  testWidgets('rollback da reversão restaura movimentação removida', (_) async {
    final id = await lancar();
    await service.efetivarRapidamente(id);
    final antes = await db.query('lancamento');
    final antesMov = await db.query('movimentacao');
    await db.execute("""
      CREATE TRIGGER falha_reversao BEFORE UPDATE OF status ON lancamento
      WHEN NEW.status = 'PENDENTE'
      BEGIN SELECT RAISE(ABORT, 'falha de teste'); END
    """);
    await expectLater(service.reverterEfetivacao(id), throwsA(isA<DatabaseException>()));
    expect(await db.query('lancamento'), antes);
    expect(await db.query('movimentacao'), antesMov);
    await db.execute('DROP TRIGGER falha_reversao');
    await service.reverterEfetivacao(id);
    expect(await db.query('movimentacao'), isEmpty);
  });

  testWidgets('rollback quando inserção da movimentação falha', (_) async {
    final id = await lancar();
    final antes = await db.query('lancamento');
    await db.execute("""
      CREATE TRIGGER falha_insercao BEFORE INSERT ON movimentacao
      BEGIN SELECT RAISE(ABORT, 'falha de teste'); END
    """);
    await expectLater(service.efetivarRapidamente(id), throwsA(isA<DatabaseException>()));
    expect(await db.query('lancamento'), antes);
    expect(await db.query('movimentacao'), isEmpty);
  });

  testWidgets('rollback quando exclusão da movimentação falha', (_) async {
    final id = await lancar();
    await service.efetivarRapidamente(id);
    final antes = await db.query('lancamento');
    final antesMov = await db.query('movimentacao');
    await db.execute("""
      CREATE TRIGGER falha_exclusao BEFORE DELETE ON movimentacao
      BEGIN SELECT RAISE(ABORT, 'falha de teste'); END
    """);
    await expectLater(service.reverterEfetivacao(id), throwsA(isA<DatabaseException>()));
    expect(await db.query('lancamento'), antes);
    expect(await db.query('movimentacao'), antesMov);
  });

  testWidgets('duas efetivações simultâneas geram somente uma movimentação', (_) async {
    final id = await lancar();
    Future<bool> tentar() async {
      try {
        await service.efetivarRapidamente(id);
        return true;
      } on ArgumentError {
        return false;
      }
    }
    final resultados = await Future.wait([tentar(), tentar()]);
    expect(resultados, unorderedEquals([true, false]));
    expect(await db.query('movimentacao'), hasLength(1));
    expect((await lancamentos.buscarPorId(id))!.status, 'EFETIVADO');
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('duas reversões simultâneas removem somente uma movimentação', (_) async {
    final id = await lancar();
    await service.efetivarRapidamente(id);
    Future<bool> tentar() async {
      try {
        await service.reverterEfetivacao(id);
        return true;
      } on ArgumentError {
        return false;
      }
    }
    final resultados = await Future.wait([tentar(), tentar()]);
    expect(resultados, unorderedEquals([true, false]));
    expect(await db.query('movimentacao'), isEmpty);
    expect((await lancamentos.buscarPorId(id))!.status, 'PENDENTE');
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('totais vazios retornam quatro zeros', (_) async {
    expect(await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11),
      (receitasRecebidas: 0, receitasPendentes: 0, despesasPagas: 0, despesasPendentes: 0));
  });

  testWidgets('quatro indicadores separam tipos e situações', (_) async {
    final receita = await lancar(tipo: 'RECEITA', valor: 500000);
    await lancar(tipo: 'RECEITA', valor: 50000);
    final despesa = await lancar(valor: 120000);
    await lancar(valor: 30000);
    await service.efetivarRapidamente(receita);
    await service.efetivarRapidamente(despesa);
    expect(await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11),
      (receitasRecebidas: 500000, receitasPendentes: 50000,
       despesasPagas: 120000, despesasPendentes: 30000));
  });

  testWidgets('totais atualizam após efetivação e reversão sem duplicar', (_) async {
    final despesa = await lancar();
    final receita = await lancar(tipo: 'RECEITA', valor: 50000);
    final antes = await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11);
    expect(antes, (receitasRecebidas: 0, receitasPendentes: 50000,
      despesasPagas: 0, despesasPendentes: 15000));
    await service.efetivarRapidamente(despesa);
    await service.efetivarRapidamente(receita);
    expect(await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11),
      (receitasRecebidas: 50000, receitasPendentes: 0, despesasPagas: 15000, despesasPendentes: 0));
    await service.reverterEfetivacao(despesa);
    await service.reverterEfetivacao(receita);
    expect(await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11), antes);
  });

  testWidgets('totais respeitam dias nove e dez e virada anual', (_) async {
    await lancar(data: '2026-12-09', valor: 100);
    await lancar(data: '2026-12-10', valor: 200);
    final id = await lancar(data: '2027-01-09', valor: 300);
    await lancar(data: '2027-01-10', valor: 400);
    await movimentos.efetivarRapidamente(lancamentoId: id, dataMovimentacao: '2027-02-01');
    expect((await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11)).despesasPendentes, 100);
    expect(await lancamentos.obterTotaisSituacao(ano: 2026, mes: 12),
      (receitasRecebidas: 0, receitasPendentes: 0, despesasPagas: 300, despesasPendentes: 200));
    expect((await lancamentos.obterTotaisSituacao(ano: 2027, mes: 1)).despesasPendentes, 400);
    expect((await lancamentos.obterTotaisSituacao(ano: 2027, mes: 2)).despesasPagas, 0);
  });

  testWidgets('cancelados não entram nos totais mesmo com movimentação histórica', (_) async {
    final id = await lancar(status: 'CANCELADO', valor: 90000);
    await movimentos.inserir(MovimentacaoModel(
      lancamentoId: id, valor: 90000, dataMovimentacao: '2026-12-01', forma: 'PIX'));
    await lancar(tipo: 'RECEITA', status: 'CANCELADO', valor: 100000);
    await lancar(valor: 15000);
    expect(await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11),
      (receitasRecebidas: 0, receitasPendentes: 0, despesasPagas: 0, despesasPendentes: 15000));
  });

  testWidgets('faturas seguem mês civil e incluem pagamentos sem duplicação', (_) async {
    final cartao = await db.insert('cartao', {
      'nome': 'Teste', 'instituicao': 'Teste', 'limite_total': 100000,
      'dia_fechamento': 20, 'dia_vencimento': 5,
    });
    final fatura = await db.insert('fatura', {
      'cartao_id': cartao, 'mes_referencia': '2026-12',
      'data_fechamento': '2026-11-20', 'data_vencimento': '2026-12-05',
      'status': 'FECHADA',
    });
    final id = await lancar(faturaId: fatura, data: '2026-12-05');
    expect((await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11)).despesasPendentes, 0);
    expect((await lancamentos.obterTotaisSituacao(ano: 2026, mes: 12)).despesasPendentes, 15000);
    await movimentos.inserirEEfetivar(MovimentacaoModel(
      lancamentoId: id, valor: 15000, dataMovimentacao: '2026-12-05', forma: 'PIX'));
    expect(await lancamentos.obterTotaisSituacao(ano: 2026, mes: 12),
      (receitasRecebidas: 0, receitasPendentes: 0, despesasPagas: 15000, despesasPendentes: 0));
    expect((await lancamentos.obterTotaisSituacao(ano: 2026, mes: 11)).despesasPagas, 0);
  });

  testWidgets('totais abrangem mais de 500 registros e independem de filtros', (_) async {
    final lote = db.batch();
    for (var i = 0; i < 501; i++) {
      lote.insert('lancamento', {
        'tipo': 'DESPESA', 'descricao': 'Conta teste', 'valor_previsto': 100,
        'data_prevista': '2026-12-09', 'categoria_id': 1,
        'origem': 'MANUAL', 'status': 'PENDENTE',
      });
    }
    await lote.commit(noResult: true);
    await lancar(tipo: 'RECEITA', valor: 50000);
    final s = LancamentoService(lancamentos);
    expect(await s.listarPorPeriodo(ano: 2026, mes: 11, tipo: 'DESPESA',
      status: 'PENDENTE', limite: 500), hasLength(500));
    expect(await s.obterTotaisSituacao(ano: 2026, mes: 11),
      (receitasRecebidas: 0, receitasPendentes: 50000,
       despesasPagas: 0, despesasPendentes: 50100));
  });

  testWidgets('service rejeita competências inválidas', (_) async {
    final s = LancamentoService(lancamentos);
    for (final periodo in [(ano: 2026, mes: 0), (ano: 2026, mes: 13),
        (ano: 0, mes: 1), (ano: 9999, mes: 1)]) {
      await expectLater(s.obterTotaisSituacao(ano: periodo.ano, mes: periodo.mes),
        throwsArgumentError);
    }
  });

  testWidgets('totais geram recorrências pendentes do período sem duplicação', (_) async {
    await db.insert('recorrencia', {
      'tipo_lancamento': 'DESPESA', 'descricao': 'Internet', 'valor': 15000,
      'categoria_id': 1, 'periodicidade': 'MENSAL', 'data_inicio': '2026-12-09',
      'dia_referencia': 9,
    });
    final s = LancamentoService(lancamentos, recorrencias: RecorrenciaRepository(banco: db));
    final antes = await s.obterTotaisSituacao(ano: 2026, mes: 11);
    expect(antes.despesasPendentes, 15000);
    expect(await s.obterTotaisSituacao(ano: 2026, mes: 11), antes);
    final lista = await lancamentos.listarPorPeriodo(ano: 2026, mes: 11);
    expect(lista, hasLength(1));
    await service.efetivarRapidamente(lista.single.id!);
    expect((await s.obterTotaisSituacao(ano: 2026, mes: 11)).despesasPagas, 15000);
    expect((await s.obterTotaisSituacao(ano: 2026, mes: 12)).despesasPendentes, 15000);
  });
}
