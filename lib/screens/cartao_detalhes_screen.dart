import 'package:flutter/material.dart';

import '../models/cartao_model.dart';
import '../models/compra_cartao_model.dart';
import '../repositories/fatura_repository.dart';
import '../services/compra_cartao_service.dart';
import '../services/cartao_service.dart';
import '../services/fatura_service.dart';
import '../theme/app_theme.dart';
import 'compra_cartao_form_screen.dart';

typedef _DadosCartao = ({
  List<({CompraCartaoModel compra, bool editavel})> compras,
  List<FaturaResumoDashboard> faturas,
  LimiteCartao limites,
});

class CartaoDetalhesScreen extends StatefulWidget {
  final CartaoModel cartao;
  final CartaoService cartaoService;
  final CompraCartaoService compraService;
  final FaturaService faturaService;
  final int anoInicial;
  final int mesInicial;

  const CartaoDetalhesScreen({
    super.key,
    required this.cartao,
    required this.cartaoService,
    required this.compraService,
    required this.faturaService,
    required this.anoInicial,
    required this.mesInicial,
  });

  @override
  State<CartaoDetalhesScreen> createState() => _CartaoDetalhesScreenState();
}

class _CartaoDetalhesScreenState extends State<CartaoDetalhesScreen> {
  late Future<_DadosCartao> _dados;
  bool _ocupado = false;
  bool _historicoCompleto = false;
  late int _ano;
  late int _mes;

  static const _meses = [
    'Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho',
    'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro',
  ];

  @override
  void initState() {
    super.initState();
    _ano = widget.anoInicial;
    _mes = widget.mesInicial;
    _dados = _consultar();
  }

  Future<_DadosCartao> _consultar() async {
    final id = widget.cartao.id!;
    final ano = _historicoCompleto ? null : _ano;
    final mes = _historicoCompleto ? null : _mes;
    final compras = await widget.compraService.listarComprasPorCartao(
      cartaoId: id, ano: ano, mes: mes,
    );
    final faturas = await widget.faturaService.listarResumoPorCartao(
      cartaoId: id, ano: ano, mes: mes,
    );
    return (
      compras: [
        for (final compra in compras)
          (compra: compra, editavel: await widget.compraService.podeAlterarCompra(compra.id!)),
      ],
      faturas: faturas,
      limites: await widget.cartaoService.obterLimites(id),
    );
  }

  Future<void> _atualizar() async {
    setState(() => _dados = _consultar());
    try {
      await _dados;
    } catch (_) {
      // O FutureBuilder apresenta o erro.
    }
  }

  void _mudarMes(int deslocamento) {
    final novo = DateTime(_ano, _mes + deslocamento);
    if (novo.year < 1 || novo.year > 9999) return;
    setState(() {
      _ano = novo.year;
      _mes = novo.month;
      _dados = _consultar();
    });
  }

  void _voltarMesAtual() {
    final hoje = DateTime.now();
    setState(() {
      _ano = hoje.year;
      _mes = hoje.month;
      _historicoCompleto = false;
      _dados = _consultar();
    });
  }

