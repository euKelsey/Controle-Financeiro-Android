import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/competencia_service.dart';
import 'dashboard_screen.dart';
import '../repositories/categoria_repository.dart';
import '../services/categoria_service.dart';
import 'categorias_screen.dart';
import 'backup_screen.dart';
import '../services/backup_service.dart';

class MaisScreen extends StatelessWidget {
  final VoidCallback? onDadosRestaurados;
  final VoidCallback? onCompetenciaAlterada;
  final BackupService? backupService;

  final Future<String?> Function()? selecionarBackup;
  final Future<String?> Function(String nome, String conteudo)? salvarBackup;

  const MaisScreen({
    super.key, this.onDadosRestaurados, this.onCompetenciaAlterada, this.backupService,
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
        Card(child: ListTile(
          leading: const Icon(Icons.calendar_month_outlined),
          title: const Text('Competência financeira'),
          subtitle: Text('Início no dia ${CompetenciaService.diaInicio}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final dia = await showDialog<int>(context: context, builder: (_) {
              var selecionado = CompetenciaService.diaInicio;
              return StatefulBuilder(builder: (context, atualizar) => AlertDialog(
                title: const Text('Competência financeira'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Escolha o dia inicial do ciclo. Em meses mais curtos, será usado o último dia. Dia 1 corresponde ao mês civil.'),
                  const SizedBox(height: 16),
                  DropdownButton<int>(
                    value: selecionado,
                    isExpanded: true,
                    items: List.generate(31, (i) => DropdownMenuItem(value: i + 1, child: Text('Dia ${i + 1}'))),
                    onChanged: (valor) { if (valor != null) atualizar(() => selecionado = valor); },
                  ),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
                  FilledButton(onPressed: () => Navigator.pop(context, selecionado), child: const Text('Salvar')),
                ],
              ));
            });
            if (dia == null || dia == CompetenciaService.diaInicio || !context.mounted) return;
            try {
              await SharedPreferencesAsync().setInt(CompetenciaService.chavePreferencia, dia);
              CompetenciaService.configurar(dia);
              onCompetenciaAlterada?.call();
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Competência atualizada.')));
            } catch (_) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível salvar a configuração.')));
            }
          },
        )),
        Card(child: ListTile(
          leading: const Icon(Icons.insights_outlined),
          title: const Text('Planejamento anual'),
          subtitle: const Text('Previsão dos 12 meses'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Planejamento anual')),
            body: const DashboardScreen(iniciarAnual: true),
          ))),
        )),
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
