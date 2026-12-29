import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';
import '../rede/locais_page.dart';

class BuscaPage extends StatefulWidget {
  const BuscaPage({super.key});

  @override
  State<BuscaPage> createState() => _BuscaPageState();
}

class _BuscaPageState extends State<BuscaPage> {
  final _q = TextEditingController();
  Timer? _debounce;
  Json? _res;
  bool _buscando = false;
  String? _erro;

  @override
  void dispose() {
    _q.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _mudou(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 320), () => _buscar(v));
  }

  Future<void> _buscar(String v) async {
    if (v.trim().length < 2) {
      setState(() => _res = null);
      return;
    }
    setState(() => _buscando = true);
    try {
      final r = json(await AppScope.read(context).api.get('/busca', query: {'q': v.trim()}));
      if (mounted && _q.text == v) setState(() {
        _res = r;
        _erro = null;
      });
    } catch (e) {
      if (mounted) setState(() => _erro = e.toString());
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final elementos = lista(_res?['elementos']);
    final locais = lista(_res?['locais']).map(Local.new).toList();
    final cabos = lista(_res?['cabos']);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: GeometricBackground(
        variant: 7,
        child: SafeArea(
          bottom: false,
          child: ListView(
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, 120),
            children: [
              const SizedBox(height: 8),
              Text('Buscar', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 14),
              TextField(
                controller: _q,
                onChanged: _mudou,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  hintText: 'Código ou nome: A12, RK01, SW-CORE...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _buscando
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
              ),
              if (_erro != null) ...[const SizedBox(height: 12), Text(_erro!, style: const TextStyle(color: AppColors.danger))],
              if (_res != null && elementos.isEmpty && locais.isEmpty && cabos.isEmpty) ...[
                const SizedBox(height: 20),
                const EmptyState(icon: Icons.search_off_rounded, title: 'Nada encontrado', message: 'Confira o código impresso na etiqueta.'),
              ],
              if (elementos.isNotEmpty) ...[
                const SectionLabel('Elementos'),
                for (final e in elementos)
                  Padding(padding: const EdgeInsets.only(bottom: 12), child: CartaoElemento(ElementoResumo(e))),
              ],
              if (locais.isNotEmpty) ...[
                const SectionLabel('Locais'),
                for (final l in locais)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: GlassCard(
                      padding: const EdgeInsets.all(16),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => LocaisPage(local: l))),
                      child: Row(
                        children: [
                          IconBadge(Rotulos.iconeLocal(l.tipo)),
                          const SizedBox(width: 14),
                          Expanded(child: Text(l.nome, style: Theme.of(context).textTheme.titleMedium)),
                          Text(l.codigo, style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ),
              ],
              if (cabos.isNotEmpty) ...[
                const SectionLabel('Cabos'),
                for (final c in cabos)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: GlassCard(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          const IconBadge(Icons.cable_rounded),
                          const SizedBox(width: 14),
                          Expanded(child: Text(c['codigo'] as String? ?? '', style: Theme.of(context).textTheme.titleMedium)),
                          StatusPill(Rotulos.meio(c['meio'] as String? ?? 'cobre')),
                        ],
                      ),
                    ),
                  ),
              ],
              if (_res == null) ...[
                const SizedBox(height: 24),
                GlassCard(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const _Dica())),
                  child: const Row(
                    children: [
                      IconBadge(Icons.lightbulb_outline_rounded),
                      SizedBox(width: 14),
                      Expanded(child: Text('Dica: o jeito mais rápido é ler o QR da etiqueta no botão verde.')),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Dica extends StatelessWidget {
  const _Dica();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Como usar')),
      body: const Padding(
        padding: EdgeInsets.all(AppColors.gutter),
        child: Text(
          '1. Leia o QR de qualquer rack, painel, DIO, switch ou tomada.\n\n'
          '2. Toque numa porta para ver onde ela está ligada.\n\n'
          '3. Use "Rastrear caminho" para ver o percurso completo, o comprimento e a perda estimada.\n\n'
          '4. Antes de desligar algo, abra "Impacto" no elemento para saber quem será afetado.',
        ),
      ),
    );
  }
}

