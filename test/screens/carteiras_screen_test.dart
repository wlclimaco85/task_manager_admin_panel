import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:task_manager_admin_panel/screens/precos/carteiras_screen.dart';
import 'package:task_manager_admin_panel/services/network_caller.dart';

http.Response _json(Object corpo) => http.Response(jsonEncode(corpo), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  test('lerLancamento aceita estorno e recusa zero ou 3 casas', () {
    expect(lerLancamento('50,00'), 50);    expect(lerLancamento('1.500'), 1500);
    expect(lerLancamento('-10,5'), -10.5);
    for (final ruim in ['', '0', 'abc', '1,005', '--1']) {
      expect(lerLancamento(ruim), isNull, reason: ruim);
    }
    expect(formatarSaldo(-0.3), '- R\$ 0,30');
  });

  testWidgets('abre a carteira e lanca credito com motivo, no celular', (t) async {
    t.view.physicalSize = const Size(375, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final enviados = <Map<String, dynamic>>[];
    final cliente = MockClient((req) async {
      if (req.method == 'POST') {
        enviados.add(jsonDecode(req.body) as Map<String, dynamic>);
        return _json({});
      }
      if (req.url.path.endsWith('/carteiras')) {
        return _json([
          {'empresaId': 7, 'empresa': 'Loja Boa', 'cnpj': '1', 'saldo': 10}
        ]);
      }
      return _json({'saldo': 10, 'movimentos': []});
    });
    await t.pumpWidget(MaterialApp(home: CarteirasScreen(networkCaller: NetworkCaller(client: cliente))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('carteira_7')));
    await t.pumpAndSettle();
    expect(find.text('Saldo: R\$ 10,00'), findsOneWidget);

    await t.tap(find.byKey(const Key('lancar_credito')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('lancamento_valor')), '50,00');
    await t.enterText(find.byKey(const Key('lancamento_motivo')), 'Pix recebido');
    await t.tap(find.byKey(const Key('lancamento_confirmar')));
    await t.pumpAndSettle();

    expect(enviados.single['valor'], 50);
    expect(enviados.single['descricao'], 'Pix recebido');
    expect(enviados.single['chave'], isNotEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('reserva presa pode ser devolvida pelo dono', (t) async {
    final enviados = <String>[];
    final cliente = MockClient((req) async {
      if (req.method == 'POST') {
        enviados.add('${req.url.path} ${req.body}');
        return _json({});
      }
      return _json({
        'saldo': 9,
        'movimentos': [
          {'id': 3, 'status': 'RESERVADO', 'referencia': 'NFE:1', 'valor': -1}
        ]
      });
    });
    await t.pumpWidget(MaterialApp(
        home: CarteiraDetalheScreen(
            empresaId: 7, empresa: 'Loja Boa', networkCaller: NetworkCaller(client: cliente))));
    await t.pumpAndSettle();
    await t.tap(find.text('NFE:1'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('reserva_devolver')));
    await t.pumpAndSettle();

    expect(enviados.single, endsWith('/api/credito/movimentos/3/resolver {"confirmar":false}'));
  });

  testWidgets('abrir carteira confirma o nome da empresa antes de cobrar', (t) async {
    final posts = <String>[];
    final cliente = MockClient((req) async {
      if (req.method == 'POST') posts.add(req.url.path);
      if (req.url.path.endsWith('/carteiras')) return _json([]);
      return _json({'empresa': 'Loja Boa', 'cnpj': '123', 'saldo': 0, 'movimentos': []});
    });
    await t.pumpWidget(MaterialApp(home: CarteirasScreen(networkCaller: NetworkCaller(client: cliente))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('abrir_carteira')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('abrir_empresa_id')), '7');
    await t.tap(find.byKey(const Key('abrir_confirmar')));
    await t.pumpAndSettle();
    expect(find.textContaining('Loja Boa'), findsOneWidget);
    expect(posts, isEmpty);
    await t.tap(find.byKey(const Key('abrir_cobrar')));
    await t.pumpAndSettle();
    expect(posts.single, endsWith('/api/credito/carteiras/7'));
  });

  testWidgets('lancamento que falhou mas gravou nao reaproveita a chave', (t) async {
    final chaves = <String>[];
    final cliente = MockClient((req) async {
      if (req.method == 'POST') {
        chaves.add((jsonDecode(req.body) as Map)['chave'] as String);
        return http.Response('{}', 500);
      }
      return _json({
        'saldo': 1,
        'movimentos': [
          for (final c in chaves) {'id': 1, 'status': 'CONFIRMADO', 'referencia': 'MANUAL:$c', 'valor': 5}
        ]
      });
    });
    await t.pumpWidget(MaterialApp(
        home: CarteiraDetalheScreen(
            empresaId: 8, empresa: 'Outra', networkCaller: NetworkCaller(client: cliente))));
    await t.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const Key('lancar_credito')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('lancamento_valor')), '5');
      await t.enterText(find.byKey(const Key('lancamento_motivo')), 'Pix');
      await t.tap(find.byKey(const Key('lancamento_confirmar')));
      await t.pumpAndSettle(const Duration(seconds: 6));
    }
    expect(chaves.toSet(), hasLength(2));
    expect(find.textContaining('foi gravado'), findsWidgets);
  });
}
