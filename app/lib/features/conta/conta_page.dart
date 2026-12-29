import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_state.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import 'usuarios_page.dart';

class ContaPage extends StatelessWidget {
  const ContaPage({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final u = app.usuario!;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GeometricBackground(
        variant: 4,
        child: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, 120),
            children: [
              const SizedBox(height: 8),
              Text('Conta', style: tt.headlineMedium),
              const SizedBox(height: 14),
              GlassCard(
                child: Row(
                  children: [
                    IconBadge(Icons.person_rounded, size: 52, dark: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.nome, style: tt.titleLarge),
                          Text(u.email, style: tt.bodySmall),
                          const SizedBox(height: 8),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            StatusPill(Rotulos.papeis[u.papel.name] ?? u.papel.name, tone: PillTone.accent),
                            if (u.empresa != null) StatusPill(u.empresa!),
                          ]),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SectionLabel('O que você pode fazer'),
              GlassCard(
                child: Text(switch (u.papel.name) {
                  'admin' => 'Tudo: cadastrar a rede, abrir e validar ordens de serviço e liberar o acesso de pessoas.',
                  'interno' => 'Cadastrar e alterar a rede, abrir ordens de serviço e validar o trabalho dos instaladores.',
                  'instalador' =>
                    'Cadastrar o que instalar dentro de uma ordem de serviço atribuída a você. Tudo fica pendente até a equipe interna validar.',
                  _ => 'Consultar a rede, ler etiquetas e rastrear caminhos.',
                }),
              ),
              if (u.admin) ...[
                const SectionLabel('Administração'),
                GlassCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UsuariosPage())),
                  child: const Row(
                    children: [
                      IconBadge(Icons.group_rounded),
                      SizedBox(width: 14),
                      Expanded(child: Text('Pessoas com acesso', style: TextStyle(fontWeight: FontWeight.w600))),
                      Icon(Icons.chevron_right_rounded, color: AppColors.graphiteSoft),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () async {
                  final ok = await confirmar(context, titulo: 'Sair da conta?', mensagem: 'Você vai precisar entrar de novo.', confirmarRotulo: 'Sair');
                  if (ok) await Supabase.instance.client.auth.signOut();
                },
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Sair'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
