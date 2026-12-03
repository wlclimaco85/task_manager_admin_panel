import 'package:flutter/material.dart';

import '../../config/api_links.dart';
import '../../core/theme/app_theme.dart';
import '../../services/network_caller.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_utils.dart';
import '../../widgets/generic_error_widget.dart';

/// Converte "0,35" / "1.234,5" / "0.35" em numero; null quando invalido ou negativo.
double? lerPreco(String texto) {
  var t = texto.trim();
  if (t.contains(',')) t = t.replaceAll('.', '').replaceAll(',', '.');
  if (!RegExp(r'^\d+(\.\d{1,4})?$').hasMatch(t)) return null;
  final v = double.parse(t);
  return v > 999999 ? null : v;
}

/// 0.35 -> "R$ 0,35"; mantem ate 4 casas quando houver.
String formatarPreco(num v) {
  var t = v.toStringAsFixed(4);
  while (t.endsWith('0') && t.length - t.indexOf('.') > 3) {
    t = t.substring(0, t.length - 1);
  }
  return 'R\$ ${t.replaceAll('.', ',')}';
}

/// Preco de cada servico cobrado em credito no Emitai (1 credito = R$ 1,00).
class ServicoPrecoScreen extends StatefulWidget {
  final NetworkCaller? networkCaller;
  const ServicoPrecoScreen({super.key, this.networkCaller});

  @override
  State<ServicoPrecoScreen> createState() => _ServicoPrecoScreenState();
}

class _ServicoPrecoScreenState extends State<ServicoPrecoScreen> {
  late final NetworkCaller _rede = widget.networkCaller ?? NetworkCaller();
  bool _carregando = true;
  String? _erro;
  List<Map<String, dynamic>> _servicos = const [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    if (widget.networkCaller == null) _rede.close();
    super.dispose();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await _rede.getRequest(ApiLinks.servicoPrecos);
      if (!mounted) return;
      setState(() {
        _carregando = false;
        if (r.isSuccess) {
          _servicos = ((r.body?['data'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
        } else {
          _erro = 'Falha ao carregar os preços (HTTP ${r.statusCode}).';
        }
      });
    } catch (e, st) {
      AppLogger.i.error('Preços por serviço: falha ao carregar: $e', st);
      if (!mounted) return;
      setState(() {
        _carregando = false;
        _erro = 'Sem conexão com o servidor.';
      });
    }
  }

  Future<void> _salvar(Map<String, dynamic> servico, Map<String, dynamic> alteracao) async {
    try {
      final r = await _rede.putRequest(
          ApiLinks.servicoPreco(servico['id'] as int), alteracao,
          enriquecerCorpo: false);
      if (!mounted) return;
      if (r.isSuccess) {
        SnackbarUtils.showSuccess(context, '${servico['nome']} atualizado.');
        await _carregar();
      } else {
        AppLogger.i.warn('Preços por serviço: PUT ${servico['codigo']} HTTP ${r.statusCode}');
        SnackbarUtils.showError(
            context, '${r.body?['message'] ?? 'Falha ao salvar (HTTP ${r.statusCode}).'}');
      }
    } catch (e, st) {
      AppLogger.i.error('Preços por serviço: falha ao salvar: $e', st);
      if (mounted) SnackbarUtils.showError(context, 'Sem conexão com o servidor.');
    }
  }

  Future<void> _editar(Map<String, dynamic> servico) async {
    final controle = TextEditingController(
        text: formatarPreco(servico['preco'] as num? ?? 0).substring(3));
    final form = GlobalKey<FormState>();
    final preco = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${servico['nome']}'),
        content: Form(
          key: form,
          child: TextFormField(
            key: const Key('preco_campo'),
            controller: controle,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: 'Preço em R\$', helperText: '${servico['unidade']}'),
            validator: (v) =>
                lerPreco(v ?? '') == null ? 'Informe um valor como 0,35' : null,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            key: const Key('preco_salvar'),
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(ctx, lerPreco(controle.text));
              }
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (preco != null) await _salvar(servico, {'preco': preco});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Preços por serviço'),
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: _carregar)],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? GenericErrorWidget(message: _erro!, onRetry: _carregar)
              : ListView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  children: [
                    const Text('1 crédito = R\$ 1,00. Valor debitado a cada documento emitido.'),
                    const SizedBox(height: AppSpacing.md),
                    for (final s in _servicos)
                      Card(
                        child: ListTile(
                          key: Key('servico_${s['codigo']}'),
                          title: Text('${s['nome']}'),
                          subtitle: Text('${formatarPreco(s['preco'] as num? ?? 0)} ${s['unidade']}'),
                          onTap: () => _editar(s),
                          trailing: Switch(
                            key: Key('ativo_${s['codigo']}'),
                            value: s['ativo'] == true,
                            onChanged: (v) => _salvar(s, {'ativo': v}),
                          ),
                        ),
                      ),
                  ],
                ),
    );
  }
}
