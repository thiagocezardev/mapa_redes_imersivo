import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import 'etiqueta_page.dart';
import 'historico_page.dart';
import 'locais_page.dart';
import 'novo_elemento_page.dart';
import 'porta_sheet.dart';

class ElementoPage extends StatefulWidget {
  const ElementoPage({super.key, required this.id, this.inicial});

  final String id;
  final Elemento? inicial;

  @override
  State<ElementoPage> createState() => _ElementoPageState();
}

class _ElementoPageState extends State<ElementoPage> {
  Elemento? _e;
  Object? _erro;
  bool _carregando = false;

  @override
  void initState() {
    super.initState();
    _e = widget.inicial;
    WidgetsBinding.instance.addPostFrameCallback((_) => _carregar());
  }

  Future<void> _carregar() async {
    setState(() => _carregando = true);
    try {
      final r = await AppScope.read(context).api.get('/elementos/${widget.id}');
      if (mounted) setState(() {
        _e = Elemento(json(r));
        _erro = null;
      });
    } catch (e) {
      if (mounted) setState(() => _erro = e);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _abrirPorta(Porta p) async {
    final mudou = await mostrarPorta(context, elemento: _e!, porta: p);
    if (mudou == true) _carregar();
  }

  Future<void> _impacto() async {
    final api = AppScope.read(context).api;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _ImpactoSheet(futuro: api.get('/elementos/${widget.id}/impacto')),
    );
  }

  Future<void> _remover() async {
    final e = _e!;
    final ok = await confirmar(
      context,
      titulo: 'Remover ${e.codigo}?',
      mensagem: 'Só é possível remover elementos sem ligações em uso. Se houver histórico, o item fica desativado.',
      confirmarRotulo: 'Remover',
      destrutiva: true,
    );
    if (!ok || !mounted) return;
    try {
      final r = json(await AppScope.read(context).api.delete('/elementos/${e.id}'));
      if (!mounted) return;
      avisar(context, r['desativado'] == true ? 'Elemento desativado. O histórico foi mantido.' : 'Elemento removido.');
      Navigator.of(context).pop(true);
    } on ApiException catch (x) {
      if (mounted) avisar(context, x.mensagem, erro: true);
    }
  }

  Future<void> _adicionarDentro() async {
    final e = _e!;
    final novo = await Navigator.of(context).push<Elemento>(MaterialPageRoute(
      builder: (_) => NovoElementoPage(localId: e.localId, localNome: e.localCaminho, pai: e),
    ));
    if (novo != null && mounted) {
      _carregar();
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => ElementoPage(id: novo.id, inicial: novo)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = AppScope.of(context).usuario!;
    final e = _e;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(e?.codigo ?? 'Elemento'),
        actions: [
          if (e != null && u.podeCriar)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (v) {
                if (v == 'remover') _remover();
                if (v == 'dentro') _adicionarDentro();
              },
              itemBuilder: (_) => [
                if (e.tipo == 'rack' || e.tipo == 'caixa_emenda')
                  const PopupMenuItem(value: 'dentro', child: Text('Instalar item dentro')),
                const PopupMenuItem(value: 'remover', child: Text('Remover', style: TextStyle(color: AppColors.danger))),
              ],
            ),
        ],
      ),
      body: GeometricBackground(
        variant: 2,
        child: SafeArea(
          child: e == null
              ? (_erro != null
                  ? Padding(padding: const EdgeInsets.all(AppColors.gutter), child: EmptyState.erro(_erro!, _carregar))
                  : const Carregando())
              : ListaPadrao(
                  espacoFinal: 40,
                  onRefresh: _carregar,
                  children: [
                    if (_carregando) const LinearProgressIndicator(minHeight: 2),
                    _Cabecalho(e),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _Acao(
                            icon: Icons.qr_code_2_rounded,
                            label: 'Etiqueta',
                            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EtiquetaPage(elemento: e))),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: _Acao(icon: Icons.warning_amber_rounded, label: 'Impacto', onTap: _impacto)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _Acao(
                            icon: Icons.history_rounded,
                            label: 'Histórico',
                            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => HistoricoPage(entidade: 'elemento', id: e.id, titulo: e.codigo),
                            )),
                          ),
                        ),
                      ],
                    ),
                    if (e.filhos.isNotEmpty) ...[
                      SectionLabel(e.tipo == 'rack' ? 'Instalado no rack' : 'Itens internos'),
                      for (final f in e.filhos)
                        Padding(padding: const EdgeInsets.only(bottom: 12), child: CartaoElemento(f, onVoltar: _carregar)),
                    ],
                    if (e.listaPortas.isNotEmpty) ...[
                      SectionLabel(
                        'Portas',
                        trailing: Text(
                          '${e.listaPortas.where((p) => p.emUso).length} em uso',
                          style: const TextStyle(color: AppColors.graphiteSoft, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      _GradePortas(portas: e.listaPortas, onTap: _abrirPorta),
                      const SizedBox(height: 10),
                      const _Legenda(),
                    ] else if (e.tipo != 'rack') ...[
                      const SizedBox(height: 20),
                      const EmptyState(
                        icon: Icons.cable_rounded,
                        title: 'Sem portas cadastradas',
                        message: 'Cadastre as portas para registrar as ligações deste elemento.',
                      ),
                    ],
                    if ((e.observacoes ?? '').isNotEmpty) ...[
                      const SectionLabel('Observações'),
                      GlassCard(child: Text(e.observacoes!)),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}

class _Cabecalho extends StatelessWidget {
  const _Cabecalho(this.e);

  final Elemento e;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(Rotulos.iconeElemento(e.tipo), size: 52, dark: true),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.nome, style: tt.headlineSmall),
                    Text(Rotulos.tipoElemento(e.tipo), style: tt.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.place_outlined, size: 16, color: AppColors.graphiteSoft),
              const SizedBox(width: 6),
              Expanded(child: Text(e.localCaminho, style: tt.bodySmall)),
            ],
          ),
          if (e.pai != null) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: AppColors.graphiteSoft),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Dentro de ${e.pai!['codigo']}${e.posicaoU != null ? ' · U${e.posicaoU}' : ''}',
                    style: tt.bodySmall,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              StatusPill.situacao(e.situacao, Rotulos.situacao(e.situacao)),
              if (e.ordemServicoNumero != null) StatusPill('OS ${e.ordemServicoNumero}', icon: Icons.assignment_rounded),
              if ((e.fabricante ?? '').isNotEmpty) StatusPill([e.fabricante, e.modelo].whereType<String>().join(' ')),
            ],
          ),
        ],
      ),
    );
  }
}

