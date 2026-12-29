import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/nav_bar.dart';
import '../busca/busca_page.dart';
import '../conta/conta_page.dart';
import '../ordens/ordens_page.dart';
import '../rede/locais_page.dart';
import '../scanner/scanner_page.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _aba = 0;

  static const _itens = [
    NavItem(Icons.account_tree_rounded, 'Rede'),
    NavItem(Icons.assignment_rounded, 'Ordens'),
    NavItem(Icons.search_rounded, 'Buscar'),
    NavItem(Icons.person_rounded, 'Conta'),
  ];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Scaffold(
      extendBody: true,
      body: Column(
        children: [
          if (app.osAtiva != null) _BannerOs(texto: app.osAtiva!.rotulo, onTap: () => setState(() => _aba = 1)),
          Expanded(
            child: IndexedStack(
              index: _aba,
              children: const [
                LocaisPage(),
                OrdensPage(),
                BuscaPage(),
                ContaPage(),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: FloatingNavBar(
        items: _itens,
        index: _aba,
        onTap: (i) => setState(() => _aba = i),
        centerIcon: Icons.qr_code_scanner_rounded,
        onCenter: () => abrirScanner(context),
      ),
    );
  }
}

class _BannerOs extends StatelessWidget {
  const _BannerOs({required this.texto, required this.onTap});

  final String texto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.graphite,
      child: InkWell(
        onTap: onTap,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, 10),
            child: Row(
              children: [
                const Icon(Icons.construction_rounded, color: AppColors.accent, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Trabalhando em $texto',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppColors.white, fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppColors.white, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
