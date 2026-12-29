import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/ui.dart';
import 'conectar_page.dart';
import 'elemento_page.dart';
import 'rastreio_page.dart';

/// Detalhe de uma porta. Devolve true se algo mudou.
Future<bool?> mostrarPorta(BuildContext context, {required Elemento elemento, required Porta porta}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _PortaSheet(elemento: elemento, porta: porta),
  );
}

class _PortaSheet extends StatefulWidget {
  const _PortaSheet({required this.elemento, required this.porta});

  final Elemento elemento;
  final Porta porta;

  @override
  State<_PortaSheet> createState() => _PortaSheetState();
}

class _PortaSheetState extends State<_PortaSheet> {
  bool _ocupado = false;

  Porta? get _traseira {
    if (widget.porta.lado != 'frente') return null;
    for (final p in widget.elemento.listaPortas) {
      if (p.lado == 'traseira' && p.numero == widget.porta.numero) return p;
    }
    return null;
  }

  Future<void> _desconectar(LigacaoDaPorta l) async {
    final motivo = await pedirTexto(
      context,
      titulo: 'Desconectar ${Rotulos.tipoLigacao(l.tipo).toLowerCase()}?',
      rotulo: 'Motivo (fica no histórico)',
      confirmarRotulo: 'Desconectar',
      destrutiva: true,
    );
    if (motivo == null || !mounted) return;
    setState(() => _ocupado = true);
    try {
      await AppScope.read(context).api.post('/ligacoes/${l.id}/desativar', {'version': l.version, 'motivo': motivo});
      if (!mounted) return;
      avisar(context, 'Desconectado. A porta ficou livre.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  Future<void> _conectar(Porta p) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ConectarPage(origemElemento: widget.elemento, origemPorta: p)),
    );
    if (ok == true && mounted) Navigator.pop(context, true);
  }

  Widget _blocoPorta(Porta p, {required bool principal}) {
    final u = AppScope.of(context).usuario!;
    final ext = p.externa;
    final tt = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(AppColors.radiusSmall)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(p.nomeLongo, style: tt.titleMedium),
              const Spacer(),
              StatusPill(Rotulos.meio(p.meio)),
              if (p.conector != null) ...[const SizedBox(width: 6), StatusPill(p.conector!, tone: PillTone.dark)],
            ],
          ),
          if ((p.rotulo ?? '').isNotEmpty) Text(p.rotulo!, style: tt.bodySmall),
          const SizedBox(height: 10),
          if (ext == null)
            Row(
              children: [
                const Icon(Icons.radio_button_unchecked_rounded, size: 18, color: AppColors.graphiteSoft),
                const SizedBox(width: 8),
                const Expanded(child: Text('Livre', style: TextStyle(color: AppColors.graphiteSoft))),
                if (u.podeCriar)
                  TextButton.icon(
                    onPressed: _ocupado ? null : () => _conectar(p),
                    icon: const Icon(Icons.add_link_rounded),
                    label: const Text('Conectar'),
                  ),
              ],
            )
          else
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                final nav = Navigator.of(context);
                nav.pop();
                nav.push(MaterialPageRoute(builder: (_) => ElementoPage(id: ext.outroElementoId)));
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    const Icon(Icons.link_rounded, size: 18, color: AppColors.accentDark),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${Rotulos.tipoLigacao(ext.tipo)} para ${ext.outroElementoCodigo}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${ext.outroElementoNome} · ${ext.outraPortaRotulo}'
                            '${ext.comprimentoM != null ? ' · ${Rotulos.metros(ext.comprimentoM)}' : ''}',
                            style: tt.bodySmall,
                          ),
                          if (ext.situacao != 'ativo') ...[
                            const SizedBox(height: 4),
                            StatusPill.situacao(ext.situacao, Rotulos.situacao(ext.situacao)),
                          ],
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.graphiteSoft),
                  ],
                ),
              ),
            ),
          if (ext != null && u.podeCriar && (u.editaRede || ext.situacao == 'pendente_validacao'))
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                onPressed: _ocupado ? null : () => _desconectar(ext),
                icon: const Icon(Icons.link_off_rounded),
                label: const Text('Desconectar'),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.porta;
    final traseira = _traseira;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppColors.gutter, 0, AppColors.gutter, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.elemento.codigo, style: Theme.of(context).textTheme.bodySmall),
              Text(widget.elemento.nome, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 14),
              _blocoPorta(p, principal: true),
              if (traseira != null) _blocoPorta(traseira, principal: false),
              const SizedBox(height: 4),
              PrimaryButton(
                label: 'Rastrear caminho',
                icon: Icons.route_rounded,
                onPressed: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  nav.push(MaterialPageRoute(builder: (_) => RastreioPage(portaId: p.id)));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
