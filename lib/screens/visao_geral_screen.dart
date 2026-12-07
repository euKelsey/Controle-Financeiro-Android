import 'package:flutter/material.dart';
import '../services/competencia_service.dart';
import '../services/dashboard_service.dart';
import '../repositories/lancamento_repository.dart';
import '../repositories/fatura_repository.dart';
import '../repositories/recorrencia_repository.dart';
import '../theme/app_theme.dart';
import 'dashboard_screen.dart';

typedef _Resumo = ({int receitas, int despesas, int saldoPrevisto});
typedef _Totais = ({int receitasRecebidas, int receitasPendentes, int despesasPagas, int despesasPendentes});
typedef _Painel = ({_Resumo resumo, _Totais totais, List<DetalheFinanceiroMensal> vencimentos});

class VisaoGeralScreen extends StatefulWidget {
  final int revisaoDados;
  final LancamentoRepository? repository;
  final DashboardService? service;
  const VisaoGeralScreen({super.key, required this.revisaoDados, this.repository, this.service});
  @override
  State<VisaoGeralScreen> createState() => _VisaoGeralScreenState();
}

class _VisaoGeralScreenState extends State<VisaoGeralScreen> {
  late final _repo = widget.repository ?? LancamentoRepository();
  late final _service = widget.service ?? DashboardService(_repo,
    faturaRepository: FaturaRepository(), recorrencias: RecorrenciaRepository());
  late Future<_Painel> _consulta;
  @override
  void initState() { super.initState(); _consulta = _carregar(); }
  @override
  void didUpdateWidget(covariant VisaoGeralScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revisaoDados != widget.revisaoDados) _consulta = _carregar();
  }
  Future<_Painel> _carregar() async {
    final p = CompetenciaService.atual();
    final resumo = await _service.obterResumoMensal(ano: p.ano, mes: p.mes);
    final totais = await _repo.obterTotaisPainel(ano: p.ano, mes: p.mes);
    final vencimentos = await _service.listarDetalhesDespesas(ano: p.ano, mes: p.mes);
    return (resumo: resumo, totais: totais, vencimentos: vencimentos.where((l) => !['EFETIVADO', 'PAGA', 'CANCELADO', 'CANCELADA'].contains(l.status)).take(3).toList());
  }
  Future<void> _atualizar() async {
    final consulta = _carregar();
    setState(() {
      _consulta = consulta;
    });
    try { await consulta; } catch (_) { /* Exibido pelo FutureBuilder. */ }
  }
  String _moeda(int valor) {
    final v = valor.abs();
    final reais = (v ~/ 100).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
    return '${valor < 0 ? '-' : ''}R\$ $reais,${(v % 100).toString().padLeft(2, '0')}';
  }
  String _data(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  Future<void> _abrir({bool anual = false}) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => Scaffold(
      appBar: AppBar(title: Text(anual ? 'Planejamento anual' : 'Detalhamento mensal')),
      body: DashboardScreen(service: _service, iniciarAnual: anual),
    )));
    if (mounted) await _atualizar();
  }
  Widget _valor(String titulo, int valor, Color cor) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [Text(titulo), const SizedBox(height: 4),
      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
        child: Text(_moeda(valor), style: TextStyle(color: cor, fontSize: 20, fontWeight: FontWeight.bold)))],
  );
  @override
  Widget build(BuildContext context) {
    final p = CompetenciaService.atual();
    final periodo = CompetenciaService.intervalo(ano: p.ano, mes: p.mes);
    final cores = Theme.of(context).colorScheme;
    final receita = AppTheme.corReceita(context);
    final despesa = AppTheme.corDespesa(context);
    return RefreshIndicator(onRefresh: _atualizar, child: ListView(
      physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: Text('Visão geral', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold))),
          IconButton(onPressed: _atualizar, tooltip: 'Atualizar visão geral', icon: const Icon(Icons.refresh)),
        ]),
        Text('${_data(DateTime.parse(periodo.inicio))} a ${_data(DateTime.parse(periodo.fimExclusivo).subtract(const Duration(days: 1)))}'),
        const SizedBox(height: 12),
        FutureBuilder<_Painel>(future: _consulta, builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError || snapshot.data == null) return Column(children: [
            const Text('Não foi possível carregar a visão geral.'),
            TextButton(onPressed: _atualizar, child: const Text('Tentar novamente')),
          ]);
          final dados = snapshot.data!;
          final r = dados.resumo;
          final t = dados.totais;
          final saldoRealizado = t.receitasRecebidas - t.despesasPagas;
          final proporcao = r.receitas > 0 ? r.despesas / r.receitas : null;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Card(color: cores.primaryContainer, child: Padding(padding: const EdgeInsets.all(20), child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Saldo previsto do período'),
                FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
                  child: Text(_moeda(r.saldoPrevisto), style: Theme.of(context).textTheme.headlineLarge?.copyWith(fontWeight: FontWeight.bold, color: cores.onPrimaryContainer))),
                const Divider(),
                _valor('Saldo realizado na competência', saldoRealizado, saldoRealizado < 0 ? despesa : receita),
              ],
            ))),
            const SizedBox(height: 8),
            Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
              Row(children: [
                Expanded(child: _valor('Receitas previstas', r.receitas, receita)),
                const SizedBox(width: 12),
                Expanded(child: _valor('Despesas previstas', r.despesas, despesa)),
              ]),
              const Divider(),
              Row(children: [
                Expanded(child: _valor('Recebido', t.receitasRecebidas, receita)),
                const SizedBox(width: 12),
                Expanded(child: _valor('Pago', t.despesasPagas, despesa)),
              ]),
              const Divider(),
              Row(children: [
                Expanded(child: _valor('A receber', t.receitasPendentes, receita)),
                const SizedBox(width: 12),
                Expanded(child: _valor('A pagar', t.despesasPendentes, despesa)),
              ]),
            ]))),
            const SizedBox(height: 8),
            Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Comprometimento da renda prevista'),
              if (proporcao == null) const Text('Sem receitas previstas para calcular o indicador.') else ...[
                Text('${(proporcao * 100).toStringAsFixed(1).replaceAll('.', ',')}%', style: Theme.of(context).textTheme.headlineSmall),
                LinearProgressIndicator(value: proporcao.clamp(0.0, 1.0).toDouble(), color: proporcao > 1 ? despesa : receita),
              ],
            ]))),
            const SizedBox(height: 16),
            Text('Vencimentos pendentes do período', style: Theme.of(context).textTheme.titleMedium),
            if (dados.vencimentos.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Nenhuma despesa pendente.')),
            for (final l in dados.vencimentos) Card(child: ListTile(
              title: Text(l.descricao), subtitle: Text(_data(DateTime.parse(l.data))),
              trailing: Text(_moeda(l.valor), style: TextStyle(color: despesa)),
            )),
          ]);
        }),
        const SizedBox(height: 12),
        Card(child: ListTile(leading: const Icon(Icons.calendar_month_outlined), title: const Text('Detalhamento mensal'), trailing: const Icon(Icons.chevron_right), onTap: () => _abrir())),
        Card(child: ListTile(leading: const Icon(Icons.insights_outlined), title: const Text('Planejamento anual'), subtitle: const Text('Previsão dos 12 meses'), trailing: const Icon(Icons.chevron_right), onTap: () => _abrir(anual: true))),
      ],
    ));
  }
}
