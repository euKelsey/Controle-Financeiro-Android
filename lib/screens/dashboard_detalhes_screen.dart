import 'package:flutter/material.dart';

import '../services/dashboard_service.dart';
import '../theme/app_theme.dart';

class DashboardDetalhesScreen extends StatefulWidget {
  final int ano;
  final int mes;
  final bool receita;
  final Future<List<DetalheFinanceiroMensal>> Function() consultar;

  const DashboardDetalhesScreen({
    super.key,
    required this.ano,
    required this.mes,
    required this.receita,
    required this.consultar,
  });

  @override
  State<DashboardDetalhesScreen> createState() =>
      _DashboardDetalhesScreenState();
}

class _DashboardDetalhesScreenState extends State<DashboardDetalhesScreen> {
  late Future<List<DetalheFinanceiroMensal>> _dados;

  static const _meses = [
    'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
    'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
  ];

  @override
  void initState() {
    super.initState();
    _dados = widget.consultar();
  }

  Future<void> _atualizar() async {
    setState(() => _dados = widget.consultar());
    try {
      await _dados;
    } catch (_) {
      // O FutureBuilder apresenta o erro.
    }
  }

  String _moeda(int centavos) {
    final abs = centavos.abs();
    final reais = (abs ~/ 100).toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.',
    );
    final sinal = centavos < 0 ? '-' : '';
    final fracao = (abs % 100).toString().padLeft(2, '0');
    return '$sinal' 'R\$ $reais,$fracao';
  }

  String _data(String iso) {
    final partes = iso.split('-');
    return partes.length == 3
        ? partes.reversed.join('/')
        : iso;
  }

  String _situacao(DetalheFinanceiroMensal item) {
    if (item.origem == 'RECORRENCIA' && item.status == 'PENDENTE') {
      return 'Previsto';
    }
    switch (item.status) {
      case 'EFETIVADO':
        return 'Efetivado';
      case 'PENDENTE':
        return 'Pendente';
      case 'ABERTA':
        return 'Aberta';
      case 'FECHADA':
        return 'Fechada';
      case 'PAGA':
        return 'Paga';
      default:
        return item.status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final titulo = widget.receita ? 'Receitas' : 'Despesas';
    final cor = widget.receita
        ? AppTheme.corReceita(context)
        : AppTheme.corDespesa(context);
    final tema = Theme.of(context);
    final periodo = '${_meses[widget.mes - 1]} de ${widget.ano}';
    return Scaffold(
      appBar: AppBar(
        title: Text('$titulo do mês'),
        actions: [
          IconButton(
            tooltip: 'Atualizar detalhes',
            onPressed: _atualizar,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<List<DetalheFinanceiroMensal>>(
          future: _dados,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Não foi possível carregar os detalhes.'),
                    TextButton(
                      onPressed: _atualizar,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              );
            }
            final itens = snapshot.data ?? <DetalheFinanceiroMensal>[];
            final total = itens.fold<int>(0, (soma, item) => soma + item.valor);
            return RefreshIndicator(
              onRefresh: _atualizar,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: itens.isEmpty ? 2 : itens.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(periodo),
                              const SizedBox(height: 8),
                              Text('Total de ${titulo.toLowerCase()}'),
                              const SizedBox(height: 8),
                              Text(
                                _moeda(total),
                                style: tema.textTheme.headlineMedium?.copyWith(
                                  color: cor,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text('${itens.length} lançamentos'),
                            ],
                          ),
                        ),
                      ),
                    );
                  }
                  if (itens.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('Nenhum lançamento neste período.')),
                    );
                  }
                  final item = itens[index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        leading: Icon(
                          widget.receita
                              ? Icons.south_west_rounded
                              : Icons.north_east_rounded,
                          color: cor,
                        ),
                        title: Text(item.descricao),
                        subtitle: Text([
                          if (item.categoria != null) item.categoria!,
                          _data(item.data),
                          _situacao(item),
                        ].join(' · ')),
                        trailing: Text(
                          _moeda(item.valor),
                          style: TextStyle(color: cor, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    );
  }
}
