import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import '../scanner/scanner_page.dart';

/// Liga uma porta a outra. O destino é escolhido lendo a etiqueta ou buscando pelo código.
class ConectarPage extends StatefulWidget {
  const ConectarPage({super.key, required this.origemElemento, required this.origemPorta});

  final Elemento origemElemento;
  final Porta origemPorta;

  @override
  State<ConectarPage> createState() => _ConectarPageState();
}

class _ConectarPageState extends State<ConectarPage> {
  Elemento? _destino;
  Porta? _portaDestino;
  late String _tipo = widget.origemPorta.lado == 'traseira' ? 'cabo' : 'patch_cord';
  final _comprimento = TextEditingController();
  final _obs = TextEditingController();
  final _busca = TextEditingController();
  List<Json> _resultados = [];
  Timer? _debounce;
  bool _salvando = false;

  @override
  void dispose() {
    _comprimento.dispose();
    _obs.dispose();
    _busca.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _escolher(String id) async {
    try {
      final e = Elemento(json(await AppScope.read(context).api.get('/elementos/$id')));
      setState(() {
        _destino = e;
        _portaDestino = null;
        _resultados = [];
        _busca.clear();
      });
    } on ApiException catch (x) {
      if (mounted) avisar(context, x.mensagem, erro: true);
    }
  }

  Future<void> _lerQr() async {
    final e = await lerElemento(context, titulo: 'Leia a etiqueta do destino');
    if (e != null && mounted) _escolher(e.id);
  }

  void _buscar(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (q.trim().length < 2) {
        setState(() => _resultados = []);
        return;
      }
      try {
        final r = json(await AppScope.read(context).api.get('/busca', query: {'q': q.trim()}));
        if (mounted) setState(() => _resultados = lista(r['elementos']));
      } catch (_) {}
    });
  }

  Future<void> _salvar() async {
    final app = AppScope.read(context);
    final u = app.usuario!;
    if (_portaDestino == null) return;
    if (u.instalador && app.osAtiva == null) {
      avisar(context, 'Escolha em Ordens a OS em que você está trabalhando.', erro: true);
      return;
    }
    final comp = double.tryParse(_comprimento.text.replaceAll(',', '.'));
    setState(() => _salvando = true);
    try {
      await app.api.post('/ligacoes', {
        'tipo': _tipo,
        'porta_a_id': widget.origemPorta.id,
        'porta_b_id': _portaDestino!.id,
        if (comp != null) 'comprimento_m': comp,
        if (_obs.text.trim().isNotEmpty) 'observacoes': _obs.text.trim(),
        if (app.osAtiva != null) 'ordem_servico_id': app.osAtiva!.id,
      });
      if (!mounted) return;
      avisar(context, u.instalador ? 'Ligação registrada. Fica pendente até a validação da equipe interna.' : 'Ligação registrada.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final o = widget.origemPorta;
    final tt = Theme.of(context).textTheme;
    final mesmoMeio = (Porta p) => p.meio == o.meio && p.id != o.id;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Nova ligação')),
      body: GeometricBackground(
        variant: 5,
        child: SafeArea(
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, 40),
            children: [
              GlassCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const IconBadge(Icons.output_rounded),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('De', style: tt.bodySmall),
                          Text('${widget.origemElemento.codigo} · ${o.nomeLongo}', style: tt.titleMedium),
                          Text(Rotulos.meio(o.meio), style: tt.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SectionLabel('Para'),
              if (_destino == null) ...[
                OutlinedButton.icon(
                  onPressed: _lerQr,
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                  label: const Text('Ler etiqueta do destino'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _busca,
                  onChanged: _buscar,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Ou busque pelo código',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
                const SizedBox(height: 8),
                for (final r in _resultados)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: IconBadge(Rotulos.iconeElemento(r['tipo'] as String? ?? 'outro'), size: 38),
                    title: Text(r['codigo'] as String? ?? ''),
                    subtitle: Text(r['nome'] as String? ?? ''),
                    onTap: () => _escolher(r['id'] as String),
                  ),
              ] else ...[
                GlassCard(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      IconBadge(Rotulos.iconeElemento(_destino!.tipo)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_destino!.codigo, style: tt.titleMedium),
                            Text(_destino!.nome, style: tt.bodySmall),
                          ],
                        ),
                      ),
                      TextButton(onPressed: () => setState(() => _destino = null), child: const Text('Trocar')),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text('Escolha a porta livre', style: tt.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in _destino!.listaPortas.where(mesmoMeio))
                      ChoiceChip(
                        label: Text(p.nomeCurto),
                        selected: _portaDestino?.id == p.id,
                        onSelected: p.emUso ? null : (_) => setState(() => _portaDestino = p),
                        selectedColor: AppColors.graphite,
                        labelStyle: TextStyle(
                          color: _portaDestino?.id == p.id
                              ? AppColors.white
                              : (p.emUso ? AppColors.graphiteFaint : AppColors.graphite),
                          fontWeight: FontWeight.w600,
                        ),
                        showCheckmark: false,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
                      ),
                  ],
                ),
                if (_destino!.listaPortas.where(mesmoMeio).isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Este elemento não tem portas do mesmo meio (cobre ou fibra).',
                      style: TextStyle(color: AppColors.danger),
                    ),
                  ),
              ],
              const SectionLabel('Detalhes'),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'patch_cord', label: Text('Patch cord')),
                  ButtonSegment(value: 'cabo', label: Text('Cabo')),
                ],
                selected: {_tipo},
                onSelectionChanged: (s) => setState(() => _tipo = s.first),
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.selected) ? AppColors.graphite : AppColors.white,
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith(
                    (s) => s.contains(WidgetState.selected) ? AppColors.white : AppColors.graphite,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _comprimento,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Comprimento (m)', hintText: 'Ex.: 2,5'),
              ),
              const SizedBox(height: 12),
              TextField(controller: _obs, decoration: const InputDecoration(labelText: 'Observação (opcional)')),
              const SizedBox(height: 12),
              if (app.osAtiva != null)
                StatusPill('Na ${app.osAtiva!.rotulo}', icon: Icons.assignment_rounded)
              else if (app.usuario!.instalador)
                const Text('Escolha uma OS na aba Ordens antes de registrar.', style: TextStyle(color: AppColors.danger)),
              const SizedBox(height: 20),
              PrimaryButton(
                label: 'Conectar',
                icon: Icons.add_link_rounded,
                loading: _salvando,
                onPressed: _portaDestino == null ? null : _salvar,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