  Widget _filtroPeriodo() {
    final hoje = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Por mês')),
            ButtonSegment(value: true, label: Text('Histórico completo')),
          ],
          selected: {_historicoCompleto},
          onSelectionChanged: _ocupado ? null : (valores) {
            setState(() {
              _historicoCompleto = valores.first;
              _dados = _consultar();
            });
          },
        ),
        if (!_historicoCompleto) ...[
          const SizedBox(height: 12),
          Card(
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Mês anterior',
                  onPressed: _ocupado ? null : () => _mudarMes(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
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
                  onPressed: _ocupado ? null : () => _mudarMes(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
          if (_ano != hoje.year || _mes != hoje.month)
            TextButton.icon(
              onPressed: _ocupado ? null : _voltarMesAtual,
              icon: const Icon(Icons.today_outlined),
              label: const Text('Voltar ao mês atual'),
            ),
          const SizedBox(height: 4),
          const Text('Compras pela competência da fatura', textAlign: TextAlign.center),
        ],
      ],
    );
  }

  String _moeda(int valor) {
    final inteiro = (valor.abs() ~/ 100).toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.',
    );
    final sinal = valor < 0 ? '-' : '';
    final centavos = (valor.abs() % 100).toString().padLeft(2, '0');
    return '$sinal' 'R\$ $inteiro,$centavos';
  }

  String _data(String iso) => iso.split('-').reversed.join('/');

  String _situacao(String status) {
    switch (status) {
      case 'ABERTA': return 'Aberta';
      case 'PENDENTE': return 'Pendente';
      case 'PAGA': return 'Paga';
      case 'CANCELADA': return 'Cancelada';
      default: return 'Fechada';
    }
  }

  Future<void> _acao(CompraCartaoModel compra, String acao) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      if (acao == 'editar') {
        await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => CompraCartaoFormScreen(
            service: widget.compraService, compra: compra,
          ),
        ));
      } else {
        final confirmar = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Cancelar compra?'),
            content: const Text('A compra será retirada do total da fatura, preservando o histórico.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmar cancelamento')),
            ],
          ),
        );
        if (confirmar == true && mounted) {
          await widget.compraService.cancelarCompra(compra.id!);
        }
      }
    } catch (erro) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível alterar a compra: $erro')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _dados = _consultar();
        });
      }
    }
  }

  Widget _resumoCartao(LimiteCartao limites) {
    final cartao = widget.cartao;
    final tema = Theme.of(context);
    final proporcao = limites.total > 0
        ? (limites.utilizado / limites.total).clamp(0.0, 1.0).toDouble()
        : (limites.utilizado > 0 ? 1.0 : 0.0);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.credit_card_outlined),
              const SizedBox(width: 12),
              Expanded(child: Text(cartao.instituicao, style: tema.textTheme.titleMedium)),
              Text(cartao.status == 'ATIVO' ? 'Ativo' : 'Inativo',
                style: TextStyle(color: cartao.status == 'ATIVO'
                    ? AppTheme.corReceita(context) : tema.colorScheme.onSurfaceVariant)),
            ]),
            const SizedBox(height: 16),
            const Text('Limite disponível'),
            Text(
              _moeda(limites.disponivel),
              key: const ValueKey('limite-disponivel'),
              style: tema.textTheme.headlineMedium?.copyWith(
                color: limites.disponivel < 0
                    ? AppTheme.corDespesa(context) : AppTheme.corReceita(context),
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: proporcao,
                minHeight: 10,
                color: AppTheme.corDespesa(context),
                backgroundColor: tema.colorScheme.surfaceContainerHighest,
                semanticsLabel: 'Utilização do limite',
                semanticsValue: '${(proporcao * 100).round()}%',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Limite utilizado'),
                    Text(_moeda(limites.utilizado),
                      key: const ValueKey('limite-utilizado'),
                      style: tema.textTheme.titleMedium?.copyWith(
                        color: AppTheme.corDespesa(context),
                      ),
                    ),
                  ],
                )),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('Limite total'),
                    Text(_moeda(limites.total),
                      key: const ValueKey('limite-total'),
                      style: tema.textTheme.titleMedium),
                  ],
                )),
              ],
            ),
            if (limites.disponivel < 0) ...[
              const SizedBox(height: 8),
              Text('Limite excedido', style: TextStyle(color: AppTheme.corDespesa(context))),
            ],
            const SizedBox(height: 8),
            Text('Limites consideram todas as faturas não pagas.',
              style: tema.textTheme.bodySmall),
            const Divider(),
            Row(children: [
              Expanded(child: Text('Fechamento: dia ${cartao.diaFechamento}')),
              Expanded(child: Text('Vencimento: dia ${cartao.diaVencimento}')),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _linhaFatura(FaturaResumoDashboard fatura) => Card(
    child: ListTile(
      title: Text('Fatura ${fatura.mesReferencia.split('-').reversed.join('/')}'),
      subtitle: Text('Vencimento: ${_data(fatura.dataVencimento)} · ${_situacao(fatura.situacaoPagamento)}'),
      trailing: Text(_moeda(fatura.valorTotal),
        style: TextStyle(color: AppTheme.corDespesa(context), fontWeight: FontWeight.bold)),
    ),
  );

  Widget _linhaCompra(CompraCartaoModel compra, bool editavel) {
    final ativa = compra.status == 'ATIVA';
    return Card(
      child: ListTile(
        leading: Icon(Icons.shopping_cart_outlined, color: AppTheme.corDespesa(context)),
        title: Text(compra.descricao),
        subtitle: Text('${_data(compra.dataCompra)} · ${ativa ? 'Ativa' : 'Cancelada'}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(_moeda(compra.valorTotal), style: TextStyle(
            color: ativa ? AppTheme.corDespesa(context) : Theme.of(context).colorScheme.onSurfaceVariant,
            decoration: ativa ? null : TextDecoration.lineThrough,
          )),
          if (editavel && ativa)
            PopupMenuButton<String>(
              enabled: !_ocupado,
              tooltip: 'Ações da compra ${compra.descricao}',
              onSelected: (acao) => _acao(compra, acao),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'editar', child: Text('Editar compra')),
                PopupMenuItem(value: 'cancelar', child: Text('Cancelar compra')),
              ],
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.cartao.nome),
      actions: [
        IconButton(onPressed: _ocupado ? null : _atualizar,
          tooltip: 'Atualizar cartão', icon: const Icon(Icons.refresh_rounded)),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder<_DadosCartao>(
        future: _dados,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('Não foi possível carregar os detalhes do cartão.'),
              TextButton(onPressed: _atualizar, child: const Text('Tentar novamente')),
            ]));
          }
          final dados = snapshot.data!;
          return RefreshIndicator(
            onRefresh: _atualizar,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: dados.compras.length + 2,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _resumoCartao(dados.limites),
                    const SizedBox(height: 16),
                    _filtroPeriodo(),
                    const SizedBox(height: 20),
                    Text('Faturas', style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    if (dados.faturas.isEmpty) const Text('Nenhuma fatura neste período.'),
                    for (final fatura in dados.faturas)
                      Padding(padding: const EdgeInsets.only(bottom: 8), child: _linhaFatura(fatura)),
                    const SizedBox(height: 20),
                  ]);
                }
                if (index == 1) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Compras do cartão', style: Theme.of(context).textTheme.titleLarge),
                      if (dados.compras.isEmpty) const Text('Nenhuma compra neste período.'),
                    ]),
                  );
                }
                final item = dados.compras[index - 2];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _linhaCompra(item.compra, item.editavel),
                );
              },
            ),
          );
        },
      ),
    ),
  );
}
