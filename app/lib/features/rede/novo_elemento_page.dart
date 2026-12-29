import 'package:flutter/material.dart';

import '../../core/api/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/rotulos.dart';
import '../../core/theme/app_colors.dart';
import '../../widgets/geometric_background.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/ui.dart';

/// Cadastro de um elemento (opcionalmente dentro de outro, como um painel num rack).
class NovoElementoPage extends StatefulWidget {
  const NovoElementoPage({super.key, required this.localId, required this.localNome, this.pai});

  final String localId;
  final String localNome;
  final Elemento? pai;

  @override
  State<NovoElementoPage> createState() => _NovoElementoPageState();
}

class _NovoElementoPageState extends State<NovoElementoPage> {
  final _form = GlobalKey<FormState>();
  late String _tipo = widget.pai?.tipo == 'rack' ? 'patch_panel' : 'tomada';
  late final _codigo = TextEditingController(text: widget.pai == null ? '' : '${widget.pai!.codigo}-');
  final _nome = TextEditingController();
  final _fabricante = TextEditingController();
  final _modelo = TextEditingController();
  final _posicao = TextEditingController();
  final _qtd = TextEditingController(text: '24');
  final _conector = TextEditingController(text: 'RJ45');
  bool _criarPortas = true;
  String _meio = 'cobre';
  bool _comTraseira = true;
  bool _traseiraFundida = true;
  bool _salvando = false;

  static const _comTraseiraPadrao = {'patch_panel', 'dio'};

  @override
  void initState() {
    super.initState();
    _aplicarPadroes(_tipo);
  }

  @override
  void dispose() {
    for (final c in [_codigo, _nome, _fabricante, _modelo, _posicao, _qtd, _conector]) {
      c.dispose();
    }
    super.dispose();
  }

  void _aplicarPadroes(String tipo) {
    _comTraseira = _comTraseiraPadrao.contains(tipo);
    _criarPortas = tipo != 'rack';
    switch (tipo) {
      case 'tomada':
        _qtd.text = '2';
        _meio = 'cobre';
        _conector.text = 'RJ45';
      case 'dio':
        _qtd.text = '12';
        _meio = 'fibra_sm';
        _conector.text = 'LC';
        _traseiraFundida = true;
      case 'patch_panel':
        _qtd.text = '24';
        _meio = 'cobre';
        _conector.text = 'RJ45';
        _traseiraFundida = false;
      case 'switch':
        _qtd.text = '48';
        _meio = 'cobre';
        _conector.text = 'RJ45';
      case 'caixa_emenda':
        _qtd.text = '12';
        _meio = 'fibra_sm';
        _conector.text = '';
      default:
        break;
    }
  }

