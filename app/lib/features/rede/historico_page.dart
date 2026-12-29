import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';

class HistoricoPage extends StatefulWidget {
  const HistoricoPage({super.key, required this.entidade, required this.id, required this.titulo});

  final String entidade;
  final String id;
  final String titulo;

  @override
  State<HistoricoPage> createState() => _HistoricoPageState();
}

class _HistoricoPageState extends State<HistoricoPage> {
  late Future<List<Json>> _dados = _carregar();

  Future<List<Json>> _carregar() async => lista(await AppScope.read(context).api.get(
        '/historico',
        query: {'entidade': widget.entidade, 'id': widget.id},
      ));

  static const _acoes = {
    'criar': 'Cadastrou',
    'editar': 'Editou',
    'remover': 'Removeu',
    'desativar': 'Desativou',
    'conectar': 'Conectou',
    'desconectar': 'Desconectou',
    'adicionar_portas': 'Adicionou portas',
  };

  String _descricao(Json h) {
    final d = json(h['dados']);
    final acao = _acoes[h['acao']] ?? h['acao'].toString();
    if (h['acao'] == 'conectar' || h['acao'] == 'desconectar') {
      final tipo = Rotulos.tipoLigacao(d['tipo']?.toString() ?? '');
      return '$acao $tipo na porta ${d['porta'] ?? ''} com ${d['com'] ?? ''}'
          '${d['motivo'] != null ? '\nMotivo: ${d['motivo']}' : ''}';
    }
    return acao;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text('Histórico · ${widget.titulo}')),
      body: GeometricBackground(
        variant: 6,
        child: SafeArea(
          child: FutureBuilder<List<Json>>(
            future: _dados,
            builder: (context, snap) {
              Future<void> recarregar() async {
                setState(() => _dados = _carregar());
                await _dados;
              }

              if (snap.connectionState != ConnectionState.done) return const Carregando();
              if (snap.hasError) {
                return Padding(padding: const EdgeInsets.all(AppColors.gutter), child: EmptyState.erro(snap.error!, recarregar));
              }
              final itens = snap.data!;
              return ListaPadrao(
                espacoFinal: 40,
                onRefresh: recarregar,
                children: [
                  if (itens.isEmpty)
                    const EmptyState(icon: Icons.history_rounded, title: 'Sem registros', message: 'Nenhuma alteração registrada ainda.'),
                  for (final h in itens)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: GlassCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_descricao(h), style: const TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            Text(
                              [
                                h['autor_nome'] ?? 'Usuário removido',
                                if (h['autor_empresa'] != null) h['autor_empresa'],
                                Rotulos.dataHora(DateTime.parse(h['created_at'].toString()).toLocal()),
                              ].join(' · '),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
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
