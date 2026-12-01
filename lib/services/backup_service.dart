import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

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

  final Future<Directory> Function() _pastaPreventiva;

  BackupService({
    TransacaoBackup? transacao,
    Future<Directory> Function()? pastaPreventiva,
  }) : _transacao = transacao ?? DatabaseHelper.executarTransacaoBackup,
       _pastaPreventiva = pastaPreventiva ?? _obterPastaPreventiva;

  static Future<Directory> _obterPastaPreventiva() async {
    return Directory(p.join(await getDatabasesPath(), 'backups_preventivos'));
  }

  // Exporta somente dados do SQLite. Preferencias externas, login
  // e arquivos do dispositivo nao fazem parte deste formato.
  Future<String> exportarDados() async {
    final documento = await _transacao(_capturarDados);
    return jsonEncode(documento);
  }

  Future<Map<String, Object?>> _capturarDados(Transaction txn) async {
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
  }

  // Persiste a copia anterior dentro da mesma transacao, antes de
  // qualquer exclusao. A pasta e privada ao aplicativo no Android.
  Future<String> _salvarPreventivo(Transaction txn) async {
    final conteudo = jsonEncode(await _capturarDados(txn));
    validarBackup(conteudo);
    final pasta = await _pastaPreventiva();
    await pasta.create(recursive: true);
    final subpasta = await pasta.createTemp('restauracao_');
    final arquivo = File(p.join(subpasta.path, 'backup.json'));
    try {
      await arquivo.writeAsString(conteudo, flush: true);
      if (await arquivo.readAsString() != conteudo) {
        throw StateError('Falha ao verificar o backup preventivo.');
      }
      return arquivo.path;
    } catch (_) {
      try {
        await subpasta.delete(recursive: true);
      } on FileSystemException {
        // Preserva a excecao original.
      }
      rethrow;
    }
  }

  // Contrato do formato 1, independente do banco em uso.
  static const _colunas = <String, Map<String, String>>{
    'categoria': {
      'id': 'int',
      'nome': 'text',
      'tipo': 'text',
      'descricao': 'text?',
      'status': 'text',
    },
    'cartao': {
      'id': 'int',
      'nome': 'text',
      'instituicao': 'text',
      'limite_total': 'int',
      'dia_fechamento': 'int',
      'dia_vencimento': 'int',
      'status': 'text',
      'observacao': 'text?',
    },
    'recorrencia': {
      'id': 'int',
      'tipo_lancamento': 'text',
      'descricao': 'text',
      'valor': 'int',
      'categoria_id': 'int',
      'periodicidade': 'text',
      'data_inicio': 'text',
      'data_fim': 'text?',
      'dia_referencia': 'int?',
      'destino_geracao': 'text',
      'cartao_id': 'int?',
      'status': 'text',
      'observacao': 'text?',
    },
    'fatura': {
      'id': 'int',
      'cartao_id': 'int',
      'mes_referencia': 'text',
      'data_fechamento': 'text',
      'data_vencimento': 'text',
      'status': 'text',
    },
    'lancamento': {
      'id': 'int',
      'tipo': 'text',
      'descricao': 'text',
      'valor_previsto': 'int',
      'data_prevista': 'text',
      'categoria_id': 'int?',
      'recorrencia_id': 'int?',
      'fatura_id': 'int?',
      'status': 'text',
      'observacao': 'text?',
      'origem': 'text',
    },
    'movimentacao': {
      'id': 'int',
      'lancamento_id': 'int',
      'valor': 'int',
      'data_movimentacao': 'text',
      'forma': 'text',
      'observacao': 'text?',
    },
    'compra_cartao': {
      'id': 'int',
      'cartao_id': 'int',
      'categoria_id': 'int',
      'recorrencia_id': 'int?',
      'descricao': 'text',
      'data_compra': 'text',
      'valor_total': 'int',
      'quantidade_parcelas': 'int',
      'primeira_parcela_controlada': 'int',
      'data_primeira_parcela_controlada': 'text?',
      'status': 'text',
      'observacao': 'text?',
    },
    'parcela_cartao': {
      'id': 'int',
      'compra_cartao_id': 'int',
      'fatura_id': 'int?',
      'numero_parcela': 'int',
      'valor': 'int',
      'data_prevista': 'text',
    },
    'meta_reserva': {
      'id': 'int',
      'tipo': 'text',
      'valor': 'int?',
      'percentual': 'int?',
      'data_inicio': 'text',
      'data_fim': 'text?',
      'status': 'text',
      'observacao': 'text?',
    },
    'reserva_movimentacao': {
      'id': 'int',
      'valor': 'int',
      'data_movimentacao': 'text',
      'observacao': 'text?',
    },
    'configuracao': {
      'id': 'int',
      'chave': 'text',
      'valor': 'text',
    },
  };

  static const _referencias = <String, Map<String, String>>{
    'recorrencia': {'categoria_id': 'categoria', 'cartao_id': 'cartao'},
    'fatura': {'cartao_id': 'cartao'},
    'lancamento': {'categoria_id': 'categoria', 'recorrencia_id': 'recorrencia', 'fatura_id': 'fatura'},
    'movimentacao': {'lancamento_id': 'lancamento'},
    'compra_cartao': {'cartao_id': 'cartao', 'categoria_id': 'categoria', 'recorrencia_id': 'recorrencia'},
    'parcela_cartao': {'compra_cartao_id': 'compra_cartao', 'fatura_id': 'fatura'},
  };

  static const int tamanhoMaximoBytes = 50 * 1024 * 1024;

  // Valida a estrutura sem acessar nem modificar o banco atual.
  Map<String, List<Map<String, Object?>>> validarBackup(String conteudo) {
    if (conteudo.length > tamanhoMaximoBytes ||
        utf8.encode(conteudo).length > tamanhoMaximoBytes) {
      throw const FormatException('Arquivo de backup muito grande.');
    }
    final Object? documento = jsonDecode(conteudo);
    if (documento is! Map<String, dynamic> ||
        documento['formato'] != formato ||
        documento['versao_formato'] is! int ||
        documento['versao_formato'] != versaoFormato ||
        documento['versao_banco'] is! int ||
        documento['versao_banco'] != DatabaseHelper.versaoBanco) {
      throw const FormatException('Formato ou versão de backup incompatível.');
    }
    final criado = documento['criado_em'];
    if (criado is! String || DateTime.tryParse(criado) == null) {
      throw const FormatException('Data de criação inválida.');
    }
    final dados = documento['tabelas'];
    if (dados is! Map<String, dynamic> ||
        dados.length != tabelas.length ||
        !dados.keys.toSet().containsAll(tabelas)) {
      throw const FormatException('Conjunto de tabelas inválido.');
    }

    final resultado = <String, List<Map<String, Object?>>>{};
    final identificadores = <String, Set<int>>{};
    for (final tabela in tabelas) {
      final linhas = dados[tabela];
      final colunas = _colunas[tabela]!;
      if (linhas is! List) {
        throw FormatException('Tabela inválida: $tabela.');
      }
      final ids = <int>{};
      final registros = <Map<String, Object?>>[];
      for (final linha in linhas) {
        if (linha is! Map<String, dynamic> ||
            linha.length != colunas.length ||
            !linha.keys.toSet().containsAll(colunas.keys)) {
          throw FormatException('Campos inválidos em $tabela.');
        }
        for (final campo in colunas.entries) {
          final Object? valor = linha[campo.key];
          final tipo = campo.value;
          final valido = valor == null
              ? tipo.endsWith('?')
              : tipo.startsWith('int')
                  ? valor is int
                  : valor is String;
          if (!valido) {
            throw FormatException('Tipo inválido em $tabela.${campo.key}.');
          }
        }
        final id = linha['id'] as int;
        if (!ids.add(id)) {
          throw FormatException('Identificador duplicado em $tabela.');
        }
        registros.add(Map<String, Object?>.unmodifiable(linha));
      }
      identificadores[tabela] = ids;
      resultado[tabela] = List.unmodifiable(registros);
    }

    for (final tabela in _referencias.entries) {
      for (final linha in resultado[tabela.key]!) {
        for (final referencia in tabela.value.entries) {
          final valor = linha[referencia.key];
          if (valor != null &&
              !identificadores[referencia.value]!.contains(valor)) {
            throw FormatException(
              'Relacionamento inválido em ${tabela.key}.${referencia.key}.',
            );
          }
        }
      }
    }
    return Map.unmodifiable(resultado);
  }

  // Substitui os registros em uma unica transacao. Qualquer excecao
  // deve sair do callback para que o SQLite execute o rollback.
  Future<String> restaurarDados(String conteudo) async {
    final dados = validarBackup(conteudo);
    return _transacao<String>((txn) async {
      final versao = Sqflite.firstIntValue(
        await txn.rawQuery('PRAGMA user_version'),
      );
      if (versao != DatabaseHelper.versaoBanco) {
        throw StateError('Versão do banco incompatível com a restauração.');
      }
      final chaves = Sqflite.firstIntValue(
        await txn.rawQuery('PRAGMA foreign_keys'),
      );
      if (chaves != 1) {
        throw StateError('As chaves estrangeiras devem estar habilitadas.');
      }
      final existentes = await txn.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
      );
      final nomes = existentes.map((linha) => linha['name']).toSet();
      if (nomes.length != tabelas.length ||
          !nomes.containsAll(tabelas)) {
        throw StateError('Estrutura do banco incompatível com a restauração.');
      }
      for (final tabela in tabelas) {
        final campos = await txn.rawQuery('PRAGMA table_info($tabela)');
        final nomesCampos = campos.map((linha) => linha['name']).toSet();
        final esperados = _colunas[tabela]!.keys;
        if (nomesCampos.length != esperados.length ||
            !nomesCampos.containsAll(esperados)) {
          throw StateError('Colunas incompatíveis em $tabela.');
        }
      }

      final caminhoPreventivo = await _salvarPreventivo(txn);

      // Filhos antes dos pais, sem desabilitar as restricoes.
      for (final tabela in tabelas.reversed) {
        await txn.delete(tabela);
      }

      // Pais antes dos filhos; nenhuma linha pode ser ignorada.
      for (final tabela in tabelas) {
        final lote = txn.batch();
        for (final linha in dados[tabela]!) {
          lote.insert(tabela, linha, conflictAlgorithm: ConflictAlgorithm.abort);
        }
        await lote.commit(noResult: true);
      }

      for (final tabela in tabelas) {
        final gravados = await txn.query(tabela, orderBy: 'id ASC');
        final esperados = dados[tabela]!.toList()
          ..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
        if (gravados.length != esperados.length) {
          throw StateError('Quantidade de registros divergente em $tabela.');
        }
        for (var i = 0; i < gravados.length; i++) {
          for (final campo in _colunas[tabela]!.keys) {
            if (gravados[i][campo] != esperados[i][campo]) {
              throw StateError('Registro divergente em $tabela.');
            }
          }
        }
      }
      final integridade = await txn.rawQuery('PRAGMA integrity_check');
      if (integridade.length != 1 ||
          integridade.single.values.single != 'ok') {
        throw StateError('Falha na integridade do banco restaurado.');
      }
      if ((await txn.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw StateError('Relacionamentos inválidos no banco restaurado.');
      }
      return caminhoPreventivo;
    });
  }

  Future<List<File>> listarPreventivos() async {
    final pasta = await _pastaPreventiva();
    if (!await pasta.exists()) return [];
    final arquivos = <File>[];
    await for (final item in pasta.list(followLinks: false)) {
      if (item is Directory && p.basename(item.path).startsWith('restauracao_')) {
        final arquivo = File(p.join(item.path, 'backup.json'));
        if (await arquivo.exists()) arquivos.add(arquivo);
      }
    }
    final datas = <String, DateTime>{};
    for (final arquivo in arquivos) {
      datas[arquivo.path] = await arquivo.lastModified();
    }
    arquivos.sort((a, b) => datas[b.path]!.compareTo(datas[a.path]!));
    return arquivos;
  }
}
