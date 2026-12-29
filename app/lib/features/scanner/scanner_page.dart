import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../core/theme/app_colors.dart';
import '../rede/elemento_page.dart';

/// Abre o leitor e, ao ler uma etiqueta, mostra o elemento.
Future<void> abrirScanner(BuildContext context) async {
  final e = await lerElemento(context);
  if (e == null || !context.mounted) return;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => ElementoPage(id: e.id, inicial: e)));
}

/// Abre o leitor e devolve o elemento lido (usado também para escolher o destino de uma ligação).
Future<Elemento?> lerElemento(BuildContext context, {String titulo = 'Aponte para a etiqueta'}) {
  return Navigator.of(context).push<Elemento>(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (_, __, ___) => ScannerPage(titulo: titulo),
      transitionsBuilder: (_, anim, __, child) {
        final curva = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curva,
          child: ScaleTransition(scale: Tween(begin: 1.04, end: 1.0).animate(curva), child: child),
        );
      },
    ),
  );
}

/// Extrai o token de 32 caracteres de "Rede-rede:e:<token>" (ou do token puro).
String? tokenDoQr(String? valor) {
  if (valor == null) return null;
  var v = valor.trim();
  if (v.toLowerCase().startsWith(AppConfig.prefixoQr)) v = v.substring(AppConfig.prefixoQr.length);
  v = v.toLowerCase();
  return RegExp(r'^[a-f0-9]{32}$').hasMatch(v) ? v : null;
}

class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key, required this.titulo});

  final String titulo;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> with SingleTickerProviderStateMixin {
  final _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  late final AnimationController _linha = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat(reverse: true);

  bool _buscando = false;
  String? _banner;
  bool _bannerErro = false;
  Timer? _timer;
  bool _lanterna = false;

  @override
  void dispose() {
    _timer?.cancel();
    _linha.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _mostrar(String msg, {required bool erro}) {
    _timer?.cancel();
    setState(() {
      _banner = msg;
      _bannerErro = erro;
    });
    _timer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _banner = null);
    });
    if (erro) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.lightImpact();
    }
  }

  Future<void> _detectado(BarcodeCapture captura) async {
    if (_buscando) return;
    final bruto = captura.barcodes.isEmpty ? null : captura.barcodes.first.rawValue;
    final token = tokenDoQr(bruto);
    if (token == null) {
      _mostrar('Este QR não é uma etiqueta do Mapa de Rede.', erro: true);
      return;
    }
    setState(() => _buscando = true);
    try {
      final r = await AppScope.read(context).api.get('/qr/$token');
      final e = Elemento(json(r));
      _mostrar('${e.codigo} encontrado', erro: false);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (mounted) Navigator.of(context).pop(e);
    } on ApiException catch (e) {
      _mostrar(e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tamanho = MediaQuery.of(context).size;
    final lado = tamanho.width * 0.72;
    final visor = Rect.fromCenter(center: Offset(tamanho.width / 2, tamanho.height * 0.45), width: lado, height: lado);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: MobileScanner(controller: _controller, scanWindow: visor, onDetect: _detectado),
          ),
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _linha,
              builder: (_, __) => CustomPaint(painter: _VisorPainter(visor, _linha.value)),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: AppColors.white),
                  ),
                  Expanded(
                    child: Text(
                      widget.titulo,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.white, fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      _controller.toggleTorch();
                      setState(() => _lanterna = !_lanterna);
                    },
                    icon: Icon(_lanterna ? Icons.flash_on_rounded : Icons.flash_off_rounded, color: AppColors.white),
                  ),
                ],
              ),
            ),
          ),
          if (_buscando)
            Positioned(
              top: visor.bottom + 24,
              left: 0,
              right: 0,
              child: const Center(child: CircularProgressIndicator(color: AppColors.accent)),
            ),
          Positioned(
            left: AppColors.gutter,
            right: AppColors.gutter,
            bottom: 40 + MediaQuery.of(context).padding.bottom,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              child: _banner == null
                  ? const Text(
                      'A leitura é automática. Mantenha a etiqueta dentro do quadro.',
                      key: ValueKey('dica'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70),
                    )
                  : Container(
                      key: ValueKey(_banner),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                      decoration: BoxDecoration(
                        color: _bannerErro ? AppColors.danger : AppColors.accent,
                        borderRadius: BorderRadius.circular(AppColors.radius),
                      ),
                      child: Text(
                        _banner!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: AppColors.white, fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VisorPainter extends CustomPainter {
  _VisorPainter(this.visor, this.t);

  final Rect visor;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius(visor, const Radius.circular(28));
    final fora = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rr)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(fora, Paint()..color = AppColors.graphite.withValues(alpha: 0.72));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = AppColors.white.withValues(alpha: 0.25),
    );

    final canto = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..color = AppColors.accent;
    const c = 34.0;
    const r = 28.0;
    final l = visor.left, tp = visor.top, rt = visor.right, b = visor.bottom;
    canvas.drawPath(Path()..moveTo(l, tp + c)..lineTo(l, tp + r)..arcToPoint(Offset(l + r, tp), radius: const Radius.circular(r))..lineTo(l + c, tp), canto);
    canvas.drawPath(Path()..moveTo(rt - c, tp)..lineTo(rt - r, tp)..arcToPoint(Offset(rt, tp + r), radius: const Radius.circular(r))..lineTo(rt, tp + c), canto);
    canvas.drawPath(Path()..moveTo(rt, b - c)..lineTo(rt, b - r)..arcToPoint(Offset(rt - r, b), radius: const Radius.circular(r))..lineTo(rt - c, b), canto);
    canvas.drawPath(Path()..moveTo(l + c, b)..lineTo(l + r, b)..arcToPoint(Offset(l, b - r), radius: const Radius.circular(r))..lineTo(l, b - c), canto);

    final y = visor.top + 18 + (visor.height - 36) * t;
    final linha = Rect.fromLTWH(visor.left + 18, y - 1.5, visor.width - 36, 3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(linha, const Radius.circular(2)),
      Paint()
        ..shader = LinearGradient(colors: [
          AppColors.accent.withValues(alpha: 0),
          AppColors.accent,
          AppColors.accent.withValues(alpha: 0),
        ]).createShader(linha),
    );
  }

  @override
  bool shouldRepaint(covariant _VisorPainter old) => old.t != t || old.visor != visor;
}
