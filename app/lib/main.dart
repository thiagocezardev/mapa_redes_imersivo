import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/api/api_client.dart';
import 'core/app_state.dart';
import 'core/config.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/login_page.dart';
import 'features/shell/home_shell.dart';
import 'widgets/geometric_background.dart';
import 'widgets/ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (AppConfig.valido) {
    await Supabase.initialize(url: AppConfig.supabaseUrl, anonKey: AppConfig.supabaseAnonKey);
  }
  runApp(MapaRedeApp(state: AppState(ApiClient())));
}

class MapaRedeApp extends StatelessWidget {
  const MapaRedeApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'Mapa de Rede Rede',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: AppConfig.valido ? const AuthGate() : const _SemConfiguracao(),
      ),
    );
  }
}

/// Decide entre login, carregamento do perfil e o app.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  StreamSubscription<AuthState>? _sub;
  Future<void>? _perfil;

  @override
  void initState() {
    super.initState();
    final auth = Supabase.instance.client.auth;
    if (auth.currentSession != null) _perfil = _carregar();
    _sub = auth.onAuthStateChange.listen((e) {
      if (!mounted) return;
      if (e.event == AuthChangeEvent.signedIn) {
        setState(() => _perfil = _carregar());
      } else if (e.event == AuthChangeEvent.signedOut) {
        AppScope.read(context).sair();
        setState(() => _perfil = null);
      }
    });
  }

  Future<void> _carregar() => AppScope.read(context).carregarUsuario();

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sessao = Supabase.instance.client.auth.currentSession;
    if (sessao == null || _perfil == null) return const LoginPage();
    return FutureBuilder<void>(
      future: _perfil,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: GeometricBackground(child: Center(child: CircularProgressIndicator())));
        }
        if (snap.hasError) {
          return Scaffold(
            body: GeometricBackground(
              variant: 3,
              child: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppColors.gutter),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EmptyState(
                          icon: Icons.lock_outline_rounded,
                          title: 'Acesso não liberado',
                          message: snap.error.toString(),
                          actionLabel: 'Tentar novamente',
                          onAction: () => setState(() => _perfil = _carregar()),
                        ),
                        const SizedBox(height: 12),
                        TextButton(
                          onPressed: () => Supabase.instance.client.auth.signOut(),
                          child: const Text('Entrar com outra conta'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return const HomeShell();
      },
    );
  }
}

class _SemConfiguracao extends StatelessWidget {
  const _SemConfiguracao();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: GeometricBackground(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(AppColors.gutter),
            child: Center(
              child: EmptyState(
                icon: Icons.settings_rounded,
                title: 'App sem configuração',
                message: 'Compile com --dart-define SUPABASE_URL, SUPABASE_ANON_KEY e API_URL. Veja o README.',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
