import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import 'package:controle_financeiro_android/repositories/lancamento_repository.dart';
import 'package:controle_financeiro_android/repositories/recorrencia_repository.dart';
import 'package:controle_financeiro_android/services/dashboard_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Detalhes mensais incluem recorrencias sem duplicidade', (tester) async {
    final caminho = join(await getDatabasesPath(), 'teste_detalhes_recorrencias_67_1.db');
    await deleteDatabase(caminho);
    final schema = await rootBundle.loadString('assets/sql/schema.sql');
    final db = await openDatabase(caminho, version: 1,
      onConfigure: (b) async { await b.execute('PRAGMA foreign_keys = ON'); },
      onCreate: (b, v) async {
        for (final parte in schema.split(';')) {
          if (parte.trim().isNotEmpty) {
            await b.execute(parte.trim());
          }
        }
      });
    try {
      final receitaId = await db.insert('categoria', {
        'nome': 'Salário teste', 'tipo': 'RECEITA',
      });
      final despesaId = await db.insert('categoria', {
        'nome': 'Moradia teste', 'tipo': 'DESPESA',
      });
      final ano = DateTime.now().year + 1;
      final rec = RecorrenciaRepository(banco: db);
      final dashboard = DashboardService(
        LancamentoRepository(banco: db), recorrencias: rec);
      await rec.cadastrar(tipo: 'RECEITA', descricao: 'Salário recorrente',
        valor: 500000, categoriaId: receitaId, inicio: DateTime(ano, 1, 15),
        quantidadeMeses: 2);
      final despesaRec = await rec.cadastrar(tipo: 'DESPESA', descricao: 'Aluguel recorrente',
        valor: 150000, categoriaId: despesaId, inicio: DateTime(ano, 1, 31),
        quantidadeMeses: 2);

      final receitas = await dashboard.listarDetalhesReceitas(ano: ano, mes: 1);
      final despesas = await dashboard.listarDetalhesDespesas(ano: ano, mes: 1);
      expect(receitas.single.descricao, 'Salário recorrente');
      expect(receitas.single.origem, 'RECORRENCIA');
      expect(receitas.single.status, 'PENDENTE');
      expect(receitas.single.valor, 500000);
      expect(despesas.single.descricao, 'Aluguel recorrente');
      expect(despesas.single.origem, 'RECORRENCIA');
      expect(despesas.single.status, 'PENDENTE');
      expect(despesas.single.valor, 150000);

      final resumo = await dashboard.obterResumoMensal(ano: ano, mes: 1);
      expect(resumo.receitas, receitas.single.valor);
      expect(resumo.despesas, despesas.single.valor);
      expect((await dashboard.listarDetalhesReceitas(ano: ano, mes: 2)).length, 1);
      expect((await dashboard.listarDetalhesDespesas(ano: ano, mes: 2)).single.data,
        RecorrenciaRepository.iso(DateTime(ano, 3, 0)));
      expect(await dashboard.listarDetalhesReceitas(ano: ano, mes: 3), isEmpty);
      expect(await dashboard.listarDetalhesDespesas(ano: ano, mes: 3), isEmpty);
      expect(await db.query('lancamento'), hasLength(4));

      final ocorrencias = await db.query('lancamento',
        where: 'recorrencia_id = ?', whereArgs: [despesaRec], orderBy: 'data_prevista');
      await rec.encerrarDesde(ocorrencias.last['id'] as int);
      expect(await dashboard.listarDetalhesDespesas(ano: ano, mes: 2), isEmpty);
      expect((await dashboard.obterResumoMensal(ano: ano, mes: 2)).despesas, 0);
      expect((await dashboard.listarDetalhesDespesas(ano: ano, mes: 1)).single.valor, 150000);
      expect(await db.query('lancamento'), hasLength(4));
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      await db.close();
      await deleteDatabase(caminho);
    }
  });
}
