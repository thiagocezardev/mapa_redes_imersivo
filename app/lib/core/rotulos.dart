import 'package:flutter/material.dart';

/// Textos e ícones dos valores que vêm da API.
class Rotulos {
  Rotulos._();

  static const tiposElemento = <String, String>{
    'rack': 'Rack',
    'patch_panel': 'Patch panel',
    'dio': 'DIO',
    'caixa_emenda': 'Caixa de emenda',
    'switch': 'Switch',
    'roteador': 'Roteador',
    'conversor': 'Conversor de mídia',
    'access_point': 'Access point',
    'tomada': 'Tomada / ponto',
    'outro': 'Outro',
  };

  static const tiposLocal = <String, String>{
    'predio': 'Prédio',
    'andar': 'Andar',
    'sala': 'Sala',
    'area_externa': 'Área externa',
  };

  static const meios = <String, String>{
    'cobre': 'Cobre',
    'fibra_sm': 'Fibra monomodo',
    'fibra_mm': 'Fibra multimodo',
  };

  static const tiposLigacao = <String, String>{
    'patch_cord': 'Patch cord',
    'cabo': 'Cabo',
    'fusao': 'Fusão',
    'passagem_interna': 'Passagem interna',
  };

  static const situacoes = <String, String>{
    'planejado': 'Planejado',
    'pendente_validacao': 'Pendente',
    'ativo': 'Ativo',
    'desativado': 'Desativado',
  };

  static const statusOs = <String, String>{
    'aberta': 'Aberta',
    'em_execucao': 'Em execução',
    'aguardando_validacao': 'Aguardando validação',
    'concluida': 'Concluída',
    'cancelada': 'Cancelada',
  };

  static const papeis = <String, String>{
    'admin': 'Administrador',
    'interno': 'Equipe interna',
    'instalador': 'Instalador',
    'leitor': 'Somente leitura',
  };

  static String tipoElemento(String t) => tiposElemento[t] ?? t;
  static String tipoLocal(String t) => tiposLocal[t] ?? t;
  static String meio(String m) => meios[m] ?? m;
  static String tipoLigacao(String t) => tiposLigacao[t] ?? t;
  static String situacao(String s) => situacoes[s] ?? s;
  static String status(String s) => statusOs[s] ?? s;

  static IconData iconeElemento(String tipo) {
    switch (tipo) {
      case 'rack':
        return Icons.dns_rounded;
      case 'patch_panel':
        return Icons.view_week_rounded;
      case 'dio':
        return Icons.blur_linear_rounded;
      case 'caixa_emenda':
        return Icons.all_inbox_rounded;
      case 'switch':
        return Icons.lan_rounded;
      case 'roteador':
        return Icons.router_rounded;
      case 'conversor':
        return Icons.swap_horiz_rounded;
      case 'access_point':
        return Icons.wifi_rounded;
      case 'tomada':
        return Icons.electrical_services_rounded;
      default:
        return Icons.memory_rounded;
    }
  }

  static IconData iconeLocal(String tipo) {
    switch (tipo) {
      case 'predio':
        return Icons.apartment_rounded;
      case 'andar':
        return Icons.layers_rounded;
      case 'area_externa':
        return Icons.park_rounded;
      default:
        return Icons.meeting_room_rounded;
    }
  }

  static const _meses = ['JAN', 'FEV', 'MAR', 'ABR', 'MAI', 'JUN', 'JUL', 'AGO', 'SET', 'OUT', 'NOV', 'DEZ'];

  static String _2(int n) => n.toString().padLeft(2, '0');
  static String data(DateTime d) => '${_2(d.day)}/${_2(d.month)}/${d.year}';
  static String hora(DateTime d) => '${_2(d.hour)}:${_2(d.minute)}';
  static String dataHora(DateTime d) => '${data(d)} ${hora(d)}';
  static String mesCurto(DateTime d) => _meses[d.month - 1];

  static String metros(double? m) {
    if (m == null) return '— m';
    final s = m == m.roundToDouble() ? m.toStringAsFixed(0) : m.toStringAsFixed(1);
    return '${s.replaceAll('.', ',')} m';
  }

  static String db(double? v) => v == null ? '—' : '${v.toStringAsFixed(2).replaceAll('.', ',')} dB';
}
