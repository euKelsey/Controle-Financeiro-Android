import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../database/database_helper.dart';

typedef TransacaoBackup = Future<T> Function<T>(
  Future<T> Function(Transaction txn) operacao,
);

class BackupService {
  static const String formato = 'controle_financeiro_android';
  static const int versaoFormato = 1;

  // Ordem de dependencias: pais antes dos filhos na restauracao.
  static const List<String> tabelas = [
    'categoria',
    'cartao',
    'recorrencia',
    'fatura',
    'lancamento',
    'movimentacao',
    'compra_cartao',
    'parcela_cartao',
    'meta_reserva',
    'reserva_movimentacao',
    'configuracao',
  ];

  final TransacaoBackup _transacao;

  BackupService({TransacaoBackup? transacao})
      : _transacao = transacao ?? DatabaseHelper.executarTransacaoBackup;

  // Exporta somente dados do SQLite. Preferencias externas, login
  // e arquivos do dispositivo nao fazem parte deste formato.
  Future<String> exportarDados() async {
    final documento = await _transacao((txn) async {
      final resultado = <String, List<Map<String, Object?>>>{};
      final versao = Sqflite.firstIntValue(
        await txn.rawQuery('PRAGMA user_version'),
      );
      if (versao != DatabaseHelper.versaoBanco) {
        throw StateError('Versao do banco incompatível com o backup.');
      }

      final existentes = await txn.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
      );
      final nomes = existentes.map((linha) => linha['name']).toSet();
      if (nomes.length != tabelas.length ||
          !nomes.containsAll(tabelas)) {
        throw StateError('Estrutura do banco incompatível com o backup.');
      }

      final integridade = await txn.rawQuery('PRAGMA integrity_check');
      if (integridade.length != 1 ||
          integridade.single.values.single != 'ok') {
        throw StateError('Falha na integridade do banco.');
      }
      if ((await txn.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw StateError('Relacionamentos inválidos no banco.');
      }

      for (final tabela in tabelas) {
        resultado[tabela] = await txn.query(tabela, orderBy: 'id ASC');
      }
      return <String, Object?>{
        'formato': formato,
        'versao_formato': versaoFormato,
        'versao_banco': versao,
        'criado_em': DateTime.now().toUtc().toIso8601String(),
        'tabelas': resultado,
      };
    });
    // Serializacao fora da transacao para reduzir o tempo de bloqueio.
    return jsonEncode(documento);
  }
}