class _Acao extends StatelessWidget {
  const _Acao({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(vertical: 14),
      onTap: onTap,
      child: Column(
        children: [
          Icon(icon, color: AppColors.accentDark),
          const SizedBox(height: 6),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }
}

/// Portas em grade. Em painéis e DIOs mostra só a frente (a traseira aparece ao abrir a porta).
class _GradePortas extends StatelessWidget {
  const _GradePortas({required this.portas, required this.onTap});

  final List<Porta> portas;
  final ValueChanged<Porta> onTap;

  @override
  Widget build(BuildContext context) {
    final temFrente = portas.any((p) => p.lado == 'frente');
    final visiveis = portas.where((p) => temFrente ? p.lado != 'traseira' : true).toList();
    final traseiras = {for (final p in portas.where((p) => p.lado == 'traseira')) p.numero: p};

    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final p in visiveis) _ChipPorta(porta: p, traseira: traseiras[p.numero], onTap: () => onTap(p)),
        ],
      ),
    );
  }
}

class _ChipPorta extends StatelessWidget {
  const _ChipPorta({required this.porta, this.traseira, required this.onTap});

  final Porta porta;
  final Porta? traseira;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ext = porta.externa;
    final pendente = ext != null && ext.situacao != 'ativo';
    final usada = ext != null;
    // Em painéis, mostra um ponto verde se a traseira tem cabo.
    final traseiraUsada = traseira?.emUso ?? false;

    final fundo = pendente
        ? const Color(0xFFFBF0DC)
        : usada
            ? AppColors.graphite
            : AppColors.white.withValues(alpha: 0.8);
    final cor = usada && !pendente ? AppColors.white : AppColors.graphite;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: fundo,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: pendente ? AppColors.warning : AppColors.graphiteFaint),
        ),
        child: Stack(
          children: [
            Center(
              child: Text('${porta.numero}', style: TextStyle(color: cor, fontWeight: FontWeight.w700)),
            ),
            if (porta.meio != 'cobre')
              Positioned(
                left: 5,
                top: 4,
                child: Icon(Icons.flare_rounded, size: 10, color: usada && !pendente ? AppColors.accent : AppColors.accentDark),
              ),
            if (traseiraUsada)
              Positioned(
                right: 5,
                bottom: 5,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Legenda extends StatelessWidget {
  const _Legenda();

  @override
  Widget build(BuildContext context) {
    Widget item(Color fundo, String t, {Color? borda}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: fundo,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: borda ?? AppColors.graphiteFaint),
              ),
            ),
            const SizedBox(width: 6),
            Text(t, style: const TextStyle(fontSize: 12, color: AppColors.graphiteSoft)),
          ],
        );
    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        item(AppColors.white, 'Livre'),
        item(AppColors.graphite, 'Em uso'),
        item(const Color(0xFFFBF0DC), 'Pendente', borda: AppColors.warning),
        item(AppColors.accent, 'Cabo na traseira', borda: AppColors.accent),
      ],
    );
  }
}

class _ImpactoSheet extends StatelessWidget {
  const _ImpactoSheet({required this.futuro});

  final Future<dynamic> futuro;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (ctx, scroll) => FutureBuilder<dynamic>(
        future: futuro,
        builder: (ctx, snap) {
          if (snap.connectionState != ConnectionState.done) return const Carregando();
          if (snap.hasError) {
            return Padding(padding: const EdgeInsets.all(AppColors.gutter), child: Text(snap.error.toString()));
          }
          final r = json(snap.data);
          final caminhos = lista(r['caminhos']);
          String ponta(Json p) {
            final e = json(p['elemento']);
            final lado = p['lado'] == 'unico' ? 'porta' : p['lado'];
            return '${e['codigo']} · $lado ${p['numero']}';
          }

          return ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(AppColors.gutter, 0, AppColors.gutter, 32),
            children: [
              Text('Impacto de uma mudança', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                caminhos.isEmpty
                    ? 'Nenhum caminho passa por este elemento. Pode mexer sem afetar ninguém.'
                    : '${caminhos.length} caminho(s) passam por aqui. Se você desligar ou trocar este elemento, estas pontas perdem conexão:',
                style: const TextStyle(color: AppColors.graphiteSoft),
              ),
              const SizedBox(height: 14),
              for (final c in caminhos)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(AppColors.radiusSmall),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.link_rounded, color: AppColors.accentDark),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(ponta(json(c['de'])), style: const TextStyle(fontWeight: FontWeight.w600)),
                              Text('↕ ${ponta(json(c['para']))}', style: const TextStyle(color: AppColors.graphiteSoft)),
                            ],
                          ),
                        ),
                        StatusPill(Rotulos.meio(c['meio'] as String? ?? 'cobre')),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
