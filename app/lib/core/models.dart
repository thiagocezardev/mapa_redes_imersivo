// Modelos leves sobre o JSON da API.

double? numero(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

int inteiro(dynamic v, [int padrao = 0]) {
  if (v == null) return padrao;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? padrao;
}

String? texto(dynamic v) => v?.toString();

typedef Json = Map<String, dynamic>;

Json json(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Json> lista(dynamic v) => v is List ? v.map(json).toList() : <Json>[];

enum Papel { admin, interno, instalador, leitor }

class Usuario {
  Usuario(this.j);
  final Json j;

  String get id => j['id'] as String;
  String get email => j['email'] as String? ?? '';
  String get nome => j['nome'] as String? ?? '';
  String? get empresa => j['empresa'] as String?;
  Papel get papel => Papel.values.firstWhere((p) => p.name == j['papel'], orElse: () => Papel.leitor);
  bool get ativo => j['is_active'] as bool? ?? true;
  bool get jaEntrou => j['ja_entrou'] as bool? ?? false;
  int get version => inteiro(j['version'], 1);

  bool get editaRede => papel == Papel.admin || papel == Papel.interno;
  bool get instalador => papel == Papel.instalador;
  bool get podeCriar => editaRede || instalador;
  bool get admin => papel == Papel.admin;
}

class Local {
  Local(this.j);
  final Json j;

  String get id => j['id'] as String;
  String? get parentId => j['parent_id'] as String?;
  String get tipo => j['tipo'] as String? ?? 'sala';
  String get nome => j['nome'] as String? ?? '';
  String get codigo => j['codigo'] as String? ?? '';
  int get elementos => inteiro(j['elementos']);
  int get version => inteiro(j['version'], 1);
}

class ElementoResumo {
  ElementoResumo(this.j);
  final Json j;

  String get id => j['id'] as String;
  String get tipo => j['tipo'] as String? ?? 'outro';
  String get codigo => j['codigo'] as String? ?? '';
  String get nome => j['nome'] as String? ?? '';
  String get situacao => j['situacao'] as String? ?? 'ativo';
  int? get posicaoU => j['posicao_u'] == null ? null : inteiro(j['posicao_u']);
  int get portas => inteiro(j['portas']);
  int get portasEmUso => inteiro(j['portas_em_uso']);
}

class LigacaoDaPorta {
  LigacaoDaPorta(this.j);
  final Json j;

  String get id => j['ligacao_id'] as String;
  String get tipo => j['tipo'] as String? ?? 'cabo';
  String get situacao => j['situacao'] as String? ?? 'ativo';
  String get categoria => j['categoria'] as String? ?? 'externa';
  double? get comprimentoM => numero(j['comprimento_m']);
  int get version => inteiro(j['version'], 1);
  Json get outraPorta => json(j['outra_porta']);
  String get outroElementoId => outraPorta['elemento_id'] as String;
  String get outroElementoCodigo => outraPorta['elemento_codigo'] as String? ?? '';
  String get outroElementoNome => outraPorta['elemento_nome'] as String? ?? '';
  String get outraPortaRotulo {
    final lado = outraPorta['lado'];
    final n = outraPorta['numero'];
    return lado == 'unico' ? 'porta $n' : '$lado $n';
  }

  bool get externa => categoria == 'externa';
}

class Porta {
  Porta(this.j);
  final Json j;

  String get id => j['id'] as String;
  String get lado => j['lado'] as String? ?? 'unico';
  int get numero => inteiro(j['numero']);
  String? get rotulo => j['rotulo'] as String?;
  String get meio => j['meio'] as String? ?? 'cobre';
  String? get conector => j['conector'] as String?;
  int get version => inteiro(j['version'], 1);
  List<LigacaoDaPorta> get ligacoes => lista(j['ligacoes']).map(LigacaoDaPorta.new).toList();

  LigacaoDaPorta? get externa {
    for (final l in ligacoes) {
      if (l.externa) return l;
    }
    return null;
  }

  bool get emUso => externa != null;
  String get nomeCurto => lado == 'unico' ? '$numero' : '${lado == 'frente' ? 'F' : 'T'}$numero';
  String get nomeLongo => lado == 'unico' ? 'Porta $numero' : '${lado == 'frente' ? 'Frente' : 'Traseira'} $numero';
}

class Elemento extends ElementoResumo {
  Elemento(super.j);

  String get localId => j['local_id'] as String;
  String? get parentId => j['parent_id'] as String?;
  String get localCaminho => j['local_caminho'] as String? ?? '';
  String? get fabricante => j['fabricante'] as String?;
  String? get modelo => j['modelo'] as String?;
  String? get observacoes => j['observacoes'] as String?;
  String get qrToken => j['qr_token'] as String? ?? '';
  String? get ordemServicoId => j['ordem_servico_id'] as String?;
  String? get ordemServicoNumero => texto(j['ordem_servico_numero']);
  int get version => inteiro(j['version'], 1);
  Json? get pai => j['pai'] == null ? null : json(j['pai']);
  List<Porta> get listaPortas => lista(j['portas']).map(Porta.new).toList();
  List<ElementoResumo> get filhos => lista(j['filhos']).map(ElementoResumo.new).toList();
}

class OrdemServico {
  OrdemServico(this.j);
  final Json j;

  String get id => j['id'] as String;
  String get numero => texto(j['numero']) ?? '';
  String get titulo => j['titulo'] as String? ?? '';
  String? get descricao => j['descricao'] as String?;
  String get status => j['status'] as String? ?? 'aberta';
  String? get empresa => j['empresa_executora'] as String?;
  String? get responsavelId => j['responsavel_id'] as String?;
  String? get responsavelNome => j['responsavel_nome'] as String?;
  int get pendentes => inteiro(j['pendentes']);
  int get version => inteiro(j['version'], 1);
  DateTime? get criadaEm => DateTime.tryParse(j['created_at']?.toString() ?? '')?.toLocal();

  bool get aberta => status == 'aberta' || status == 'em_execucao';
  String get rotulo => 'OS $numero · $titulo';
}
