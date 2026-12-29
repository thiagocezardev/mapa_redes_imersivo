import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import '../rede/elemento_page.dart';

class OrdemPage extends StatefulWidget {
  const OrdemPage({super.key, required this.id});

  final String id;

  @override
  State<OrdemPage> createState() => _OrdemPageState();
}

class _OrdemPageState extends State<OrdemPage> {
  late Future<Json> _dados = _carregar();
  bool _ocupado = false;

  Future<Json> _carregar() async => json(await AppScope.read(context).api.get('/ordens/${widget.id}'));

  Future<void> _recarregar() async {
    setState(() => _dados = _carregar());
    await _dados;
  }

  Future<void> _executar(Future<dynamic> Function() acao, String sucesso) async {
    setState(() => _ocupado = true);
    try {
      await acao();
      if (!mounted) return;
      avisar(context, sucesso);
      await _recarregar();
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
      if (e.conflitoVersao) _recarregar();
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _status(OrdemServico os, String status, String sucesso, {String? motivo}) {
    final api = AppScope.read(context).api;
    return _executar(
      () => api.post('/ordens/${os.id}/status', {'version': os.version, 'status': status, if (motivo != null) 'motivo': motivo}),
      sucesso,
    );
  }

  Future<void> _validar(OrdemServico os, int pendentes) async {
    final ok = await confirmar(
      context,
      titulo: 'Validar a OS ${os.numero}?',
      mensagem: 'Os $pendentes item(ns) pendentes passam a ativos na documentação da rede e a OS é concluída.',
      confirmarRotulo: 'Validar',
    );
    if (!ok || !mounted) return;
    final api = AppScope.read(context).api;
    await _executar(() => api.post('/ordens/${os.id}/validar', {'version': os.version}), 'OS validada e concluída.');
    if (mounted && AppScope.read(context).osAtiva?.id == os.id) AppScope.read(context).definirOsAtiva(null);
  }

  Future<void> _devolver(OrdemServico os) async {
    final motivo = await pedirTexto(context, titulo: 'Devolver ao instalador', rotulo: 'O que precisa ser corrigido', confirmarRotulo: 'Devolver');
    if (motivo == null || !mounted) return;
    final api = AppScope.read(context).api;
    await _executar(() => api.post('/ordens/${os.id}/devolver', {'version': os.version, 'motivo': motivo}), 'OS devolvida para correção.');
  }

  Future<void> _cancelar(OrdemServico os) async {
    final motivo = await pedirTexto(
      context,
      titulo: 'Cancelar a OS ${os.numero}?',
      rotulo: 'Motivo',
      confirmarRotulo: 'Cancelar OS',
      destrutiva: true,
    );
    if (motivo == null || !mounted) return;
    await _status(os, 'cancelada', 'OS cancelada. Itens pendentes foram desfeitos.', motivo: motivo);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final u = app.usuario!;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Ordem de serviço')),
      body: GeometricBackground(
        variant: 5,
        child: SafeArea(
          child: FutureBuilder<Json>(
            future: _dados,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done && !snap.hasData) return const Carregando();
              if (snap.hasError) {
                return Padding(padding: const EdgeInsets.all(AppColors.gutter), child: EmptyState.erro(snap.error!, _recarregar));
              }
              final j = snap.data!;
              final os = OrdemServico(j);
              final itens = json(j['itens']);
              final elementos = lista(itens['elementos']);
              final ligacoes = lista(itens['ligacoes']);
              final cabos = lista(itens['cabos']);
              final historico = lista(j['historico']);
              final pendentes = [...elementos, ...ligacoes, ...cabos].where((i) => i['situacao'] == 'pendente_validacao').length;
              final ehResponsavel = os.responsavelId == u.id;
              final tt = Theme.of(context).textTheme;

              final acoes = <Widget>[
                if (ehResponsavel && os.aberta)
                  app.osAtiva?.id == os.id
                      ? OutlinedButton.icon(
                          onPressed: () => app.definirOsAtiva(null),
                          icon: const Icon(Icons.pause_rounded),
                          label: const Text('Parar de trabalhar nesta OS'),
                        )
                      : PrimaryButton(
                          label: 'Trabalhar nesta OS',
                          icon: Icons.construction_rounded,
                          onPressed: () async {
                            app.definirOsAtiva(os);
                            if (os.status == 'aberta') {
                              await _status(os, 'em_execucao', 'OS em execução. O que você cadastrar fica ligado a ela.');
                            } else {
                              avisar(context, 'O que você cadastrar fica ligado a esta OS.');
                            }
                          },
                        ),
                if (ehResponsavel && os.status == 'em_execucao')
                  OutlinedButton.icon(
                    onPressed: _ocupado
                        ? null
                        : () async {
                            final ok = await confirmar(
                              context,
                              titulo: 'Enviar para validação?',
                              mensagem: 'A equipe interna vai conferir os $pendentes item(ns) registrados. Depois disso você não poderá mais alterá-los.',
                              confirmarRotulo: 'Enviar',
                            );
                            if (!ok) return;
                            await _status(os, 'aguardando_validacao', 'Enviada para validação.');
                            if (mounted) app.definirOsAtiva(null);
                          },
                    icon: const Icon(Icons.send_rounded),
                    label: const Text('Enviar para validação'),
                  ),
                if (u.editaRede && (os.status == 'aguardando_validacao' || os.status == 'em_execucao'))
                  PrimaryButton(
                    label: 'Validar e concluir',
                    icon: Icons.verified_rounded,
                    loading: _ocupado,
                    onPressed: () => _validar(os, pendentes),
                  ),
                if (u.editaRede && os.status == 'aguardando_validacao')
                  OutlinedButton.icon(
                    onPressed: _ocupado ? null : () => _devolver(os),
                    icon: const Icon(Icons.undo_rounded),
                    label: const Text('Devolver para correção'),
                  ),
                if (u.editaRede && !['concluida', 'cancelada'].contains(os.status))
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                    onPressed: _ocupado ? null : () => _cancelar(os),
                    child: const Text('Cancelar OS'),
                  ),
              ];

              Widget item(IconData icon, String titulo, String sub, String situacao, {VoidCallback? onTap}) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GlassCard(
                      padding: const EdgeInsets.all(14),
                      onTap: onTap,
                      child: Row(
                        children: [
                          Icon(icon, color: AppColors.graphiteSoft),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (sub.isNotEmpty) Text(sub, style: tt.bodySmall),
                              ],
                            ),
                          ),
                          StatusPill.situacao(situacao, Rotulos.situacao(situacao)),
                        ],
                      ),
                    ),
                  );

