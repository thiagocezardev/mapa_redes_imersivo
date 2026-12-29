import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _email = TextEditingController();
  final _senha = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _carregando = false;
  bool _verSenha = false;

  @override
  void dispose() {
    _email.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _carregando = true);
    try {
      await Supabase.instance.client.auth.signInWithPassword(
        email: _email.text.trim().toLowerCase(),
        password: _senha.text,
      );
    } on AuthException catch (e) {
      if (mounted) avisar(context, _traduzir(e.message), erro: true);
    } catch (_) {
      if (mounted) avisar(context, 'Sem conexão. Verifique a internet e tente de novo.', erro: true);
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _esqueci() async {
    final email = _email.text.trim().toLowerCase();
    if (!email.contains('@')) {
      avisar(context, 'Digite seu e-mail acima para receber o link.', erro: true);
      return;
    }
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (mounted) avisar(context, 'Se o e-mail estiver cadastrado, você vai receber um link.');
    } catch (_) {
      if (mounted) avisar(context, 'Não foi possível enviar agora. Tente mais tarde.', erro: true);
    }
  }

  String _traduzir(String m) {
    final t = m.toLowerCase();
    if (t.contains('invalid login')) return 'E-mail ou senha incorretos.';
    if (t.contains('email not confirmed')) return 'Confirme seu e-mail antes de entrar.';
    if (t.contains('rate limit')) return 'Muitas tentativas. Aguarde um pouco.';
    return 'Não foi possível entrar. Tente novamente.';
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      body: GeometricBackground(
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.all(AppColors.gutter),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const BrandMark(size: 52),
                    const SizedBox(height: 24),
                    Text('Mapa de Rede', style: tt.headlineMedium),
                    const SizedBox(height: 6),
                    const Text(
                      'Documente e consulte a rede física pelo QR de cada ponto.',
                      style: TextStyle(color: AppColors.graphiteSoft),
                    ),
                    const SizedBox(height: 28),
                    GlassCard(
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            autofillHints: const [AutofillHints.email],
                            decoration: const InputDecoration(labelText: 'E-mail', prefixIcon: Icon(Icons.mail_outline_rounded)),
                            validator: (v) => (v ?? '').contains('@') ? null : 'Digite um e-mail válido',
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _senha,
                            obscureText: !_verSenha,
                            autofillHints: const [AutofillHints.password],
                            onFieldSubmitted: (_) => _entrar(),
                            decoration: InputDecoration(
                              labelText: 'Senha',
                              prefixIcon: const Icon(Icons.lock_outline_rounded),
                              suffixIcon: IconButton(
                                onPressed: () => setState(() => _verSenha = !_verSenha),
                                icon: Icon(_verSenha ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                              ),
                            ),
                            validator: (v) => (v ?? '').isEmpty ? 'Digite sua senha' : null,
                          ),
                          const SizedBox(height: 20),
                          PrimaryButton(label: 'Entrar', loading: _carregando, onPressed: _entrar),
                          const SizedBox(height: 4),
                          TextButton(onPressed: _esqueci, child: const Text('Esqueci minha senha')),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'O acesso é liberado pela equipe de TI. Instaladores externos recebem o convite pela empresa.',
                      style: TextStyle(color: AppColors.graphiteSoft, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
