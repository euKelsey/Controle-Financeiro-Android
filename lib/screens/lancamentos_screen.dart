import '../services/competencia_service.dart';
import '../repositories/recorrencia_repository.dart';
import 'package:flutter/material.dart';

import '../models/lancamento_model.dart';
import '../repositories/lancamento_repository.dart';
import '../services/lancamento_service.dart';
import '../services/movimentacao_service.dart';
import '../theme/app_theme.dart';
import 'lancamento_form_screen.dart';

class LancamentosScreen extends StatefulWidget {
  final int revisaoDados;
  final LancamentoService? service;
  final MovimentacaoService? movimentacaoService;
  final VoidCallback? onDadosAlterados;

  const LancamentosScreen({super.key, this.service, this.movimentacaoService, this.onDadosAlterados, this.revisaoDados = 0});

  @override
  State<LancamentosScreen> createState() => _LancamentosScreenState();
}

class _LancamentosScreenState extends State<LancamentosScreen> {
  @override
  void didUpdateWidget(covariant LancamentosScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revisaoDados != widget.revisaoDados) {
      _atualizar();
    }
  }

  late final LancamentoService _service;
  late final MovimentacaoService _movimentacaoService;
  final Set<int> _processando = {};
  final ScrollController _rolagem = ScrollController();

  @override
  void dispose() {
    _rolagem.dispose();
    super.dispose();
  }
  late Future<({int receitasRecebidas, int receitasPendentes,
      int despesasPagas, int despesasPendentes})> _totais;
  late Future<List<LancamentoModel>> _lancamentos;
  late int _ano;
  late int _mes;
  String? _tipo;
  String? _status;
  int _limite = 100;

  static const _meses = [
    'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
    'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
  ];

  @override
  void initState() {
    super.initState();
    final hoje = CompetenciaService.atual();
    _ano = hoje.ano;
    _mes = hoje.mes;
    _service = widget.service ?? LancamentoService(LancamentoRepository(), recorrencias: RecorrenciaRepository());
    _movimentacaoService = widget.movimentacaoService ?? _service.criarServicoMovimentacao();
    _recarregarSemSetState();
  }

  void _recarregarSemSetState() {
    final ano = _ano;
    final mes = _mes;
    _lancamentos = _service.listarPorPeriodo(
      ano: _ano,
      mes: _mes,
      tipo: _tipo,
      status: _status,
      limite: _limite,
    );
    // Aguarda a geração de recorrências da listagem antes de consultar os totais.
    _totais = _lancamentos.then((_) =>
        _service.obterTotaisSituacao(ano: ano, mes: mes));
  }

  void _atualizar() {
    setState(_recarregarSemSetState);
  }

  Future<void> _atualizarPorGesto() async {
    setState(_recarregarSemSetState);
    try {
      await Future.wait([_lancamentos, _totais]);
    } catch (_) {
      // O FutureBuilder exibe o estado de erro.
    }
  }

  void _alterarMes(int deslocamento) {
    final proximo = DateTime(_ano, _mes + deslocamento);
    if (proximo.year < 1 || proximo.year > 9998) return;
    setState(() {
      _ano = proximo.year;
      _mes = proximo.month;
      _limite = 100;
      _recarregarSemSetState();
    });
  }

  String _moeda(int centavos) {
    final abs = centavos.abs();
    final inteiros = (abs ~/ 100).toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return '${centavos < 0 ? '-' : ''}R\$ $inteiros,${(abs % 100).toString().padLeft(2, '0')}';
  }

  String _data(String iso) {
    final partes = iso.split('-');
    return partes.length == 3
        ? '${partes[2]}/${partes[1]}/${partes[0]}'
        : iso;
  }

  String _situacao(String status) {
    switch (status) {
      case 'PENDENTE':
        return 'Pendente';
      case 'EFETIVADO':
        return 'Pago';
      case 'CANCELADO':
        return 'Cancelado';
      default:
        return status;
    }
  }

  Future<void> _abrirFormulario([LancamentoModel? lancamento]) async {
    final alterado = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => LancamentoFormScreen(
          service: _service,
          lancamento: lancamento,
        ),
      ),
    );
    if (alterado == true && mounted) _atualizar();
  }

  Future<void> _cancelarLancamento(LancamentoModel lancamento) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar lançamento?'),
        content: Text(
          'O lançamento "${lancamento.descricao}" será marcado como cancelado. '
          'O histórico será preservado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Voltar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Confirmar cancelamento'),
          ),
        ],
      ),
    );
    if (confirmado != true || !mounted) return;
    try {
      await _service.cancelarLancamento(lancamento.id!, registroDireto: true);
      if (mounted) _atualizar();
    } catch (erro) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível cancelar: $erro')),
        );
      }
    }
  }

  Future<void> _encerrar(LancamentoModel lancamento) async {
    final confirmar = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Encerrar recorrência?'),
      content: const Text('Este mês e os seguintes serão cancelados. Os meses anteriores serão preservados.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Encerrar')),
      ],
    ));
    if (confirmar != true || !mounted) return;
    try {
      await _service.encerrarRecorrencia(lancamento.id!);
      if (mounted) _atualizar();
    } catch (erro) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível encerrar: $erro')));
    }
  }

  Future<void> _alternarEfetivacao(LancamentoModel lancamento) async {
    final id = lancamento.id;
    if (id == null || lancamento.origem == 'FATURA' ||
        lancamento.status == 'CANCELADO' || _processando.contains(id)) {
      return;
    }
    setState(() => _processando.add(id));
    try {
      final receita = lancamento.tipo == 'RECEITA';
      final reverter = lancamento.status == 'EFETIVADO';
      final confirmado = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(reverter
              ? (receita ? 'Desfazer recebimento?' : 'Desfazer pagamento?')
              : (receita ? 'Confirmar recebimento?' : 'Confirmar pagamento?')),
          content: Text(reverter
              ? 'A movimentação registrada será removida e o lançamento voltará a ficar pendente. O lançamento original será preservado.'
              : 'Confirma ${receita ? 'o recebimento' : 'o pagamento'} de "${lancamento.descricao}" no valor de ${_moeda(lancamento.valorPrevisto)}?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Voltar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: Text(reverter ? 'Confirmar reversão'
                  : (receita ? 'Confirmar recebimento' : 'Confirmar pagamento'))),
          ],
        ),
      );
      if (confirmado != true || !mounted) return;
      if (reverter) {
        await _movimentacaoService.reverterEfetivacao(id);
      } else {
        await _movimentacaoService.efetivarRapidamente(id);
      }
      if (mounted) {
        _atualizar();
        widget.onDadosAlterados?.call();
      }
    } catch (erro) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível alterar a situação: $erro')),
        );
        _atualizar();
      }
    } finally {
      if (mounted) setState(() => _processando.remove(id));
    }
  }

  Widget _indicador(String titulo, int valor, Color cor) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(_moeda(valor), style: TextStyle(color: cor, fontWeight: FontWeight.bold)),
        ],
      ),
    ),
  );

  Widget _resumoSituacao() => FutureBuilder<({int receitasRecebidas,
      int receitasPendentes, int despesasPagas, int despesasPendentes})>(
    future: _totais,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done && !snapshot.hasData) {
        return const LinearProgressIndicator();
      }
      if (snapshot.hasError || !snapshot.hasData) {
        return const Text('Não foi possível carregar os totais.');
      }
      final totais = snapshot.data!;
      final receita = AppTheme.corReceita(context);
      final despesa = AppTheme.corDespesa(context);
      return Card(
        key: const ValueKey('resumo-situacao'),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Resumo da competência', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
              Row(children: [
                _indicador('Receitas recebidas', totais.receitasRecebidas, receita),
                _indicador('Receitas pendentes', totais.receitasPendentes, receita),
              ]),
              Row(children: [
                _indicador('Despesas pagas', totais.despesasPagas, despesa),
                _indicador('Despesas pendentes', totais.despesasPendentes, despesa),
              ]),
            ],
          ),
        ),
      );
    },
  );

  Widget _linha(LancamentoModel lancamento) {
    final cores = Theme.of(context).colorScheme;
    final receita = lancamento.tipo == 'RECEITA';
    final cor = receita
        ? AppTheme.corReceita(context)
        : AppTheme.corDespesa(context);
    final corSituacao = lancamento.status == 'EFETIVADO'
        ? AppTheme.corReceita(context)
        : lancamento.status == 'PENDENTE' ? AppTheme.corAlerta(context) : cores.onSurfaceVariant;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(
              receita ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
              color: cor,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lancamento.descricao,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _data(lancamento.dataPrevista),
                    style: TextStyle(color: cores.onSurfaceVariant),
                  ),
                  if (lancamento.origem == 'RECORRENCIA')
                    const Text('Recorrente · mensal'),
                  if (lancamento.origem == 'FATURA')
                    Text(
                      'Fatura de cartão',
                      style: TextStyle(color: cores.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                  _moeda(lancamento.valorPrevisto),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: cor,
                    decoration: lancamento.status == 'CANCELADO'
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: corSituacao.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(_situacao(lancamento.status),
                    style: TextStyle(color: corSituacao, fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ],
              ),
            ),
            if (lancamento.origem != 'FATURA' &&
                (lancamento.status == 'PENDENTE' || (lancamento.origem == 'MANUAL' && lancamento.status == 'EFETIVADO'))) ...[
              const SizedBox(width: 4),
              PopupMenuButton<String>(
                tooltip: 'Ações de ${lancamento.descricao}',
                onSelected: (acao) {
                  if (acao == 'editar') {
                    _abrirFormulario(lancamento);
                  } else if (acao == 'encerrar') {
                    _encerrar(lancamento);
                  } else if (acao == 'cancelar') {
                    _cancelarLancamento(lancamento);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'editar', child: Text('Editar')),
                  const PopupMenuItem(value: 'cancelar', child: Text('Cancelar')),
                  if (lancamento.origem == 'RECORRENCIA')
                    const PopupMenuItem(value: 'encerrar', child: Text('Encerrar recorrência')),
                ],
                icon: const Icon(Icons.more_vert),
              ),
            ],
            if (lancamento.origem != 'FATURA' &&
                lancamento.status != 'CANCELADO' && lancamento.id != null) ...[
              const SizedBox(width: 2),
              Tooltip(
                message: lancamento.status == 'EFETIVADO'
                    ? (receita ? 'Desfazer recebimento' : 'Desfazer pagamento')
                    : (receita ? 'Marcar como recebido' : 'Marcar como pago'),
                child: Checkbox(
                  key: ValueKey('efetivacao-${lancamento.id}'),
                  value: lancamento.status == 'EFETIVADO',
                  shape: const CircleBorder(),
                  activeColor: AppTheme.corReceita(context),
                  onChanged: _processando.contains(lancamento.id)
                      ? null : (_) => _alternarEfetivacao(lancamento),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cores = Theme.of(context).colorScheme;
    final hoje = CompetenciaService.atual();
    final mesAtual = hoje.ano == _ano && hoje.mes == _mes;

    return RefreshIndicator(
      onRefresh: _atualizarPorGesto,
      child: ListView(
        controller: _rolagem,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Lançamentos',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(
                onPressed: () => _abrirFormulario(),
                tooltip: 'Novo lançamento',
                icon: const Icon(Icons.add_circle_outline),
              ),
              IconButton(
                onPressed: _atualizar,
                tooltip: 'Atualizar lançamentos',
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Card(
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Mês anterior',
                  onPressed: () => _alterarMes(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${_meses[_mes - 1]} de $_ano',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Próximo mês',
                  onPressed: () => _alterarMes(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          if (!mesAtual)
            Center(
              child: TextButton.icon(
                onPressed: () {
                  setState(() {
                    _ano = hoje.ano;
                    _mes = hoje.mes;
                    _limite = 100;
                    _recarregarSemSetState();
                  });
                },
                icon: const Icon(Icons.today_outlined),
                label: const Text('Voltar ao mês atual'),
              ),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _tipo ?? 'TODOS',
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: const [
              DropdownMenuItem(value: 'TODOS', child: Text('Todos')),
              DropdownMenuItem(value: 'RECEITA', child: Text('Receitas')),
              DropdownMenuItem(value: 'DESPESA', child: Text('Despesas')),
            ],
            onChanged: (valor) {
              setState(() {
                _tipo = valor == 'TODOS' ? null : valor;
                _limite = 100;
                _recarregarSemSetState();
              });
            },
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final filtro in const [
                  (valor: 'TODOS', titulo: 'Todos'),
                  (valor: 'PENDENTE', titulo: 'Pendentes'),
                  (valor: 'EFETIVADO', titulo: 'Pagos'),
                  (valor: 'CANCELADO', titulo: 'Cancelados'),
                ])
                  ChoiceChip(
                    key: ValueKey('filtro-status-${filtro.valor}'),
                    label: Text(filtro.titulo),
                    selected: (_status ?? 'TODOS') == filtro.valor,
                    onSelected: (selecionado) {
                      if (!selecionado) return;
                      setState(() {
                        _status = filtro.valor == 'TODOS' ? null : filtro.valor;
                        _limite = 100;
                        _recarregarSemSetState();
                      });
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _resumoSituacao(),
          const SizedBox(height: 12),
          FutureBuilder<List<LancamentoModel>>(
            key: ValueKey('lista-$_ano-$_mes-$_tipo-$_status'),
            future: _lancamentos,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done && !snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return Column(
                  children: [
                    const Text('Não foi possível carregar os lançamentos.'),
                    TextButton(
                      onPressed: _atualizar,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                );
              }
              final lista = snapshot.data ?? [];
              if (lista.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(
                    child: Text(
                      'Nenhum lançamento neste período.',
                      style: TextStyle(color: cores.onSurfaceVariant),
                    ),
                  ),
                );
              }
              return Column(
                children: [
                  for (final lancamento in lista) ...[
                    KeyedSubtree(key: ValueKey(lancamento.id), child: _linha(lancamento)),
                    const SizedBox(height: 8),
                  ],
                  if (lista.length == _limite && _limite < 500)
                    TextButton(
                      onPressed: () {
                        setState(() {
                          _limite = (_limite + 100).clamp(1, 500);
                          _recarregarSemSetState();
                        });
                      },
                      child: const Text('Carregar mais lançamentos'),
                    ),
                  if (lista.length == 500)
                    Text(
                      'Exibindo até 500 lançamentos. Use os filtros para refinar.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cores.onSurfaceVariant),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
