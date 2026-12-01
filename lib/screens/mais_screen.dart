import 'package:flutter/material.dart';
import '../repositories/categoria_repository.dart';
import '../services/categoria_service.dart';
import 'categorias_screen.dart';
import 'backup_screen.dart';
import '../services/backup_service.dart';

class MaisScreen extends StatelessWidget {
  final VoidCallback? onDadosRestaurados;
  final BackupService? backupService;

  final Future<String?> Function()? selecionarBackup;
  final Future<String?> Function(String nome, String conteudo)? salvarBackup;

  const MaisScreen({
    super.key, this.onDadosRestaurados, this.backupService,
    this.selecionarBackup, this.salvarBackup,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Mais', style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.bold,
        )),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Categorias'),
            subtitle: const Text('Gerenciar receitas e despesas'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => CategoriasScreen(
                service: CategoriaService(CategoriaRepository()),
              )),
            ),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.storage),
            title: const Text('Backup e restauração'),
            subtitle: const Text('Gerenciar cópias dos seus dados'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final restaurado = await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => BackupScreen(
                  service: backupService ?? BackupService(),
                  selecionarBackup: selecionarBackup,
                  salvarBackup: salvarBackup,
                )),
              );
              if (restaurado == true && context.mounted) {
                onDadosRestaurados?.call();
              }
            },
          ),
        ),
      ],
    );
  }
}
