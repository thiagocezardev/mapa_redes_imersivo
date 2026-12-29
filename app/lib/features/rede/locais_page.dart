import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import 'elemento_page.dart';
import 'novo_elemento_page.dart';

/// Navegação pela hierarquia de locais (prédio → andar → sala) e pelos elementos de cada local.
class LocaisPage extends StatefulWidget {
  const LocaisPage({super.key, this.local, this.caminho = const []});

  final Local? local;
  final List<Local> caminho;

  @override
  State<LocaisPage> createState() => _LocaisPageState();
}

class _LocaisPageState extends State<LocaisPage> {
  late Future<(List<Local>, List<ElementoResumo>)> _dados = _carregar();

  Future<(List<Local>, List<ElementoResumo>)> _carregar() async {
    final api = AppScope.read(context).api;
    final todos = lista(await api.get('/locais')).map(Local.new).toList();
    final filhos = todos.where((l) => l.parentId == widget.local?.id).toList();
    var elementos = <ElementoResumo>[];
    if (widget.local != null) {
      elementos = lista(await api.get('/elementos', query: {'local_id': widget.local!.id, 'parent_id': 'raiz'}))
          .map(ElementoResumo.new)
          .toList();
    }
    return (filhos, elementos);
  }

  Future<void> _recarregar() async {
    setState(() => _dados = _carregar());
    await _dados;
  }

  Future<void> _adicionar() async {
    final u = AppScope.read(context).usuario!;
    final escolha = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppColors.gutter, 0, AppColors.gutter, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Adicionar', style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 12),
              if (u.editaRede)
                ListTile(
                  leading: const IconBadge(Icons.add_home_work_rounded),
                  title: Text(widget.local == null ? 'Prédio ou área' : 'Local dentro de ${widget.local!.nome}'),
                  subtitle: const Text('Andar, sala, área externa'),
                  onTap: () => Navigator.pop(ctx, 'local'),
                ),
              if (widget.local != null)
                ListTile(
                  leading: const IconBadge(Icons.dns_rounded),
                  title: const Text('Elemento de rede'),
                  subtitle: const Text('Rack, painel, DIO, switch, tomada...'),
                  onTap: () => Navigator.pop(ctx, 'elemento'),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || escolha == null) return;
    if (escolha == 'local') {
      final criado = await showDialog<bool>(context: context, builder: (_) => _NovoLocalDialog(pai: widget.local));
      if (criado == true) _recarregar();
    } else {
      final e = await Navigator.of(context).push<Elemento>(
        MaterialPageRoute(builder: (_) => NovoElementoPage(localId: widget.local!.id, localNome: widget.local!.nome)),
      );
      if (e != null && mounted) {
        _recarregar();
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => ElementoPage(id: e.id, inicial: e)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = AppScope.of(context).usuario;
    final raiz = widget.local == null;
    final podeAdicionar = u != null && (u.editaRede || (u.podeCriar && !raiz));
    final corpo = FutureBuilder<(List<Local>, List<ElementoResumo>)>(
      future: _dados,
      builder: (context, snap) {
        final itens = <Widget>[
          if (raiz) ...[
            const SizedBox(height: 8),
            Text('Rede', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            Text(
              u == null ? '' : 'Olá, ${u.nome.split(' ').first}. Escolha um prédio ou leia uma etiqueta.',
              style: const TextStyle(color: AppColors.graphiteSoft),
            ),
          ] else
            Text(
              [...widget.caminho.map((l) => l.nome), widget.local!.nome].join(' / '),
              style: const TextStyle(color: AppColors.graphiteSoft),
            ),
        ];
        if (snap.connectionState != ConnectionState.done) {
          itens.add(const Carregando());
        } else if (snap.hasError) {
          itens.addAll([const SizedBox(height: 16), EmptyState.erro(snap.error!, _recarregar)]);
        } else {
          final (locais, elementos) = snap.data!;
          if (locais.isEmpty && elementos.isEmpty) {
            itens.addAll([
              const SizedBox(height: 16),
              EmptyState(
                icon: raiz ? Icons.apartment_rounded : Icons.inventory_2_outlined,
                title: raiz ? 'Nenhum prédio cadastrado' : 'Nada cadastrado aqui',
                message: podeAdicionar ? 'Toque em Adicionar para começar.' : 'A equipe interna ainda não cadastrou este local.',
                actionLabel: podeAdicionar ? 'Adicionar' : null,
                onAction: podeAdicionar ? _adicionar : null,
              ),
            ]);
          }
          if (locais.isNotEmpty) {
            itens.add(SectionLabel(raiz ? 'Prédios e áreas' : 'Locais'));
            for (final l in locais) {
              itens.add(Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: GlassCard(
                  padding: const EdgeInsets.all(16),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => LocaisPage(
                      local: l,
                      caminho: [...widget.caminho, if (widget.local != null) widget.local!],
                    ),
                  )),
                  child: Row(
                    children: [
                      IconBadge(Rotulos.iconeLocal(l.tipo)),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.nome, style: Theme.of(context).textTheme.titleMedium),
                            Text('${Rotulos.tipoLocal(l.tipo)} · ${l.codigo}', style: Theme.of(context).textTheme.bodySmall),
                          ],
                        ),
                      ),
                      if (l.elementos > 0) StatusPill('${l.elementos}', icon: Icons.dns_rounded),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.graphiteSoft),
                    ],
                  ),
                ),
              ));
            }
          }
          if (elementos.isNotEmpty) {
            itens.add(const SectionLabel('Elementos'));
            for (final e in elementos) {
              itens.add(Padding(padding: const EdgeInsets.only(bottom: 12), child: CartaoElemento(e)));
            }
          }
        }
        return ListaPadrao(onRefresh: _recarregar, children: itens);
      },
    );

    Widget? adicionar(double margem) => podeAdicionar
        ? Padding(
            padding: EdgeInsets.only(bottom: margem),
            child: FloatingActionButton.extended(
              heroTag: 'adicionar_${widget.local?.id ?? 'raiz'}',
              backgroundColor: AppColors.graphite,
              foregroundColor: AppColors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppColors.radiusSmall)),
              onPressed: _adicionar,
              icon: const Icon(Icons.add_rounded, color: AppColors.accent),
              label: const Text('Adicionar'),
            ),
          )
        : null;

    if (raiz) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        floatingActionButton: adicionar(100),
        body: GeometricBackground(child: SafeArea(bottom: false, child: corpo)),
      );
    }
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(widget.local!.nome)),
      floatingActionButton: adicionar(0),
      body: GeometricBackground(variant: widget.caminho.length + 1, child: SafeArea(child: corpo)),
    );
  }
}

