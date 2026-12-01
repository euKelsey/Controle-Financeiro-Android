import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/backup_service.dart';

class BackupScreen extends StatefulWidget {
  final BackupService service;

  final Future<String?> Function()? selecionarBackup;
  final Future<String?> Function(String nome, String conteudo)? salvarBackup;

  const BackupScreen({
    super.key,
    required this.service,
    this.selecionarBackup,
    this.salvarBackup,
  });

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _ocupado = false;

  void _mensagem(String mensagem) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(mensagem)),
    );
  }

  Future<void> _executar(Future<void> Function() acao) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await acao();
    } on FormatException {
      _mensagem('Arquivo de backup inválido ou incompatível.');
    } catch (_) {
      _mensagem('Não foi possível concluir a operação.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _criar() => _executar(() async {
    final conteudo = await widget.service.exportarDados();
    widget.service.validarBackup(conteudo);
    if (!mounted) return;
    final data = DateTime.now().toIso8601String().replaceAll(':', '-');
    final nome = 'controle_financeiro_$data.json';
    final destino = widget.salvarBackup != null
        ? await widget.salvarBackup!(nome, conteudo)
        : await FilePicker.saveFile(
            fileName: nome,
            bytes: utf8.encode(conteudo),
            mimeType: 'application/json',
          );
    if (destino != null) _mensagem('Backup salvo com sucesso.');
  });

  Future<void> _confirmarRestauracao(String conteudo) async {
    final dados = widget.service.validarBackup(conteudo);
    final total = dados.values.fold<int>(0, (soma, linhas) => soma + linhas.length);
    if (!mounted) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar restauração'),
        content: Text(
          'O backup contém $total registros. Os dados atuais serão substituídos. '
          'Uma cópia preventiva será criada antes da restauração. Deseja continuar?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancelar')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Restaurar'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;
    await widget.service.restaurarDados(conteudo);
    if (!mounted) return;
    _mensagem('Dados restaurados com sucesso.');
    Navigator.of(context).pop(true);
  }

  Future<void> _importar() => _executar(() async {
    if (widget.selecionarBackup != null) {
      final conteudo = await widget.selecionarBackup!();
      if (conteudo != null && mounted) {
        await _confirmarRestauracao(conteudo);
      }
      return;
    }
    final arquivo = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (arquivo == null || !mounted) return;
    final bytes = <int>[];
    await for (final bloco in arquivo.readAsByteStream()) {
      if (bytes.length + bloco.length > BackupService.tamanhoMaximoBytes) {
        throw const FormatException('Arquivo muito grande.');
      }
      bytes.addAll(bloco);
    }
    await _confirmarRestauracao(utf8.decode(bytes));
  });

  Future<void> _recuperar() => _executar(() async {
    final arquivos = await widget.service.listarPreventivos();
    if (!mounted) return;
    if (arquivos.isEmpty) {
      _mensagem('Nenhuma cópia preventiva encontrada.');
      return;
    }
    final datas = <DateTime>[];
    for (final arquivo in arquivos) {
      datas.add(await arquivo.lastModified());
    }
    if (!mounted) return;
    final selecionado = await showDialog<File>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Cópias preventivas'),
        children: [
          for (var i = 0; i < arquivos.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, arquivos[i]),
              child: Text(datas[i].toLocal().toString().split('.').first),
            ),
        ],
      ),
    );
    if (selecionado == null || !mounted) return;
    if (await selecionado.length() > BackupService.tamanhoMaximoBytes) {
      throw const FormatException('Arquivo muito grande.');
    }
    await _confirmarRestauracao(await selecionado.readAsString());
  });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_ocupado,
      child: Scaffold(
        appBar: AppBar(title: const Text('Backup e restauração')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Card(
              child: ListTile(
                leading: Icon(Icons.storage),
                title: Text('Banco de dados local'),
                subtitle: Text('Cópias dos registros financeiros e configurações do banco.'),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _ocupado ? null : _criar,
              icon: const Icon(Icons.download),
              label: const Text('Criar backup'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _importar,
              icon: const Icon(Icons.upload),
              label: const Text('Restaurar backup'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _ocupado ? null : _recuperar,
              icon: const Icon(Icons.history),
              label: const Text('Recuperar backup preventivo'),
            ),
            const SizedBox(height: 16),
            if (_ocupado) const LinearProgressIndicator(),
            const Card(
              child: ListTile(
                leading: Icon(Icons.shield_outlined),
                title: Text('Proteção dos dados'),
                subtitle: Text(
                  'Uma cópia preventiva é criada antes de cada restauração. '
                  'Os arquivos desta versão de desenvolvimento ainda não são criptografados.',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
