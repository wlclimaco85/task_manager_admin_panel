import 'package:flutter/material.dart';

import '../../config/api_links.dart';
import '../../core/theme/app_theme.dart';
import '../../services/network_caller.dart';
import '../../utils/app_logger.dart';
import '../../utils/snackbar_utils.dart';
import '../../widgets/generic_error_widget.dart';
import 'servico_preco_screen.dart';

/// Valor de um lancamento manual: aceita sinal ("-10,50" estorna); null quando invalido ou zero.
double? lerLancamento(String texto) {
  var t = texto.trim();
  final negativo = t.startsWith('-');
  if (negativo) t = t.substring(1);
  // "1.500" sem virgula e' milhar, nao 1,50.
  if (RegExp(r'^[0-9]{1,3}([.][0-9]{3})+$').hasMatch(t)) t = t.replaceAll('.', '');
  final v = lerPreco(t);
  if (v == null || v == 0 || double.parse(v.toStringAsFixed(2)) != v) return null;
  return negativo ? -v : v;
}

/// "R$ 1,50" ou "- R$ 1,50".
String formatarSaldo(num v) => v < 0 ? '- ${formatarPreco(-v)}' : formatarPreco(v);

/// Carteiras de credito das empresas do Emitai: saldo, extrato e lancamento manual.
class CarteirasScreen extends StatefulWidget {
  final NetworkCaller? networkCaller;
  const CarteirasScreen({super.key, this.networkCaller});

  @override
  State<CarteirasScreen> createState() => _CarteirasScreenState();
}

class _CarteirasScreenState extends State<CarteirasScreen> {
  late final NetworkCaller _rede = widget.networkCaller ?? NetworkCaller();
  bool _carregando = true;
  String? _erro;
  List<Map<String, dynamic>> _carteiras = const [];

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
      final r = await _rede.getRequest(ApiLinks.creditoCarteiras);
      if (!mounted) return;
      setState(() {
        _carregando = false;
        if (r.isSuccess) {
          _carteiras = ((r.body?['data'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
        } else {
          _erro = 'Falha ao carregar as carteiras (HTTP ${r.statusCode}).';
        }
      });
    } catch (e, st) {
      AppLogger.i.error('Carteiras: falha ao carregar: $e', st);
      if (!mounted) return;
      setState(() {
        _carregando = false;
        _erro = 'Sem conexão com o servidor.';
      });
    }
  }

  Future<void> _abrir(Map<String, dynamic> carteira) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CarteiraDetalheScreen(
        empresaId: carteira['empresaId'] as int,
        empresa: '${carteira['empresa'] ?? carteira['empresaId']}',
        networkCaller: _rede,
      ),
    ));
    if (mounted) await _carregar();
  }

  /// Passa a cobrar uma empresa que ainda não tem carteira.
  Future<void> _abrirNova() async {
    final id = TextEditingController();
    final empresaId = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Abrir carteira'),
        content: TextField(
          key: const Key('abrir_empresa_id'),
          controller: id,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
              labelText: 'Código da empresa',
              helperText: 'Ela passa a pagar por documento emitido'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            key: const Key('abrir_confirmar'),
            onPressed: () => Navigator.pop(ctx, int.tryParse(id.text.trim())),
            child: const Text('Abrir'),
          ),
        ],
      ),
    );
    if (empresaId == null || !mounted) return;
    try {
      // mostra nome e CNPJ: um dígito errado passaria a cobrar outra empresa
      final dados = await _rede.getRequest(ApiLinks.creditoCarteira(empresaId));
      if (!mounted) return;
      final nome = dados.body?['empresa'];
      if (!dados.isSuccess || nome == null) {
        SnackbarUtils.showError(context, 'Empresa $empresaId não encontrada.');
        return;
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Confirmar empresa'),
          content: Text('Passar a cobrar $nome (CNPJ ${dados.body?['cnpj'] ?? '-'}) '
              'por documento emitido?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            ElevatedButton(
                key: const Key('abrir_cobrar'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Cobrar')),
          ],
        ),
      );
      if (ok != true) return;
      final r = await _rede.postRequest(ApiLinks.creditoCarteira(empresaId), const {});
      if (!mounted) return;
      if (r.isSuccess) {
        await _carregar();
      } else {
        AppLogger.i.warn('Carteira $empresaId: abertura HTTP ${r.statusCode}');
        SnackbarUtils.showError(
            context, '${r.body?['message'] ?? 'Falha ao abrir (HTTP ${r.statusCode}).'}');
      }
    } catch (e, st) {
      AppLogger.i.error('Carteira $empresaId: falha ao abrir: $e', st);
      if (mounted) SnackbarUtils.showError(context, 'Sem conexão com o servidor.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('abrir_carteira'),
        onPressed: _abrirNova,
        icon: const Icon(Icons.add_card),
        label: const Text('Abrir carteira'),
      ),
      appBar: AppBar(
        title: const Text('Carteiras de crédito'),
        actions: [IconButton(icon: const Icon(Icons.refresh), tooltip: 'Atualizar', onPressed: _carregar)],
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? GenericErrorWidget(message: _erro!, onRetry: _carregar)
              : _carteiras.isEmpty
                  ? const Center(child: Text('Nenhuma empresa cadastrada pelo Emitaí ainda.'))
                  : ListView(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      children: [
                        for (final c in _carteiras)
                          Card(
                            child: ListTile(
                              key: Key('carteira_${c['empresaId']}'),
                              title: Text('${c['empresa'] ?? 'Empresa ${c['empresaId']}'}'),
                              subtitle: Text('${c['cnpj'] ?? ''}'),
                              trailing: Text(formatarSaldo(c['saldo'] as num? ?? 0)),
                              onTap: () => _abrir(c),
                            ),
                          ),
                      ],
                    ),
    );
  }
}