              return ListaPadrao(
                espacoFinal: 40,
                onRefresh: _recarregar,
                children: [
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('OS ${os.numero}', style: tt.bodySmall),
                        Text(os.titulo, style: tt.headlineSmall),
                        const SizedBox(height: 8),
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          StatusPill(Rotulos.status(os.status), tone: PillTone.dark),
                          if (pendentes > 0) StatusPill('$pendentes pendente(s)', tone: PillTone.warning),
                        ]),
                        if ((os.descricao ?? '').isNotEmpty) ...[const SizedBox(height: 12), Text(os.descricao!)],
                        const SizedBox(height: 12),
                        Text(
                          [
                            if (os.empresa != null) 'Empresa: ${os.empresa}',
                            if (os.responsavelNome != null) 'Responsável: ${os.responsavelNome}',
                            if (j['criado_por_nome'] != null) 'Aberta por ${j['criado_por_nome']}',
                            if (j['validado_por_nome'] != null) 'Validada por ${j['validado_por_nome']}',
                          ].join('\n'),
                          style: tt.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (acoes.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    for (final a in acoes) Padding(padding: const EdgeInsets.only(bottom: 10), child: a),
                  ],
                  if (elementos.isNotEmpty) const SectionLabel('Elementos'),
                  for (final e in elementos)
                    item(
                      Rotulos.iconeElemento(e['tipo'] as String? ?? 'outro'),
                      e['codigo'] as String? ?? '',
                      e['nome'] as String? ?? '',
                      e['situacao'] as String? ?? '',
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ElementoPage(id: e['id'] as String))),
                    ),
                  if (cabos.isNotEmpty) const SectionLabel('Cabos'),
                  for (final c in cabos)
                    item(Icons.cable_rounded, c['codigo'] as String? ?? '', Rotulos.meio(c['meio'] as String? ?? ''), c['situacao'] as String? ?? ''),
                  if (ligacoes.isNotEmpty) const SectionLabel('Ligações'),
                  for (final l in ligacoes)
                    item(
                      Icons.link_rounded,
                      '${l['ponta_a']}  ↔  ${l['ponta_b']}',
                      [Rotulos.tipoLigacao(l['tipo'] as String? ?? ''), if (numero(l['comprimento_m']) != null) Rotulos.metros(numero(l['comprimento_m']))].join(' · '),
                      l['situacao'] as String? ?? '',
                    ),
                  if (elementos.isEmpty && cabos.isEmpty && ligacoes.isEmpty) ...[
                    const SizedBox(height: 16),
                    const EmptyState(
                      icon: Icons.inventory_2_outlined,
                      title: 'Nada registrado ainda',
                      message: 'Os itens cadastrados nesta OS aparecem aqui para conferência.',
                    ),
                  ],
                  if (historico.isNotEmpty) ...[
                    const SectionLabel('Andamento'),
                    for (final h in historico)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '${Rotulos.dataHora(DateTime.parse(h['created_at'].toString()).toLocal())} · ${h['autor_nome'] ?? ''} · '
                          '${_acao(h)}',
                          style: tt.bodySmall,
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  String _acao(Json h) {
    final d = json(h['dados']);
    switch (h['acao']) {
      case 'criar':
        return 'abriu a OS';
      case 'status':
        return '${Rotulos.status(d['de']?.toString() ?? '')} → ${Rotulos.status(d['para']?.toString() ?? '')}'
            '${d['motivo'] != null ? ' (${d['motivo']})' : ''}';
      case 'validar':
        return 'validou e concluiu';
      case 'devolver':
        return 'devolveu: ${d['motivo'] ?? ''}';
      default:
        return h['acao'].toString();
    }
  }
}
