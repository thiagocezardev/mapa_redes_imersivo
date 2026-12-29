import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme/app_colors.dart';
import 'glass_card.dart';

enum PillTone { accent, neutral, dark, danger, warning }

class StatusPill extends StatelessWidget {
  const StatusPill(this.label, {super.key, this.tone = PillTone.neutral, this.icon});

  final String label;
  final PillTone tone;
  final IconData? icon;

  factory StatusPill.situacao(String situacao, String label) {
    switch (situacao) {
      case 'ativo':
        return StatusPill(label, tone: PillTone.accent, icon: Icons.check_rounded);
      case 'pendente_validacao':
        return StatusPill(label, tone: PillTone.warning, icon: Icons.schedule_rounded);
      case 'desativado':
        return StatusPill(label, tone: PillTone.danger);
      default:
        return StatusPill(label);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (Color fundo, Color frente) = switch (tone) {
      PillTone.accent => (AppColors.accentSoft, AppColors.accentDark),
      PillTone.neutral => (AppColors.graphite.withValues(alpha: 0.07), AppColors.graphite),
      PillTone.dark => (AppColors.graphite, AppColors.white),
      PillTone.danger => (AppColors.dangerSoft, AppColors.danger),
      PillTone.warning => (const Color(0xFFFBF0DC), const Color(0xFFA9741C)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: fundo, borderRadius: BorderRadius.circular(100)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: frente), const SizedBox(width: 4)],
          Text(label, style: TextStyle(color: frente, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.size = 44, this.dark = false});

  final IconData icon;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: dark ? AppColors.graphite : AppColors.accentSoft,
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, size: size * 0.5, color: dark ? AppColors.accent : AppColors.accentDark),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: AppColors.accent, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text.toUpperCase(),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 1.2, color: AppColors.graphiteSoft),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  factory EmptyState.erro(Object erro, VoidCallback tentar) => EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Não foi possível carregar',
        message: erro.toString(),
        actionLabel: 'Tentar novamente',
        onAction: tentar,
      );

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      child: Column(
        children: [
          IconBadge(icon, size: 56),
          const SizedBox(height: 14),
          Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.graphiteSoft)),
          if (actionLabel != null) ...[
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.loading = false, this.icon});

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: loading ? null : onPressed,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: loading
            ? const SizedBox(
                key: ValueKey('carregando'),
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.white),
              )
            : Row(
                key: const ValueKey('texto'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 8)],
                  Text(label),
                ],
              ),
      ),
    );
  }
}

/// Marca: quadrado grafite girado atrás e um verde na frente com check.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * 1.25,
      height: size * 1.15,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            child: Transform.rotate(
              angle: -0.18,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(color: AppColors.graphite, borderRadius: BorderRadius.circular(size * 0.28)),
              ),
            ),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: size * 0.82,
              height: size * 0.82,
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(size * 0.24),
                border: Border.all(color: AppColors.white, width: 3),
              ),
              child: Icon(Icons.check_rounded, color: AppColors.white, size: size * 0.46),
            ),
          ),
        ],
      ),
    );
  }
}

/// Mensagens curtas na parte de baixo.
void avisar(BuildContext context, String mensagem, {bool erro = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      margin: const EdgeInsets.fromLTRB(AppColors.gutter, 0, AppColors.gutter, 100),
      content: Row(
        children: [
          Icon(erro ? Icons.error_outline_rounded : Icons.check_circle_rounded,
              color: erro ? AppColors.dangerLight : AppColors.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(mensagem)),
        ],
      ),
    ),
  );
  if (erro) {
    HapticFeedback.heavyImpact();
  } else {
    HapticFeedback.lightImpact();
  }
}

/// Confirmação. Toda ação destrutiva passa por aqui com [destrutiva] = true.
Future<bool> confirmar(
  BuildContext context, {
  required String titulo,
  required String mensagem,
  String confirmarRotulo = 'Confirmar',
  bool destrutiva = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Text(mensagem),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: AppColors.graphite),
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancelar'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: destrutiva ? AppColors.danger : AppColors.accentDark),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmarRotulo),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Pede um texto (ex.: motivo de uma desconexão).
Future<String?> pedirTexto(
  BuildContext context, {
  required String titulo,
  required String rotulo,
  String confirmarRotulo = 'Confirmar',
  bool destrutiva = false,
  int minimo = 3,
}) async {
  final ctrl = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(titulo),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          decoration: InputDecoration(labelText: rotulo),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.graphite),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancelar'),
          ),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: destrutiva ? AppColors.danger : AppColors.accentDark),
            onPressed: ctrl.text.trim().length < minimo ? null : () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(confirmarRotulo),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  return r;
}

/// Lista com puxar para atualizar, margem padrão e espaço para a barra flutuante.
class ListaPadrao extends StatelessWidget {
  const ListaPadrao({super.key, required this.onRefresh, required this.children, this.espacoFinal = 120});

  final Future<void> Function() onRefresh;
  final List<Widget> children;
  final double espacoFinal;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.accent,
      onRefresh: onRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, espacoFinal),
        children: children,
      ),
    );
  }
}

class Carregando extends StatelessWidget {
  const Carregando({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
}
