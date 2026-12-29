import 'package:flutter/widgets.dart';

import 'api/api_client.dart';
import 'models.dart';

/// Estado global do app: usuário autorizado e a OS em que o instalador está trabalhando.
class AppState extends ChangeNotifier {
  AppState(this.api);

  final ApiClient api;
  Usuario? usuario;
  OrdemServico? osAtiva;

  Future<void> carregarUsuario() async {
    usuario = Usuario(json(await api.get('/me')));
    notifyListeners();
  }

  void sair() {
    usuario = null;
    osAtiva = null;
    notifyListeners();
  }

  void definirOsAtiva(OrdemServico? os) {
    osAtiva = os;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);

  static AppState of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(s != null, 'AppScope não encontrado');
    return s!.notifier!;
  }

  /// Sem registrar dependência (para usar em callbacks).
  static AppState read(BuildContext context) {
    final s = context.getInheritedWidgetOfExactType<AppScope>();
    return s!.notifier!;
  }
}