class CartaoElemento extends StatelessWidget {
  const CartaoElemento(this.e, {super.key, this.onVoltar});

  final ElementoResumo e;
  final VoidCallback? onVoltar;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(16),
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ElementoPage(id: e.id)));
        onVoltar?.call();
      },
      child: Row(
        children: [
          IconBadge(Rotulos.iconeElemento(e.tipo), dark: e.tipo == 'rack'),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.nome, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 2),
                Text(e.codigo, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    StatusPill(Rotulos.tipoElemento(e.tipo)),
                    if (e.portas > 0) StatusPill('${e.portasEmUso}/${e.portas} em uso', icon: Icons.cable_rounded),
                    if (e.situacao != 'ativo') StatusPill.situacao(e.situacao, Rotulos.situacao(e.situacao)),
                    if (e.posicaoU != null) StatusPill('U${e.posicaoU}', tone: PillTone.dark),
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

class _NovoLocalDialog extends StatefulWidget {
  const _NovoLocalDialog({this.pai});

  final Local? pai;

  @override
  State<_NovoLocalDialog> createState() => _NovoLocalDialogState();
}

class _NovoLocalDialogState extends State<_NovoLocalDialog> {
  late String _tipo = widget.pai == null ? 'predio' : (widget.pai!.tipo == 'predio' ? 'andar' : 'sala');
  final _nome = TextEditingController();
  final _codigo = TextEditingController();
  bool _salvando = false;

  @override
  void dispose() {
    _nome.dispose();
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    if (_nome.text.trim().isEmpty || _codigo.text.trim().isEmpty) {
      avisar(context, 'Preencha nome e código.', erro: true);
      return;
    }
    setState(() => _salvando = true);
    try {
      await AppScope.read(context).api.post('/locais', {
        'parent_id': widget.pai?.id,
        'tipo': _tipo,
        'nome': _nome.text.trim(),
        'codigo': _codigo.text.trim(),
      });
      if (mounted) {
        avisar(context, 'Local cadastrado.');
        Navigator.pop(context, true);
      }
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.pai == null ? 'Novo prédio ou área' : 'Novo local em ${widget.pai!.nome}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              value: _tipo,
              decoration: const InputDecoration(labelText: 'Tipo'),
              items: Rotulos.tiposLocal.entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                  .toList(),
              onChanged: (v) => setState(() => _tipo = v ?? _tipo),
            ),
            const SizedBox(height: 12),
            TextField(controller: _nome, decoration: const InputDecoration(labelText: 'Nome', hintText: 'Sala de TI')),
            const SizedBox(height: 12),
            TextField(
              controller: _codigo,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Código da etiqueta', hintText: 'TI, 3, BL1'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.graphite),
          onPressed: _salvando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        TextButton(onPressed: _salvando ? null : _salvar, child: const Text('Salvar')),
      ],
    );
  }
}
