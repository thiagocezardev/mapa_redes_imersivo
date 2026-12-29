import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';

/// Libera e revoga o acesso. A conta no Supabase Auth não é tocada:
/// revogar aqui só tira o acesso a este sistema.
class UsuariosPage extends StatefulWidget {
  const UsuariosPage({super.key});

  @override
  State<UsuariosPage> createState() => _UsuariosPageState();
}

class _UsuariosPageState extends State<UsuariosPage> {
  late Future<List<Usuario>> _dados = _carregar();

  Future<List<Usuario>> _carregar() async => lista(await AppScope.read(context).api.get('/usuarios')).map(Usuario.new).toList();

  Future<void> _recarregar() async {
    setState(() => _dados = _carregar());
    await _dados;
  }

  Future<void> _alternar(Usuario u) async {
    final ok = await confirmar(
      context,
      titulo: u.ativo ? 'Revogar acesso de ${u.nome}?' : 'Reativar ${u.nome}?',
      mensagem: u.ativo ? 'A pessoa perde o acesso na próxima ação no app.' : 'A pessoa volta a acessar com o mesmo perfil.',
      confirmarRotulo: u.ativo ? 'Revogar' : 'Reativar',
      destrutiva: u.ativo,
    );
    if (!ok || !mounted) return;
    try {
      await AppScope.read(context).api.patch('/usuarios/${u.id}', {'version': u.version, 'is_active': !u.ativo});
      if (mounted) avisar(context, u.ativo ? 'Acesso revogado.' : 'Acesso reativado.');
      _recarregar();
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
    }
  }

  Future<void> _novo() async {
    final criado = await showDialog<bool>(context: context, builder: (_) => const _NovoUsuarioDialog());
    if (criado == true) _recarregar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Pessoas com acesso')),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.graphite,
        foregroundColor: AppColors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppColors.radiusSmall)),
        onPressed: _novo,
        icon: const Icon(Icons.person_add_rounded, color: AppColors.accent),
        label: const Text('Liberar acesso'),
      ),
      body: GeometricBackground(
        variant: 6,
        child: SafeArea(
          child: FutureBuilder<List<Usuario>>(
            future: _dados,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const Carregando();
              if (snap.hasError) {
                return Padding(padding: const EdgeInsets.all(AppColors.gutter), child: EmptyState.erro(snap.error!, _recarregar));
              }
              return ListaPadrao(
                espacoFinal: 100,
                onRefresh: _recarregar,
                children: [
                  const Text(
                    'A pessoa precisa ter conta no login configurado. Aqui você só libera o acesso a este sistema.',
                    style: TextStyle(color: AppColors.graphiteSoft),
                  ),
                  const SizedBox(height: 12),
                  for (final u in snap.data!)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GlassCard(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            IconBadge(Icons.person_rounded, dark: u.ativo),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(u.nome, style: const TextStyle(fontWeight: FontWeight.w600)),
                                  Text(u.email, style: Theme.of(context).textTheme.bodySmall),
                                  const SizedBox(height: 6),
                                  Wrap(spacing: 6, runSpacing: 6, children: [
                                    StatusPill(Rotulos.papeis[u.papel.name] ?? '', tone: PillTone.accent),
                                    if (u.empresa != null) StatusPill(u.empresa!),
                                    if (!u.ativo) const StatusPill('Revogado', tone: PillTone.danger),
                                    if (u.ativo && !u.jaEntrou) const StatusPill('Ainda não entrou'),
                                  ]),
                                ],
                              ),
                            ),
                            Switch(value: u.ativo, onChanged: (_) => _alternar(u)),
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

class _NovoUsuarioDialog extends StatefulWidget {
  const _NovoUsuarioDialog();

  @override
  State<_NovoUsuarioDialog> createState() => _NovoUsuarioDialogState();
}

class _NovoUsuarioDialogState extends State<_NovoUsuarioDialog> {
  final _email = TextEditingController();
  final _nome = TextEditingController();
  final _empresa = TextEditingController();
  String _papel = 'leitor';
  bool _salvando = false;

  @override
  void dispose() {
    _email.dispose();
    _nome.dispose();
    _empresa.dispose();
    super.dispose();
  }

  Future<void> _salvar() async {
    setState(() => _salvando = true);
    try {
      await AppScope.read(context).api.post('/usuarios', {
        'email': _email.text.trim().toLowerCase(),
        'nome': _nome.text.trim(),
        'papel': _papel,
        if (_empresa.text.trim().isNotEmpty) 'empresa': _empresa.text.trim(),
      });
      if (!mounted) return;
      avisar(context, 'Acesso liberado. A pessoa já pode entrar.');
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Liberar acesso'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: _email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail')),
            const SizedBox(height: 12),
            TextField(controller: _nome, decoration: const InputDecoration(labelText: 'Nome')),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _papel,
              decoration: const InputDecoration(labelText: 'Perfil'),
              items: Rotulos.papeis.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
              onChanged: (v) => setState(() => _papel = v ?? _papel),
            ),
            if (_papel == 'instalador') ...[
              const SizedBox(height: 12),
              TextField(controller: _empresa, decoration: const InputDecoration(labelText: 'Empresa instaladora')),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.graphite),
          onPressed: _salvando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        TextButton(onPressed: _salvando ? null : _salvar, child: const Text('Liberar')),
      ],
    );
  }
}
