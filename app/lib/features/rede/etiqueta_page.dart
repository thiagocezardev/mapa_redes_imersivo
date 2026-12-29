import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/config.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/ui.dart';

/// Etiqueta com QR para colar no elemento. O conteúdo é "Rede-rede:e:<token>",
/// que não revela nada da rede para quem ler com outro app.
class EtiquetaPage extends StatelessWidget {
  const EtiquetaPage({super.key, required this.elemento});

  final Elemento elemento;

  String get conteudo => '${AppConfig.prefixoQr}${elemento.qrToken}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: const Text('Etiqueta')),
      body: GeometricBackground(
        variant: 1,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, 40),
            children: [
              // A etiqueta em si fica sem vidro: fundo branco sólido para imprimir ou fotografar.
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(AppColors.radius),
                  border: Border.all(color: AppColors.graphiteFaint),
                ),
                child: Column(
                  children: [
                    QrImageView(
                      data: conteudo,
                      version: QrVersions.auto,
                      size: 240,
                      backgroundColor: AppColors.white,
                      eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppColors.graphite),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: AppColors.graphite,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      elemento.codigo,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                    ),
                    const SizedBox(height: 2),
                    Text(elemento.nome, textAlign: TextAlign.center),
                    Text(
                      '${Rotulos.tipoElemento(elemento.tipo)} · ${elemento.localCaminho}',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.graphiteSoft, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: elemento.codigo));
                  avisar(context, 'Código copiado.');
                },
                icon: const Icon(Icons.copy_rounded),
                label: const Text('Copiar código'),
              ),
              const SizedBox(height: 16),
              const Text(
                'Para imprimir em lote, use a impressora de etiquetas com o código acima; '
                'o QR pode ser gerado a partir do mesmo conteúdo. Cole a etiqueta em local visível, '
                'na frente do equipamento ou na tampa da caixa.',
                style: TextStyle(color: AppColors.graphiteSoft),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
