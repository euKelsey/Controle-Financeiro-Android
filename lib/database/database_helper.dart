
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseHelper {
  static const String nomeBanco = 'controle_financeiro.db';
  static const int versaoBanco = 1;

  static Database? _banco;

  // Serializa as operações de abertura e fechamento da conexão.
  static Future<void> _filaConexao = Future<void>.value();

  static Future<T> _serializarConexao<T>(Future<T> Function() acao) {
    final operacao = _filaConexao.then((_) => acao());
    // Uma falha não impede as próximas operações da fila.
    _filaConexao = operacao.then<void>((_) {}, onError: (Object erro, StackTrace pilha) {});
    return operacao;
  }

  // Abre o banco existente ou cria um novo.
  static Future<Database> obterBanco() => _serializarConexao(_abrirBanco);

  static Future<Database> _abrirBanco() async {
    if (_banco != null && _banco!.isOpen) {
      return _banco!;
    }

    final caminho = await obterCaminhoBanco();

    _banco = await openDatabase(
      caminho,
      version: versaoBanco,
      onConfigure: configurarConexao,
      onCreate: _criarBanco,
      onOpen: inicializarCategoriasPadrao,
    );

    return _banco!;
  }

  // Mantém a conexão aberta e usa uma transação SQLite para obter
  // uma visão consistente dos dados ou restaurá-los atomicamente.
  // O callback deve usar somente a transação recebida, sem chamar
  // obterBanco, fecharBanco ou repositories que abram outra transação.
  static Future<T> executarTransacaoBackup<T>(
    Future<T> Function(Transaction txn) operacao,
  ) => _serializarConexao(() async {
    final banco = await _abrirBanco();
    return banco.transaction(operacao, exclusive: true);
  });

  // Define o caminho do banco no Android.
  static Future<String> obterCaminhoBanco() async {
    final pastaBanco = await getDatabasesPath();
    return join(pastaBanco, nomeBanco);
  }

  // Habilita as chaves estrangeiras.
  static Future<void> configurarConexao(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON;');
  }

  // Executa o schema na primeira criação.
  static Future<void> _criarBanco(
    Database db,
    int versao,
  ) async {
    final schema = await rootBundle.loadString(
      'assets/sql/schema.sql',
    );

    // Divide o schema em comandos SQL.
    final comandos = schema.split(';');

    for (final comando in comandos) {
      final sql = comando.trim();

      if (sql.isNotEmpty) {
        await db.execute(sql);
      }
    }
  }

  // Também atende bancos V1 já existentes e ainda vazios de categorias.
  static Future<void> inicializarCategoriasPadrao(Database db) async {
    await db.transaction((txn) async {
      final existentes = await txn.query('categoria', columns: ['id'], limit: 1);
      if (existentes.isNotEmpty) return;
      const padrao = {
        'RECEITA': ['Salário', 'Renda extra', 'Outras receitas'],
        'DESPESA': ['Alimentação', 'Moradia', 'Transporte', 'Saúde',
          'Educação', 'Internet', 'Energia', 'Lazer', 'Outras despesas'],
      };
      for (final grupo in padrao.entries) {
        for (final nome in grupo.value) {
          await txn.insert('categoria', {
            'nome': nome, 'tipo': grupo.key, 'status': 'ATIVA',
          });
        }
      }
    });
  }

  // Fecha a conexão quando necessário.
  static Future<void> fecharBanco() => _serializarConexao(() async {
    if (_banco != null && _banco!.isOpen) {
      await _banco!.close();
    }

    _banco = null;
  });
}
