/// Configuração passada na compilação, nunca no código:
///
/// flutter run \
///   --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
///   --dart-define=SUPABASE_ANON_KEY=<chave anon> \
///   --dart-define=API_URL=https://api-mapa-rede.exemplo.com.br
///
/// A chave anon serve só para o login. O app nunca acessa tabelas direto:
/// tudo passa pela API, que usa o papel próprio mapa_rede_api.
class AppConfig {
  AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://10.0.2.2:3000');

  static bool get valido => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Conteúdo gravado nas etiquetas: "Rede-rede:e:<token de 32 caracteres>".
  static const prefixoQr = 'Rede-rede:e:';
}
