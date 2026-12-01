import '../services/competencia_service.dart';
import 'dashboard_anual_view.dart';
import 'dashboard_detalhes_screen.dart';
import '../repositories/recorrencia_repository.dart';
import 'package:flutter/material.dart';

import '../repositories/lancamento_repository.dart';
import '../repositories/fatura_repository.dart';
import '../services/dashboard_service.dart';
import '../theme/app_theme.dart';
import '../models/lancamento_model.dart';

class DashboardScreen extends StatefulWidget {
  final int revisaoDados;
  final DashboardService? service;
  final bool iniciarAnual;
  final int? anoInicial;
  final int? mesInicial;

  const DashboardScreen({super.key, this.service, this.revisaoDados = 0,
    this.iniciarAnual = false, this.anoInicial, this.mesInicial});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revisaoDados != widget.revisaoDados) {
      if (!widget.iniciarAnual) _atualizarResumo();
    }
  }

  late final DashboardService _service;

  late Future<({int receitas, int despesas, int saldoPrevisto})> _resumo;

  // Armazena a consulta dos proximos vencimentos.
  late Future<List<LancamentoModel>> _vencimentos;
  late Future<List<FaturaResumoDashboard>> _faturas;
  late Future<List<LancamentoModel>> _lancamentosMes;

  // Periodo selecionado no Dashboard.
  late int _anoSelecionado;
  late int _mesSelecionado;

  // Nomes utilizados no seletor.
  static const List<String> _nomesMeses = [
    'Janeiro',
    'Fevereiro',
    'Março',
    'Abril',
    'Maio',
    'Junho',
    'Julho',
    'Agosto',
    'Setembro',
    'Outubro',
    'Novembro',
    'Dezembro',
  ];

  @override
  void initState() {
    super.initState();

    // Identifica a competência financeira atual.
    final hoje = CompetenciaService.atual();

    _anoSelecionado = widget.anoInicial ?? hoje.year;
    _mesSelecionado = widget.mesInicial ?? hoje.month;

    // Configura o Service principal ou o de testes.
    _service = widget.service ??
        DashboardService(
          LancamentoRepository(),
          faturaRepository: FaturaRepository(),
          recorrencias: RecorrenciaRepository(),
        );

    if (widget.iniciarAnual) return;

    // Consulta o periodo inicialmente selecionado.
    _resumo = _consultarPeriodoSelecionado();

    // Carrega os proximos vencimentos a partir de hoje.
    _vencimentos = _consultarVencimentos();
    _faturas = _consultarFaturasSelecionadas();
      _lancamentosMes = _service.listarLancamentosMes(ano: _anoSelecionado, mes: _mesSelecionado);
  }

  // Consulta os valores do periodo selecionado.
  Future<({int receitas, int despesas, int saldoPrevisto})>
  _consultarPeriodoSelecionado() {
    return _service.obterResumoMensal(
      ano: _anoSelecionado,
      mes: _mesSelecionado,
    );
  }

  Future<List<LancamentoModel>> _consultarVencimentos() =>
      _service.listarVencimentosMes(ano: _anoSelecionado, mes: _mesSelecionado);

  // Faturas acompanham o periodo selecionado no resumo.
  Future<List<FaturaResumoDashboard>> _consultarFaturasSelecionadas() {
    return _service.listarFaturasDashboard(
      ano: _anoSelecionado,
      mes: _mesSelecionado,
    );
  }

  // Navega para o mes anterior ou seguinte.
  void _mudarMes(int deslocamento) {
    final novoPeriodo = DateTime(
      _anoSelecionado,
      _mesSelecionado + deslocamento,
    );

    // Respeita o intervalo aceito pelo Repository.
    if (novoPeriodo.year < 1 || novoPeriodo.year > 9998) {
      return;
    }

    setState(() {
      _anoSelecionado = novoPeriodo.year;
      _mesSelecionado = novoPeriodo.month;

      // Recarrega os valores do novo periodo.
      _resumo = _consultarPeriodoSelecionado();
      _vencimentos = _consultarVencimentos();
      _faturas = _consultarFaturasSelecionadas();
      _lancamentosMes = _service.listarLancamentosMes(ano: _anoSelecionado, mes: _mesSelecionado);
    });
  }

  // Retorna à competência financeira atual.
  void _voltarMesAtual() {
    final hoje = CompetenciaService.atual();

    setState(() {
      _anoSelecionado = hoje.year;
      _mesSelecionado = hoje.month;

      // Atualiza o resumo e as faturas do mes atual.
      _resumo = _consultarPeriodoSelecionado();
      _vencimentos = _consultarVencimentos();
      _faturas = _consultarFaturasSelecionadas();
      _lancamentosMes = _service.listarLancamentosMes(ano: _anoSelecionado, mes: _mesSelecionado);
    });
  }

  // Atualiza o resumo e os proximos vencimentos.
  void _atualizarResumo() {
    setState(() {
      _resumo = _consultarPeriodoSelecionado();

      _vencimentos = _consultarVencimentos();
      _faturas = _consultarFaturasSelecionadas();
      _lancamentosMes = _service.listarLancamentosMes(ano: _anoSelecionado, mes: _mesSelecionado);
    });
  }

  // Atualiza os dados ao puxar a tela para baixo.
  Future<void> _atualizarPorGesto() async {
    final novaConsulta = _consultarPeriodoSelecionado();

    final novosVencimentos = _consultarVencimentos();
    final novasFaturas = _consultarFaturasSelecionadas();

    setState(() {
      _resumo = novaConsulta;
      _vencimentos = novosVencimentos;
      _faturas = novasFaturas;
      _lancamentosMes = _service.listarLancamentosMes(ano: _anoSelecionado, mes: _mesSelecionado);
    });

    try {
      // Aguarda as tres consultas terminarem.
      await Future.wait([novaConsulta, novosVencimentos, novasFaturas, _lancamentosMes]);
    } catch (erro) {
      // Cada FutureBuilder apresentara seu erro.
      debugPrint('Erro ao atualizar Dashboard: $erro');
    }
  }

  // Converte centavos para o formato monetario brasileiro.
  String _formatarMoeda(int centavos) {
    final negativo = centavos < 0;
    final valor = centavos.abs();

    final reais = (valor ~/ 100).toString();
    final centavosTexto = (valor % 100).toString().padLeft(2, '0');

    final reaisFormatados = reais.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (match) => '.',
    );

    final sinal = negativo ? '-' : '';

    return '$sinal'
        'R\$ $reaisFormatados,$centavosTexto';
  }

  @override
  Widget build(BuildContext context) {
    if (widget.iniciarAnual) {
      return DashboardAnualView(service: _service, revisaoDados: widget.revisaoDados);
    }
    final cores = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;

    // Verifica se o periodo selecionado e o atual.
    final hoje = CompetenciaService.atual();

    final periodo = CompetenciaService.intervalo(ano: _anoSelecionado, mes: _mesSelecionado);
    final fimInclusivo = DateTime.parse(periodo.fimExclusivo).subtract(const Duration(days: 1));
    String dataVisual(DateTime data) => '${data.day.toString().padLeft(2, '0')}/'
        '${data.month.toString().padLeft(2, '0')}/${data.year}';

    final ehMesAtual =
        _anoSelecionado == hoje.year && _mesSelecionado == hoje.month;

    return RefreshIndicator(
      onRefresh: _atualizarPorGesto,
      color: Theme.of(context).colorScheme.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          // Cabecalho.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'VISÃO FINANCEIRA',
                    style: textos.labelSmall?.copyWith(
                      color: cores.onSurfaceVariant,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Resumo do mês',
                    style: textos.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),

              IconButton(
                onPressed: _atualizarResumo,
                tooltip: 'Atualizar resumo financeiro',
                icon: Icon(
                  Icons.refresh_rounded,
                  color: cores.onSurfaceVariant,
                  size: 28,
                ),
              ),
            ],
          ),

          const SizedBox(height: 24),

          // Seletor de mes e ano.
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Mês anterior',
                    onPressed: () => _mudarMes(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),

                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          '${_nomesMeses[_mesSelecionado - 1]} '
                          'de $_anoSelecionado',
                          textAlign: TextAlign.center,
                          style: textos.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${dataVisual(DateTime.parse(periodo.inicio))} a ${dataVisual(fimInclusivo)}',
                          style: textos.bodySmall?.copyWith(
                            color: cores.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),

                  IconButton(
                    tooltip: 'Próximo mês',
                    onPressed: () => _mudarMes(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Exibe o retorno rapido apenas quando
          // outro mes estiver selecionado.
          if (!ehMesAtual)
            Center(
              child: TextButton.icon(
                onPressed: _voltarMesAtual,
                icon: const Icon(Icons.today_outlined, size: 20),
                label: const Text('Voltar ao mês atual'),
              ),
            ),

          // Dados reais consultados pelo DashboardService.
          FutureBuilder<({int receitas, int despesas, int saldoPrevisto})>(
            future: _resumo,
            builder: (context, snapshot) {
              // Enquanto a consulta estiver em andamento.
              if (snapshot.connectionState != ConnectionState.done) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                );
              }

              // Quando ocorrer um erro na consulta.
              if (snapshot.hasError) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: AppTheme.corAlerta(context),
                          size: 32,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Não foi possível carregar o resumo.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: _atualizarResumo,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Tentar novamente'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final resumo = snapshot.data;

              if (resumo == null) {
                return const Center(child: Text('Resumo indisponível.'));
              }

              final corSaldo = resumo.saldoPrevisto < 0
                  ? AppTheme.corDespesa(context)
                  : resumo.saldoPrevisto > 0
                      ? AppTheme.corReceita(context)
                      : cores.onSurface;

              return Column(
                children: [
                  // Cartao principal do saldo.
                  Card(
                    key: const ValueKey('resumo-saldo'),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Saldo previsto do mês',
                            style: textos.bodyMedium?.copyWith(
                              color: cores.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _formatarMoeda(resumo.saldoPrevisto),
                              style: textos.headlineLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: corSaldo,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Divider(color: Theme.of(context).dividerColor),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                Icons.calendar_month_outlined,
                                size: 18,
                                color: cores.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Resumo financeiro mensal',
                                style: textos.bodySmall?.copyWith(
                                  color: cores.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  // Receitas e despesas.
                  Row(
                    children: [
                      Expanded(
                        child: _cartaoFinanceiro(
                          context,
                          titulo: 'Receitas',
                          icone: Icons.south_west_rounded,
                          cor: AppTheme.corReceita(context),
                          valor: resumo.receitas,
                          onTap: () => _abrirDetalhes(receita: true),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _cartaoFinanceiro(
                          context,
                          titulo: 'Despesas',
                          icone: Icons.north_east_rounded,
                          cor: AppTheme.corDespesa(context),
                          valor: resumo.despesas,
                          onTap: () => _abrirDetalhes(receita: false),
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 28),

          _tituloSecao(
            context,
            titulo: 'Vencimentos do mês',
            icone: Icons.event_outlined,
          ),

          const SizedBox(height: 12),

          FutureBuilder<List<LancamentoModel>>(
            future: _vencimentos,
            builder: (context, snapshot) {
              // Enquanto consulta o SQLite.
              if (snapshot.connectionState != ConnectionState.done) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                );
              }

              // Caso ocorra algum erro.
              if (snapshot.hasError) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: AppTheme.corAlerta(context),
                          size: 30,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Não foi possível carregar os vencimentos.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: _atualizarResumo,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Tentar novamente'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final vencimentos = snapshot.data ?? [];

              // Nenhum vencimento pendente encontrado.
              if (vencimentos.isEmpty) {
                return _cartaoVazio(
                  context,
                  icone: Icons.event_available_outlined,
                  mensagem: 'Nenhum vencimento pendente neste mês.',
                );
              }

              // Apresenta os lancamentos encontrados.
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      for (var i = 0; i < vencimentos.length; i++) ...[
                        if (i > 0) ...[
                          const SizedBox(height: 14),
                          const Divider(),
                          const SizedBox(height: 14),
                        ],
                        _itemVencimento(context, vencimentos[i]),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 28),

          _tituloSecao(
            context,
            titulo: 'Faturas de cartões',
            icone: Icons.credit_card_outlined,
          ),

          const SizedBox(height: 12),

          FutureBuilder<List<FaturaResumoDashboard>>(
            future: _faturas,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                );
              }

              if (snapshot.hasError) {
                return _cartaoVazio(
                  context,
                  icone: Icons.error_outline,
                  mensagem: 'Não foi possível carregar as faturas.',
                );
              }

              final faturas = snapshot.data ?? [];
              if (faturas.isEmpty) {
                return _cartaoVazio(
                  context,
                  icone: Icons.credit_card_outlined,
                  mensagem: 'Nenhuma fatura neste período.',
                );
              }

              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      for (var i = 0; i < faturas.length; i++) ...[
                        if (i > 0) ...[
                          const SizedBox(height: 12),
                          const Divider(),
                          const SizedBox(height: 12),
                        ],
                        _itemFatura(context, faturas[i]),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 28),
          _tituloSecao(context, titulo: 'Lançamentos do mês', icone: Icons.receipt_long_outlined),
          const SizedBox(height: 12),
          FutureBuilder<List<LancamentoModel>>(
            future: _lancamentosMes,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return const Text('Não foi possível carregar os lançamentos.');
              }
              final lista = snapshot.data ?? [];
              if (lista.isEmpty) return _cartaoVazio(context,
                icone: Icons.receipt_long_outlined, mensagem: 'Nenhum lançamento neste mês.');
              return Card(child: Column(children: [
                for (final l in lista)
                  ListTile(
                    title: Text(l.descricao),
                    subtitle: Text(l.dataPrevista.split('-').reversed.join('/') +
                      (l.origem == 'RECORRENCIA' ? ' · Recorrente' : '')),
                    trailing: Text(_formatarMoeda(l.valorPrevisto),
                      style: TextStyle(color: l.tipo == 'RECEITA'
                        ? AppTheme.corReceita(context) : AppTheme.corDespesa(context))),
                  ),
              ]));
            },
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _itemFatura(
    BuildContext context,
    FaturaResumoDashboard fatura,
  ) {
    final cores = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;
    final situacao = fatura.situacaoPagamento;
    final corSituacao = situacao == 'PAGA'
        ? AppTheme.corReceita(context)
        : situacao == 'PENDENTE'
            ? AppTheme.corAlerta(context)
            : cores.onSurfaceVariant;
    final data = fatura.dataVencimento.split('-');
    final vencimento = '${data[2]}/${data[1]}/${data[0]}';

    return Row(
      children: [
        Icon(Icons.credit_card_outlined, color: cores.onSurfaceVariant),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fatura.cartaoNome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textos.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Vencimento: $vencimento',
                style: textos.bodySmall?.copyWith(
                  color: cores.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _formatarMoeda(fatura.valorTotal),
              style: textos.bodyMedium?.copyWith(
                color: cores.onSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              situacao == 'PAGA'
                  ? 'Paga'
                  : situacao == 'PENDENTE'
                      ? 'Pendente'
                      : situacao == 'ABERTA'
                          ? 'Aberta'
                          : situacao == 'CANCELADA'
                              ? 'Cancelada'
                              : 'Fechada',
              style: textos.labelSmall?.copyWith(color: corSituacao),
            ),
          ],
        ),
      ],
    );
  }

  // Exibe um lancamento pendente na lista de vencimentos.
  Widget _itemVencimento(BuildContext context, LancamentoModel lancamento) {
    final cores = Theme.of(context).colorScheme;
    final textos = Theme.of(context).textTheme;

    // Define a cor conforme o tipo do lancamento.
    final ehReceita = lancamento.tipo == 'RECEITA';

    final cor = ehReceita
        ? AppTheme.corReceita(context)
        : AppTheme.corDespesa(context);

    // Converte AAAA-MM-DD para DD/MM/AAAA.
    final partes = lancamento.dataPrevista.split('-');

    final dataFormatada = '${partes[2]}/${partes[1]}/${partes[0]}';

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: cor.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            ehReceita ? Icons.south_west_rounded : Icons.north_east_rounded,
            color: cor,
            size: 22,
          ),
        ),

        const SizedBox(width: 12),

        // Descricao e data.
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                lancamento.descricao,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: textos.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Vence em $dataFormatada',
                style: textos.bodySmall?.copyWith(
                  color: cores.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(width: 8),

        // Valor e status.
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _formatarMoeda(lancamento.valorPrevisto),
              style: textos.bodyMedium?.copyWith(
                color: cor,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              lancamento.origem == 'RECORRENCIA' ? 'Previsto' : 'Pendente',
              style: textos.labelSmall?.copyWith(
                color: AppTheme.corAlerta(context),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _abrirDetalhes({required bool receita}) async {
    final ano = _anoSelecionado;
    final mes = _mesSelecionado;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DashboardDetalhesScreen(
          ano: ano,
          mes: mes,
          receita: receita,
          consultar: () => receita
              ? _service.listarDetalhesReceitas(ano: ano, mes: mes)
              : _service.listarDetalhesDespesas(ano: ano, mes: mes),
        ),
      ),
    );
    if (mounted) {
      _atualizarResumo();
    }
  }

  Widget _cartaoFinanceiro(
    BuildContext context, {
    required String titulo,
    required IconData icone,
    required Color cor,
    required int valor,
    required VoidCallback onTap,
  }) {
    final textos = Theme.of(context).textTheme;

    return Card(
      key: ValueKey('resumo-$titulo'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: cor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icone, color: cor, size: 22),
            ),
                Icon(Icons.chevron_right_rounded, color: cor),
              ],
            ),
            const SizedBox(height: 16),
            Text(titulo, style: textos.bodyMedium),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                _formatarMoeda(valor),
                style: textos.titleLarge?.copyWith(
                  color: cor,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _tituloSecao(
    BuildContext context, {
    required String titulo,
    required IconData icone,
  }) {
    final cores = Theme.of(context).colorScheme;

    return Row(
      children: [
        Expanded(
          child: Text(
            titulo,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        Icon(icone, color: cores.onSurfaceVariant),
      ],
    );
  }

  Widget _cartaoVazio(
    BuildContext context, {
    required IconData icone,
    required String mensagem,
  }) {
    final cores = Theme.of(context).colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            Icon(icone, size: 32, color: cores.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              mensagem,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: cores.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
