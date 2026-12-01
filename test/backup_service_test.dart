import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:controle_financeiro_android/services/backup_service.dart';

Map<String, dynamic> documento() => {
  'formato': BackupService.formato,
  'versao_formato': BackupService.versaoFormato,
  'versao_banco': 1,
  'criado_em': '2026-12-01T12:00:00.000Z',
  'tabelas': <String, dynamic>{
    for (final tabela in BackupService.tabelas) tabela: <dynamic>[],
  },
};

Map<String, dynamic> categoria() => {
  'id': 1,
  'nome': 'Educação',
  'tipo': 'DESPESA',
  'descricao': null,
  'status': 'ATIVA',
};

Map<String, dynamic> lancamento() => {
  'id': 2,
  'tipo': 'DESPESA',
  'descricao': 'Faculdade',
  'valor_previsto': 31700,
  'data_prevista': '2026-12-01',
  'categoria_id': 1,
  'recorrencia_id': null,
  'fatura_id': null,
  'status': 'PENDENTE',
  'observacao': null,
  'origem': 'MANUAL',
};

void main() {
  final service = BackupService();
  Map<String, dynamic> tabelas(Map<String, dynamic> doc) =>
      doc['tabelas'] as Map<String, dynamic>;

  test('aceita documento vazio com todas as onze tabelas', () {
    final dados = service.validarBackup(jsonEncode(documento()));
    expect(dados.keys, unorderedEquals(BackupService.tabelas));
    expect(dados.values.every((linhas) => linhas.isEmpty), isTrue);
  });

  test('preserva identificadores, centavos, texto e campos nulos', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria()];
    tabelas(doc)['lancamento'] = [lancamento()];
    final dados = service.validarBackup(jsonEncode(doc));
    expect(dados['categoria']!.single, categoria());
    expect(dados['lancamento']!.single, lancamento());
  });

  for (final entrada in ['', '{', 'null', '[]', '{}']) {
    test('rejeita documento inválido: "$entrada"', () {
      expect(() => service.validarBackup(entrada), throwsFormatException);
    });
  }

  for (final campo in ['formato', 'versao_formato', 'versao_banco', 'criado_em']) {
    test('rejeita metadado ausente: $campo', () {
      final doc = documento()..remove(campo);
      expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
    });
  }

  test('rejeita formato de outro aplicativo', () {
    final doc = documento()..['formato'] = 'outro_app';
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita versão futura do formato', () {
    final doc = documento()..['versao_formato'] = 999;
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita versão incompatível do banco', () {
    final doc = documento()..['versao_banco'] = 999;
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita versão representada como texto', () {
    final doc = documento()..['versao_banco'] = '1';
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita data de criação inválida', () {
    final doc = documento()..['criado_em'] = 'ontem';
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita tabela ausente', () {
    final doc = documento();
    tabelas(doc).remove('fatura');
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita tabela desconhecida', () {
    final doc = documento();
    tabelas(doc)['desconhecida'] = [];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita tabela que não é lista', () {
    final doc = documento();
    tabelas(doc)['categoria'] = {};
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita linha que não é objeto', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [42];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita campo ausente mesmo quando anulável', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria()..remove('descricao')];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita campo desconhecido', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria()..['extra'] = 1];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita campo obrigatório nulo', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria()..['nome'] = null];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita valor monetário fracionário', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria()];
    tabelas(doc)['lancamento'] = [lancamento()..['valor_previsto'] = 317.5];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita identificador duplicado', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria(), categoria()];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita referência inexistente', () {
    final doc = documento();
    tabelas(doc)['lancamento'] = [lancamento()];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('rejeita referência opcional inexistente quando preenchida', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria()];
    tabelas(doc)['lancamento'] = [lancamento()..['recorrencia_id'] = 99];
    expect(() => service.validarBackup(jsonEncode(doc)), throwsFormatException);
  });

  test('retorna registros e coleções imutáveis', () {
    final doc = documento();
    tabelas(doc)['categoria'] = [categoria()];
    final dados = service.validarBackup(jsonEncode(doc));
    expect(() => dados.clear(), throwsUnsupportedError);
    expect(() => dados['categoria']!.clear(), throwsUnsupportedError);
    expect(() => dados['categoria']!.single.clear(), throwsUnsupportedError);
  });

  test('rejeita conteúdo acima do limite de tamanho', () {
    final texto = ' ' * (BackupService.tamanhoMaximoBytes + 1);
    expect(() => service.validarBackup(texto), throwsFormatException);
  });
}
