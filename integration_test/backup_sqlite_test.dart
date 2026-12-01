import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:controle_financeiro_android/services/backup_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory pasta;
  late Database db;
  late BackupService service;

  Future<T> transacao<T>(Future<T> Function(Transaction) acao) =>
      db.transaction(acao, exclusive: true);

  Future<void> semear() async {
    await db.insert('categoria', {'id': 10, 'nome': 'Educação', 'tipo': 'DESPESA'});
    await db.insert('cartao', {'id': 20, 'nome': 'Cartão teste',
      'instituicao': 'Banco teste', 'limite_total': 500000,
      'dia_fechamento': 10, 'dia_vencimento': 20});
    await db.insert('recorrencia', {'id': 30, 'tipo_lancamento': 'DESPESA',
      'descricao': 'Faculdade', 'valor': 31700, 'categoria_id': 10,
      'periodicidade': 'MENSAL', 'data_inicio': '2026-11-01'});
    await db.insert('fatura', {'id': 40, 'cartao_id': 20,
      'mes_referencia': '2026-11', 'data_fechamento': '2026-11-10',
      'data_vencimento': '2026-11-20', 'status': 'FECHADA'});
    await db.insert('lancamento', {'id': 50, 'tipo': 'DESPESA',
      'descricao': 'Faculdade', 'valor_previsto': 31700,
      'data_prevista': '2026-12-01', 'categoria_id': 10,
      'recorrencia_id': 30, 'origem': 'RECORRENCIA', 'status': 'EFETIVADO'});
    await db.insert('lancamento', {'id': 51, 'tipo': 'DESPESA',
      'descricao': 'Fatura teste', 'valor_previsto': 12000,
      'data_prevista': '2026-11-20', 'fatura_id': 40,
      'origem': 'FATURA', 'status': 'EFETIVADO'});
    await db.insert('movimentacao', {'id': 60, 'lancamento_id': 50,
      'valor': 31700, 'data_movimentacao': '2026-12-01', 'forma': 'PIX'});
    await db.insert('movimentacao', {'id': 61, 'lancamento_id': 51,
      'valor': 12000, 'data_movimentacao': '2026-11-20', 'forma': 'PIX'});
    await db.insert('compra_cartao', {'id': 70, 'cartao_id': 20,
      'categoria_id': 10, 'descricao': 'Livro', 'data_compra': '2026-11-01',
      'valor_total': 12000, 'quantidade_parcelas': 1});
    await db.insert('parcela_cartao', {'id': 80, 'compra_cartao_id': 70,
      'fatura_id': 40, 'numero_parcela': 1, 'valor': 12000,
      'data_prevista': '2026-11-20'});
    await db.insert('meta_reserva', {'id': 90, 'tipo': 'VALOR_FIXO',
      'valor': 10000, 'data_inicio': '2026-11-01'});
    await db.insert('reserva_movimentacao', {'id': 100, 'valor': 5000,
      'data_movimentacao': '2026-11-02'});
    await db.insert('configuracao', {'id': 110, 'chave': 'teste', 'valor': 'original'});
  }

  Future<Map<String, List<Map<String, Object?>>>> estado() async =>
      service.validarBackup(await service.exportarDados());

  Future<void> alterar() async {
    await db.update('configuracao', {'valor': 'alterado'});
    await db.insert('categoria', {'id': 999, 'nome': 'Extra', 'tipo': 'RECEITA'});
  }

  Map<String, dynamic> editarDocumento(String texto) =>
      jsonDecode(texto) as Map<String, dynamic>;

  setUp(() async {
    pasta = await Directory(await getDatabasesPath()).createTemp('teste_backup_67_4_');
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
    service = BackupService(transacao: transacao,
      pastaPreventiva: () async => Directory(p.join(pasta.path, 'preventivos')));
    await semear();
  });

  tearDown(() async {
    await db.close();
    await pasta.delete(recursive: true);
  });

  testWidgets('exporta todas as onze tabelas com dados reais do SQLite', (_) async {
    final dados = await estado();
    expect(dados.keys, unorderedEquals(BackupService.tabelas));
    for (final tabela in BackupService.tabelas) {
      expect(dados[tabela], isNotEmpty);
      expect(dados[tabela], await db.query(tabela, orderBy: 'id ASC'));
    }
    expect(await service.listarPreventivos(), isEmpty);
  });

  testWidgets('restaura todos os campos e preserva copia preventiva', (_) async {
    final backup = await service.exportarDados();
    final original = await estado();
    await alterar();
    final anterior = await estado();
    final caminho = await service.restaurarDados(backup);
    expect(await estado(), original);
    expect(service.validarBackup(await File(caminho).readAsString()), anterior);
    expect((await service.listarPreventivos()).single.path, caminho);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('recupera copia preventiva sem sobrescrever a anterior', (_) async {
    final backup = await service.exportarDados();
    final original = await estado();
    await alterar();
    final alterado = await estado();
    final caminho = await service.restaurarDados(backup);
    final segundo = await service.restaurarDados(await File(caminho).readAsString());
    expect(segundo, isNot(caminho));
    expect(await estado(), alterado);
    expect(service.validarBackup(await File(segundo).readAsString()), original);
    expect(await service.listarPreventivos(), hasLength(2));
  });

  testWidgets('arquivo invalido nao altera dados nem cria copia', (_) async {
    final anterior = await estado();
    await expectLater(service.restaurarDados('{'), throwsFormatException);
    expect(await estado(), anterior);
    expect(await service.listarPreventivos(), isEmpty);
  });

  testWidgets('violacao CHECK durante insercao executa rollback integral', (_) async {
    final doc = editarDocumento(await service.exportarDados());
    doc['tabelas']['parcela_cartao'][0]['valor'] = -1;
    final invalido = jsonEncode(doc);
    service.validarBackup(invalido);
    await alterar();
    final anterior = await estado();
    await expectLater(service.restaurarDados(invalido), throwsA(isA<DatabaseException>()));
    expect(await estado(), anterior);
    final copia = (await service.listarPreventivos()).single;
    expect(service.validarBackup(await copia.readAsString()), anterior);
    expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  testWidgets('violacao UNIQUE durante insercao executa rollback integral', (_) async {
    final doc = editarDocumento(await service.exportarDados());
    final categorias = doc['tabelas']['categoria'] as List;
    categorias.add({...categorias.first as Map<String, dynamic>, 'id': 11});
    final invalido = jsonEncode(doc);
    service.validarBackup(invalido);
    await alterar();
    final anterior = await estado();
    await expectLater(service.restaurarDados(invalido), throwsA(isA<DatabaseException>()));
    expect(await estado(), anterior);
  });

  testWidgets('falha ao salvar copia preventiva bloqueia restauracao', (_) async {
    final backup = await service.exportarDados();
    await alterar();
    final anterior = await estado();
    final bloqueio = File(p.join(pasta.path, 'bloqueio'));
    await bloqueio.writeAsString('arquivo de teste');
    final semPasta = BackupService(transacao: transacao,
      pastaPreventiva: () async => Directory(bloqueio.path));
    await expectLater(semPasta.restaurarDados(backup), throwsA(isA<FileSystemException>()));
    expect(await estado(), anterior);
    expect(await service.listarPreventivos(), isEmpty);
  });

  testWidgets('backup com chave estrangeira inexistente e rejeitado', (_) async {
    final doc = editarDocumento(await service.exportarDados());
    doc['tabelas']['parcela_cartao'][0]['fatura_id'] = 9999;
    final anterior = await estado();
    await expectLater(service.restaurarDados(jsonEncode(doc)), throwsFormatException);
    expect(await estado(), anterior);
    expect(await service.listarPreventivos(), isEmpty);
  });
}
