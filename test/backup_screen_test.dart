import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:controle_financeiro_android/screens/mais_screen.dart';
import 'package:controle_financeiro_android/screens/backup_screen.dart';
import 'package:controle_financeiro_android/services/backup_service.dart';

class BackupSimulado extends BackupService {
  int restauracoes = 0;
  bool falhar = false;
  final conteudo = jsonEncode({
    'formato': BackupService.formato,
    'versao_formato': 1,
    'versao_banco': 1,
    'criado_em': '2026-12-01T12:00:00Z',
    'tabelas': {for (final t in BackupService.tabelas) t: []},
  });

  @override
  Future<String> exportarDados() async => conteudo;

  @override
  Future<String> restaurarDados(String conteudo) async {
    validarBackup(conteudo);
    restauracoes++;
    if (falhar) throw StateError('Falha simulada');
    return 'preventivo.json';
  }
}

void main() {
  late BackupSimulado service;
  late int atualizacoes;
  setUp(() {
    service = BackupSimulado();
    atualizacoes = 0;
  });

  Future<void> abrir(WidgetTester tester, {
    Future<String?> Function()? selecionar,
    Future<String?> Function(String, String)? salvar,
  }) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: MaisScreen(
      backupService: service,
      selecionarBackup: selecionar,
      salvarBackup: salvar,
      onDadosRestaurados: () => atualizacoes++,
    ))));
    await tester.tap(find.text('Backup e restauração'));
    await tester.pumpAndSettle();
    expect(find.byType(BackupScreen), findsOneWidget);
  }

  Future<void> importar(WidgetTester tester) async {
    await tester.tap(find.text('Restaurar backup'));
    // O indicador indeterminado continua animado enquanto o dialogo aguarda.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('abre menu e exibe tres operacoes', (tester) async {
    await abrir(tester);
    expect(find.text('Criar backup'), findsOneWidget);
    expect(find.text('Restaurar backup'), findsOneWidget);
    expect(find.text('Recuperar backup preventivo'), findsOneWidget);
  });

  testWidgets('exporta conteudo e informa sucesso', (tester) async {
    String? salvo;
    await abrir(tester, salvar: (nome, conteudo) async {
      expect(nome, endsWith('.json'));
      salvo = conteudo;
      return 'arquivo.json';
    });
    await tester.tap(find.text('Criar backup'));
    await tester.pumpAndSettle();
    expect(salvo, service.conteudo);
    expect(find.text('Backup salvo com sucesso.'), findsOneWidget);
  });

  testWidgets('cancelar seletor nao restaura', (tester) async {
    await abrir(tester, selecionar: () async => null);
    await importar(tester);
    expect(find.text('Confirmar restauração'), findsNothing);
    expect(service.restauracoes, 0);
    expect(atualizacoes, 0);
  });

  testWidgets('cancelar confirmacao nao restaura', (tester) async {
    await abrir(tester, selecionar: () async => service.conteudo);
    await importar(tester);
    expect(find.text('Confirmar restauração'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(service.restauracoes, 0);
    expect(atualizacoes, 0);
    expect(find.byType(BackupScreen), findsOneWidget);
  });

  testWidgets('confirmar restaura e notifica tela anterior', (tester) async {
    await abrir(tester, selecionar: () async => service.conteudo);
    await importar(tester);
    await tester.tap(find.text('Restaurar'));
    await tester.pumpAndSettle();
    expect(service.restauracoes, 1);
    expect(atualizacoes, 1);
    expect(find.byType(BackupScreen), findsNothing);
  });

  testWidgets('arquivo invalido nao permite confirmacao', (tester) async {
    await abrir(tester, selecionar: () async => '{');
    await importar(tester);
    expect(find.text('Arquivo de backup inválido ou incompatível.'), findsOneWidget);
    expect(service.restauracoes, 0);
  });

  testWidgets('falha nao notifica restauracao nem fecha tela', (tester) async {
    service.falhar = true;
    await abrir(tester, selecionar: () async => service.conteudo);
    await importar(tester);
    await tester.tap(find.text('Restaurar'));
    await tester.pumpAndSettle();
    expect(find.text('Não foi possível concluir a operação.'), findsOneWidget);
    expect(atualizacoes, 0);
    expect(find.byType(BackupScreen), findsOneWidget);
  });

  testWidgets('bloqueia botoes enquanto seleciona arquivo', (tester) async {
    final pendente = Completer<String?>();
    await abrir(tester, selecionar: () => pendente.future);
    await tester.tap(find.text('Restaurar backup'));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Criar backup')).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Restaurar backup')).onPressed, isNull);
    pendente.complete(null);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Criar backup')).onPressed, isNotNull);
  });
}
