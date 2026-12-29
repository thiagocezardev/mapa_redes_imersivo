import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import 'ordem_page.dart';

class OrdensPage extends StatefulWidget {
  const OrdensPage({super.key});

  @override
  State<OrdensPage> createState() => _OrdensPageState();
}

class _OrdensPageState extends State<OrdensPage> {
  String _filtro = 'abertas';
  late Future<List<OrdemServico>> _dados = _carregar();

  static const _filtros = {
    'abertas': 'aberta,em_execucao',
    'validar': 'aguardando_validacao',
    'todas': null,
  };

  Future<List<OrdemServico>> _carregar() async {
    final r = await AppScope.read(context).api.get('/ordens', query: {'status': _filtros[_filtro]});
    return lista(r).map(OrdemServico.new).toList();
  }

  Future<void> _recarregar() async {
    setState(() => _dados = _carregar());
    await _dados;
  }

  Future<void> _abrir(OrdemServico os) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => OrdemPage(id: os.id)));
    _recarregar();
  }

  Future<void> _nova() async {
    final criada = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const NovaOrdemPage()));
    if (criada == true) _recarregar();
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final u = app.usuario!;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: u.editaRede
          ? Padding(
              padding: const EdgeInsets.only(bottom: 100),
              child: FloatingActionButton.extended(
                heroTag: 'nova_os',
                backgroundColor: AppColors.graphite,
                foregroundColor: AppColors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppColors.radiusSmall)),
                onPressed: _nova,
                icon: const Icon(Icons.add_rounded, color: AppColors.accent),
                label: const Text('Nova OS'),
              ),
            )
          : null,
      body: GeometricBackground(
        variant: 1,
        child: SafeArea(
          bottom: false,
          child: FutureBuilder<List<OrdemServico>>(
            future: _dados,
            builder: (context, snap) {
              return ListaPadrao(
                onRefresh: _recarregar,
                children: [
                  const SizedBox(height: 8),
                  Text('Ordens de serviço', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 4),
                  Text(
                    u.instalador
                        ? 'Escolha a OS em que você está trabalhando. Tudo que cadastrar fica ligado a ela.'
                        : 'Acompanhe as instalações e valide o que os instaladores registraram.',
                    style: const TextStyle(color: AppColors.graphiteSoft),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final f in const {'abertas': 'Abertas', 'validar': 'Para validar', 'todas': 'Todas'}.entries)
                        ChoiceChip(
                          label: Text(f.value),
                          selected: _filtro == f.key,
                          showCheckmark: false,
                          selectedColor: AppColors.graphite,
                          backgroundColor: AppColors.white.withValues(alpha: 0.7),
                          side: BorderSide(color: _filtro == f.key ? AppColors.graphite : AppColors.graphiteFaint),
                          labelStyle: TextStyle(
                            color: _filtro == f.key ? AppColors.white : AppColors.graphite,
                            fontWeight: FontWeight.w600,
                          ),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(100)),
                          onSelected: (_) {
                            _filtro = f.key;
                            _recarregar();
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (snap.connectionState != ConnectionState.done)
                    const Carregando()
                  else if (snap.hasError)
                    EmptyState.erro(snap.error!, _recarregar)
                  else if (snap.data!.isEmpty)
                    const EmptyState(
                      icon: Icons.assignment_turned_in_outlined,
                      title: 'Nenhuma ordem aqui',
                      message: 'Quando houver ordens de serviço neste filtro, elas aparecem nesta lista.',
                    )
                  else
                    for (final os in snap.data!)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: _CartaoOs(os: os, ativa: app.osAtiva?.id == os.id, onTap: () => _abrir(os)),
                      ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CartaoOs extends StatelessWidget {
  const _CartaoOs({required this.os, required this.ativa, required this.onTap});

  final OrdemServico os;
  final bool ativa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final d = os.criadaEm ?? DateTime.now();
    final agora = os.status == 'em_execucao';
    return GlassCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 56,
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: agora ? AppColors.accent : AppColors.graphite,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                Text('${d.day}', style: const TextStyle(color: AppColors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                Text(Rotulos.mesCurto(d), style: const TextStyle(color: AppColors.white, fontSize: 11, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'OS ${os.numero} · ${os.titulo}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  [os.empresa, os.responsavelNome].whereType<String>().join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StatusPill(
                      Rotulos.status(os.status),
                      tone: os.status == 'aguardando_validacao'
                          ? PillTone.warning
                          : os.status == 'concluida'
                              ? PillTone.accent
                              : os.status == 'cancelada'
                                  ? PillTone.danger
                                  : PillTone.neutral,
                    ),
                    if (os.pendentes > 0) StatusPill('${os.pendentes} pendente(s)', icon: Icons.schedule_rounded),
                    if (ativa) const StatusPill('Trabalhando', tone: PillTone.dark, icon: Icons.construction_rounded),
                  ],
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.graphiteSoft),
        ],
      ),
    );
  }
}

class NovaOrdemPage extends StatefulWidget {
  const NovaOrdemPage({super.key});

  @override
  State<NovaOrdemPage> createState() => _NovaOrdemPageState();
}

class _NovaOrdemPageState extends State<NovaOrdemPage> {
  final _titulo = TextEditingController();
  final _descricao = TextEditingController();
  final _empresa = TextEditingController();
  String? _responsavel;
  late final Future<List<Usuario>> _usuarios = _carregarUsuarios();
  bool _salvando = false;

  Future<List<Usuario>> _carregarUsuarios() async {
    final r = await AppScope.read(context).api.get('/usuarios');
    return lista(r).map(Usuario.new).where((u) => u.ativo && u.papel != Papel.leitor).toList();
  }

  @override
  void dispose() {
    _titulo.dispose();
    _descricao.dispose();
    _empresa.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (_titulo.text.trim().isEmpty) {
      avisar(context, 'Dê um título para a OS.', erro: true);
      return;
    }
    setState(() => _salvando = true);
    try {
      await AppScope.read(context).api.post('/ordens', {
        'titulo': _titulo.text.trim(),
        if (_descricao.text.trim().isNotEmpty) 'descricao': _descricao.text.trim(),
        if (_empresa.text.trim().isNotEmpty) 'empresa_executora': _empresa.text.trim(),
        if (_responsavel != null) 'responsavel_id': _responsavel,
      });
      if (!mounted) return;
      avisar(context, 'Ordem de serviço criada.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Nova ordem de serviço')),
      body: GeometricBackground(
        variant: 2,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, 40),
            children: [
              GlassCard(
                child: Column(
                  children: [
                    TextField(controller: _titulo, decoration: const InputDecoration(labelText: 'Título', hintText: 'Novos pontos no RH')),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _descricao,
                      minLines: 3,
                      maxLines: 6,
                      decoration: const InputDecoration(labelText: 'O que deve ser feito'),
                    ),
                    const SizedBox(height: 12),
                    TextField(controller: _empresa, decoration: const InputDecoration(labelText: 'Empresa executora')),
                    const SizedBox(height: 12),
                    FutureBuilder<List<Usuario>>(
                      future: _usuarios,
                      builder: (context, snap) => DropdownButtonFormField<String>(
                        value: _responsavel,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Responsável'),
                        items: [
                          for (final u in snap.data ?? <Usuario>[])
                            DropdownMenuItem(
                              value: u.id,
                              child: Text('${u.nome}${u.empresa != null ? ' · ${u.empresa}' : ''}', overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setState(() => _responsavel = v),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              PrimaryButton(label: 'Criar OS', loading: _salvando, onPressed: _salvar),
            ],
          ),
        ),
      ),
    );
  }
}