class CarteiraDetalheScreen extends StatefulWidget {
  final int empresaId;
  final String empresa;
  final NetworkCaller networkCaller;
  const CarteiraDetalheScreen(
      {super.key, required this.empresaId, required this.empresa, required this.networkCaller});

  @override
  State<CarteiraDetalheScreen> createState() => _CarteiraDetalheScreenState();
}

class _CarteiraDetalheScreenState extends State<CarteiraDetalheScreen> {
  bool _carregando = true;
  String? _erro;
  num _saldo = 0;
  bool _enviando = false;
  // lançamento que falhou: repetir o mesmo reaproveita a chave e o servidor não duplica,
  // mesmo depois de sair da tela e voltar
  static final Map<int, Map<String, dynamic>> _pendentes = {};
  List<Map<String, dynamic>> _movimentos = const [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final r = await widget.networkCaller.getRequest(ApiLinks.creditoCarteira(widget.empresaId));
      if (!mounted) return;
      setState(() {
        _carregando = false;
        if (r.isSuccess) {
          _saldo = r.body?['saldo'] as num? ?? 0;
          _movimentos = ((r.body?['movimentos'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList();
          _esquecerGravado();
        } else {
          _erro = 'Falha ao carregar o extrato (HTTP ${r.statusCode}).';
        }
      });
    } catch (e, st) {
      AppLogger.i.error('Carteira ${widget.empresaId}: falha ao carregar: $e', st);
      if (!mounted) return;
      setState(() {
        _carregando = false;
        _erro = 'Sem conexão com o servidor.';
      });
    }
  }

  /// Lancamento que deu erro mas aparece no extrato foi gravado: o proximo igual e' outro.
  void _esquecerGravado() {
    final chave = _pendentes[widget.empresaId]?['chave'];
    if (chave != null && _movimentos.any((m) => m['referencia'] == 'MANUAL:$chave')) {
      _pendentes.remove(widget.empresaId);
    }
  }

  /// Relê o extrato antes de avisar: o lançamento pode ter sido gravado apesar do erro.
  Future<void> _aposFalha(String mensagem) async {
    final enviado = _pendentes[widget.empresaId]?['chave'];
    await _carregar();
    if (!mounted) return;
    if (enviado != null && !_pendentes.containsKey(widget.empresaId)) {
      SnackbarUtils.showSuccess(context, 'O lançamento foi gravado. Não lance de novo.');
    } else {
      SnackbarUtils.showError(context, mensagem);
    }
  }

  Future<void> _lancar() async {
    if (_enviando) return;
    final valor = TextEditingController();
    final motivo = TextEditingController();
    final form = GlobalKey<FormState>();
    final corpo = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Lançar crédito'),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                key: const Key('lancamento_valor'),
                controller: valor,
                autofocus: true,
                decoration: const InputDecoration(
                    labelText: 'Valor em R\$', helperText: 'Use sinal de menos para estornar'),
                validator: (v) => lerLancamento(v ?? '') == null ? 'Informe um valor como 50,00' : null,
              ),
              TextFormField(
                key: const Key('lancamento_motivo'),
                controller: motivo,
                maxLength: 200,
                decoration: const InputDecoration(labelText: 'Motivo'),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o motivo' : null,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            key: const Key('lancamento_confirmar'),
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(ctx, {'valor': lerLancamento(valor.text), 'descricao': motivo.text.trim()});
              }
            },
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (corpo == null) return;
    final pendente = _pendentes[widget.empresaId];
    final repetido = pendente != null &&
        pendente['valor'] == corpo['valor'] &&
        pendente['descricao'] == corpo['descricao'];
    corpo['chave'] = repetido ? pendente['chave'] : '${DateTime.now().microsecondsSinceEpoch}';
    _pendentes[widget.empresaId] = corpo;
    setState(() => _enviando = true);
    try {
      final r = await widget.networkCaller.postRequest(
          ApiLinks.creditoLancamento(widget.empresaId), corpo);
      if (!mounted) return;
      if (r.isSuccess) {
        _pendentes.remove(widget.empresaId);
        SnackbarUtils.showSuccess(context, 'Lançamento gravado.');
        await _carregar();
      } else {
        AppLogger.i.warn('Carteira ${widget.empresaId}: lançamento HTTP ${r.statusCode}');
        await _aposFalha('${r.body?['message'] ?? 'Falha ao lançar (HTTP ${r.statusCode}).'}');
      }
    } catch (e, st) {
      AppLogger.i.error('Carteira ${widget.empresaId}: falha ao lançar: $e', st);
      if (mounted) {
        await _aposFalha('Sem conexão com o servidor.');
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// Reserva presa (documento sem resposta do órgão): o dono confirma a cobrança ou devolve.
  Future<void> _resolver(Map<String, dynamic> m) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Resolver reserva'),
        content: Text('${m['descricao'] ?? m['referencia'] ?? m['servico']}: confira no órgão se o documento '
            'foi autorizado antes de decidir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(
              key: const Key('reserva_devolver'),
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Devolver crédito')),
          ElevatedButton(
              key: const Key('reserva_confirmar'),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar cobrança')),
        ],
      ),
    );
    if (confirmar == null) return;
    try {
      final r = await widget.networkCaller
          .postRequest(ApiLinks.creditoResolver(m['id'] as int), {'confirmar': confirmar});
      if (!mounted) return;
      if (!r.isSuccess) {
        AppLogger.i.warn('Reserva ${m['id']}: HTTP ${r.statusCode}');
        SnackbarUtils.showError(
            context, '${r.body?['message'] ?? 'Falha ao resolver (HTTP ${r.statusCode}).'}');
      }
      await _carregar();
    } catch (e, st) {
      AppLogger.i.error('Reserva ${m['id']}: falha ao resolver: $e', st);
      if (mounted) SnackbarUtils.showError(context, 'Sem conexão com o servidor.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.empresa)),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('lancar_credito'),
        onPressed: _enviando ? null : _lancar,
        icon: const Icon(Icons.add),
        label: const Text('Lançar crédito'),
      ),
      body: _carregando
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? GenericErrorWidget(message: _erro!, onRetry: _carregar)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 96),
                  children: [
                    Text('Saldo: ${formatarSaldo(_saldo)}',
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: AppSpacing.md),
                    if (_movimentos.isEmpty) const Text('Sem lançamentos.'),
                    for (final m in _movimentos)
                      Card(
                        child: ListTile(
                          title: Text('${m['descricao'] ?? m['referencia'] ?? m['servico']}'),
                          subtitle: Text('${m['status']} · ${'${m['criadoEm']}'.split('.').first.replaceAll('T', ' ')}'),
                          trailing: Text(formatarSaldo(m['valor'] as num? ?? 0)),
                          onTap: m['status'] == 'RESERVADO' ? () => _resolver(m) : null,
                        ),
                      ),
                  ],
                ),
    );
  }
}