  Future<void> _salvar() async {
    if (!_form.currentState!.validate()) return;
    final app = AppScope.read(context);
    if (app.usuario!.instalador && app.osAtiva == null) {
      avisar(context, 'Escolha em Ordens a OS em que você está trabalhando.', erro: true);
      return;
    }
    final fibra = _meio != 'cobre';
    setState(() => _salvando = true);
    try {
      final r = await app.api.post('/elementos', {
        'local_id': widget.localId,
        'parent_id': widget.pai?.id,
        'tipo': _tipo,
        'codigo': _codigo.text.trim(),
        'nome': _nome.text.trim(),
        if (_fabricante.text.trim().isNotEmpty) 'fabricante': _fabricante.text.trim(),
        if (_modelo.text.trim().isNotEmpty) 'modelo': _modelo.text.trim(),
        if (int.tryParse(_posicao.text) != null) 'posicao_u': int.parse(_posicao.text),
        if (app.osAtiva != null) 'ordem_servico_id': app.osAtiva!.id,
        if (_criarPortas)
          'portas': {
            'quantidade': int.tryParse(_qtd.text) ?? 1,
            'meio': _meio,
            'conector': _conector.text.trim().isEmpty ? null : _conector.text.trim().toUpperCase(),
            'com_traseira': _comTraseira,
            // DIO com pigtail fundido na traseira: sem conector atrás (perda de fusão, não de conector).
            'conector_traseira': _comTraseira && !(fibra && _traseiraFundida) ? _conector.text.trim().toUpperCase() : null,
          },
      });
      if (!mounted) return;
      avisar(context, app.usuario!.instalador ? 'Cadastrado. Fica pendente até a validação.' : 'Elemento cadastrado.');
      Navigator.pop(context, Elemento(json(r)));
    } on ApiException catch (e) {
      if (mounted) avisar(context, e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final obrigatorio = (String? v) => (v ?? '').trim().isEmpty ? 'Obrigatório' : null;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(title: Text(widget.pai == null ? 'Novo elemento' : 'Instalar em ${widget.pai!.codigo}')),
      body: GeometricBackground(
        variant: 3,
        child: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(AppColors.gutter, 8, AppColors.gutter, 40),
              children: [
                Text(widget.localNome, style: const TextStyle(color: AppColors.graphiteSoft)),
                const SectionLabel('Identificação'),
                GlassCard(
                  child: Column(
                    children: [
                      DropdownButtonFormField<String>(
                        value: _tipo,
                        decoration: const InputDecoration(labelText: 'Tipo'),
                        items: Rotulos.tiposElemento.entries
                            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                            .toList(),
                        onChanged: (v) => setState(() {
                          _tipo = v ?? _tipo;
                          _aplicarPadroes(_tipo);
                        }),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _codigo,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Código da etiqueta',
                          hintText: 'BL1-3-TI-RK01-PP01',
                          helperText: 'Padrão TIA-606: prédio-andar-sala-rack-item',
                        ),
                        validator: obrigatorio,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _nome,
                        decoration: const InputDecoration(labelText: 'Nome', hintText: 'Patch panel 01'),
                        validator: obrigatorio,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: TextField(controller: _fabricante, decoration: const InputDecoration(labelText: 'Fabricante'))),
                          const SizedBox(width: 12),
                          Expanded(child: TextField(controller: _modelo, decoration: const InputDecoration(labelText: 'Modelo'))),
                        ],
                      ),
                      if (widget.pai?.tipo == 'rack') ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _posicao,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Posição no rack (U)', hintText: '40'),
                        ),
                      ],
                    ],
                  ),
                ),
                SectionLabel(
                  'Portas',
                  trailing: Switch(value: _criarPortas, onChanged: (v) => setState(() => _criarPortas = v)),
                ),
                if (_criarPortas)
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _qtd,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'Quantidade'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _conector,
                                textCapitalization: TextCapitalization.characters,
                                decoration: const InputDecoration(labelText: 'Conector', hintText: 'RJ45, LC, SC'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: ValueKey('meio_${_tipo}_$_meio'),
                          value: _meio,
                          decoration: const InputDecoration(labelText: 'Meio'),
                          items: Rotulos.meios.entries
                              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                              .toList(),
                          onChanged: (v) => setState(() => _meio = v ?? _meio),
                        ),
                        const SizedBox(height: 4),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _comTraseira,
                          onChanged: (v) => setState(() => _comTraseira = v),
                          title: const Text('Frente e traseira'),
                          subtitle: const Text('Para patch panels e DIOs: o cabo chega atrás e o patch cord sai na frente.'),
                        ),
                        if (_comTraseira && _meio != 'cobre')
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _traseiraFundida,
                            onChanged: (v) => setState(() => _traseiraFundida = v),
                            title: const Text('Traseira com pigtail fundido'),
                            subtitle: const Text('Desligue se o cabo chega conectorizado no adaptador.'),
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                if (app.osAtiva != null)
                  StatusPill('Na ${app.osAtiva!.rotulo}', icon: Icons.assignment_rounded)
                else if (app.usuario!.instalador)
                  const Text('Escolha uma OS na aba Ordens antes de cadastrar.', style: TextStyle(color: AppColors.danger)),
                const SizedBox(height: 20),
                PrimaryButton(label: 'Cadastrar', icon: Icons.check_rounded, loading: _salvando, onPressed: _salvar),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
