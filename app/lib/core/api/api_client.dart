import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';

class ApiException implements Exception {
  ApiException(this.mensagem, {this.status = 0, this.codigo});

  final String mensagem;
  final int status;
  final String? codigo;

  bool get conflitoVersao => codigo == 'versao';
  bool get semAcesso => status == 401 || status == 403;

  @override
  String toString() => mensagem;
}

/// Cliente da API do Mapa de Rede. Envia o token da sessão do Supabase Auth.
class ApiClient {
  ApiClient({http.Client? cliente}) : _http = cliente ?? http.Client();

  final http.Client _http;
  static const _tempo = Duration(seconds: 20);

  Uri _uri(String caminho, [Map<String, String?>? query]) {
    final q = <String, String>{};
    query?.forEach((k, v) {
      if (v != null && v.isNotEmpty) q[k] = v;
    });
    final base = AppConfig.apiUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/api/v1$caminho').replace(queryParameters: q.isEmpty ? null : q);
  }

  Map<String, String> _cabecalhos() {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    return {
      'content-type': 'application/json',
      'accept': 'application/json',
      if (token != null) 'authorization': 'Bearer $token',
    };
  }

  Future<dynamic> get(String caminho, {Map<String, String?>? query}) =>
      _enviar(() => _http.get(_uri(caminho, query), headers: _cabecalhos()));

  Future<dynamic> post(String caminho, [Object? corpo]) =>
      _enviar(() => _http.post(_uri(caminho), headers: _cabecalhos(), body: jsonEncode(corpo ?? {})));

  Future<dynamic> patch(String caminho, Object corpo) =>
      _enviar(() => _http.patch(_uri(caminho), headers: _cabecalhos(), body: jsonEncode(corpo)));

  Future<dynamic> delete(String caminho) =>
      _enviar(() => _http.delete(_uri(caminho), headers: _cabecalhos()));

  Future<dynamic> _enviar(Future<http.Response> Function() fazer) async {
    // Renova a sessão antes, se estiver para expirar.
    final auth = Supabase.instance.client.auth;
    final sessao = auth.currentSession;
    if (sessao != null && sessao.isExpired) {
      try {
        await auth.refreshSession();
      } catch (_) {}
    }

    http.Response r;
    try {
      r = await fazer().timeout(_tempo);
    } on TimeoutException {
      throw ApiException('O servidor demorou para responder. Verifique sua conexão.');
    } on SocketException {
      throw ApiException('Sem conexão com o servidor. Verifique a internet.');
    } on http.ClientException {
      throw ApiException('Sem conexão com o servidor. Verifique a internet.');
    }

    dynamic corpo;
    if (r.body.isNotEmpty) {
      try {
        corpo = jsonDecode(utf8.decode(r.bodyBytes));
      } catch (_) {
        corpo = null;
      }
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return corpo;

    String mensagem = 'Não foi possível concluir. Tente novamente.';
    String? codigo;
    if (corpo is Map) {
      if (corpo['mensagem'] is String) mensagem = corpo['mensagem'] as String;
      if (corpo['detalhes'] is List && (corpo['detalhes'] as List).isNotEmpty) {
        mensagem = '$mensagem: ${(corpo['detalhes'] as List).join('; ')}';
      }
      codigo = corpo['codigo'] as String?;
    }
    throw ApiException(mensagem, status: r.statusCode, codigo: codigo);
  }
}
