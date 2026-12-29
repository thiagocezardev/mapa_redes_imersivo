import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import 'elemento_page.dart';

/// Caminho físico ponta a ponta, com comprimento e orçamento de perda.
class RastreioPage extends StatefulWidget {
  const RastreioPage({super.key, required this.portaId});

  final String portaId;

  @override
  State<RastreioPage> createState() => _RastreioPageState();
}

class _RastreioPageState extends State<RastreioPage> {
  int? _onda;
  late Future<Json> _dados = _carregar();

  Future<Json> _carregar() async => json(await AppScope.read(context).api.get(
        '/portas/${widget.portaId}/rastreio',
        query: {'onda': _onda?.toString()},
      ));

  void _mudarOnda(int o) => setState(() {
        _onda = o;
        _dados = _carregar();
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Caminho físico')),
      body: GeometricBackground(
        variant: 4,
        child: SafeArea(
          child: FutureBuilder<Json>(
            future: _dados,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const Carregando();
              if (snap.hasError) {
                return Padding(
                  padding: const EdgeInsets.all(AppColors.gutter),
                  child: EmptyState.erro(snap.error!, () => setState(() => _dados = _carregar())),
                );
              }
              final r = snap.data!;
              final portas = lista(r['portas']);
              final segs = lista(r['segmentos']);
              final orc = json(r['orcamento']);
              return ListaPadrao(
                espacoFinal: 40,
                onRefresh: () async {
                  setState(() => _dados = _carregar());
                  await _dados;
                },
                children: [
                  _Resumo(orc: orc, saltos: segs.length, onda: _onda, mudarOnda: _mudarOnda),
                  const SectionLabel('Percurso'),
                  if (segs.isEmpty)
                    const EmptyState(
                      icon: Icons.link_off_rounded,
                      title: 'Porta sem ligações',
                      message: 'Nada está conectado nesta porta.',
                    ),
                  for (var i = 0; i < portas.length; i++) ...[
                    _No(porta: portas[i], inicial: portas[i]['id'] == r['porta_inicial_id']),
                    if (i < segs.length) _Trecho(seg: segs[i], fibra: orc['meio'] != 'cobre'),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Resumo extends StatelessWidget {
  const _Resumo({required this.orc, required this.saltos, required this.onda, required this.mudarOnda});

  final Json orc;
  final int saltos;
  final int? onda;
  final ValueChanged<int> mudarOnda;

  @override
  Widget build(BuildContext context) {
    final meio = orc['meio'] as String? ?? 'cobre';
    final fibra = meio != 'cobre';
    final ondaAtual = inteiro(orc['comprimentoOndaNm']);
    final ondas = meio == 'fibra_mm' ? [850, 1300] : [1310, 1550];
    final avisos = (orc['avisos'] as List? ?? []).cast<String>();
    final tt = Theme.of(context).textTheme;

    Widget valor(String rotulo, String v) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rotulo, style: tt.bodySmall),
              const SizedBox(height: 2),
              Text(v, style: tt.titleLarge),
            ],
          ),
        );

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(Rotulos.meio(meio), tone: PillTone.dark),
              const SizedBox(width: 6),
              StatusPill('$saltos trecho(s)'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              valor('Comprimento', Rotulos.metros(numero(orc['comprimentoTotalM']))),
              if (fibra) valor('Perda estimada', Rotulos.db(numero(orc['perdaTotalDb']))),
            ],
          ),
          if (fibra) ...[
            const SizedBox(height: 10),
            Text(
              '${orc['conectores']} conector(es) · ${orc['fusoes']} fusão(ões) · valores máximos de referência TIA-568; '
              'trechos com perda medida usam a medição.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final o in ondas)
                  ChoiceChip(
                    label: Text('$o nm'),
                    selected: ondaAtual == o,
                    onSelected: (_) => mudarOnda(o),
                    showCheckmark: false,
                    selectedColor: AppColors.graphite,
                    labelStyle: TextStyle(
                      color: ondaAtual == o ? AppColors.white : AppColors.graphite,
                      fontWeight: FontWeight.w600,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
                  ),
              ],
            ),
          ],
          for (final a in avisos) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.info_outline_rounded, size: 18, color: AppColors.warning),
                const SizedBox(width: 8),
                Expanded(child: Text(a, style: const TextStyle(fontSize: 13))),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _No extends StatelessWidget {
  const _No({required this.porta, required this.inicial});

  final Json porta;
  final bool inicial;

  @override
  Widget build(BuildContext context) {
    final e = json(porta['elemento']);
    final lado = porta['lado'] == 'unico' ? 'Porta' : (porta['lado'] == 'frente' ? 'Frente' : 'Traseira');
    return GlassCard(
      padding: const EdgeInsets.all(14),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ElementoPage(id: e['id'] as String))),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: inicial ? AppColors.accent : AppColors.graphite,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 12),
          Icon(Rotulos.iconeElemento(e['tipo'] as String? ?? 'outro'), size: 20, color: AppColors.graphiteSoft),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e['codigo'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('${e['nome']} · $lado ${porta['numero']}', style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
          if (inicial) const StatusPill('Você está aqui', tone: PillTone.accent),
        ],
      ),
    );
  }
}

class _Trecho extends StatelessWidget {
  const _Trecho({required this.seg, required this.fibra});

  final Json seg;
  final bool fibra;

  @override
  Widget build(BuildContext context) {
    final tipo = seg['tipo'] as String? ?? 'cabo';
    final interno = tipo == 'passagem_interna' || tipo == 'fusao';
    final cabo = seg['cabo'] == null ? null : json(seg['cabo']);
    final partes = <String>[
      Rotulos.tipoLigacao(tipo),
      if (!interno) Rotulos.metros(numero(seg['comprimento_m'])),
      if (cabo != null) '${cabo['codigo']}${cabo['fibra'] != null ? ' fibra ${cabo['fibra']}' : ''}',
      if (fibra && seg['perdaUsadaDb'] != null)
        '${Rotulos.db(numero(seg['perdaUsadaDb']))}${seg['origem'] == 'medida' ? ' medida' : ''}',
    ];
    final situacao = seg['situacao'] as String? ?? 'ativo';
    return Padding(
      padding: const EdgeInsets.only(left: 20),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Container(
              width: interno ? 2 : 4,
              margin: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(
                color: situacao == 'ativo' ? (interno ? AppColors.graphiteFaint : AppColors.accent) : AppColors.warning,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: interno ? 6 : 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        partes.join(' · '),
                        style: TextStyle(
                          color: interno ? AppColors.graphiteSoft : AppColors.graphite,
                          fontSize: interno ? 12 : 14,
                          fontWeight: interno ? FontWeight.w500 : FontWeight.w600,
                        ),
                      ),
                    ),
                    if (situacao != 'ativo') StatusPill.situacao(situacao, Rotulos.situacao(situacao)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
