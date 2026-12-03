import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:task_manager_admin_panel/screens/precos/servico_preco_screen.dart';
import 'package:task_manager_admin_panel/services/network_caller.dart';

void main() {
  test('lerPreco aceita formato brasileiro e recusa invalidos', () {
    expect(lerPreco('0,35'), 0.35);
    expect(lerPreco('1.234,5'), 1234.5);
    expect(lerPreco('0.0001'), 0.0001);
    for (final ruim in ['', '-1', 'abc', '0,00001', '1000000']) {
      expect(lerPreco(ruim), isNull, reason: ruim);
    }
    expect(formatarPreco(0.35), 'R\$ 0,35');
    expect(formatarPreco(0.0125), 'R\$ 0,0125');
  });

  testWidgets('lista os precos e salva o novo valor so com o campo preco', (t) async {
    final enviados = <String>[];
    final cliente = MockClient((req) async {
      if (req.method == 'PUT') {
        enviados.add(req.body);
        return http.Response('{}', 200);
      }
      return http.Response(
          jsonEncode([
            {'id': 1, 'codigo': 'NFE', 'nome': 'NF-e', 'unidade': 'por nota', 'preco': 0.5, 'ativo': true}
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
    await t.pumpWidget(MaterialApp(home: ServicoPrecoScreen(networkCaller: NetworkCaller(client: cliente))));
    await t.pumpAndSettle();

    expect(find.text('R\$ 0,50 por nota'), findsOneWidget);
    await t.tap(find.byKey(const Key('servico_NFE')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('preco_campo')), '0,35');
    await t.tap(find.byKey(const Key('preco_salvar')));
    await t.pumpAndSettle();

    expect(enviados, ['{"preco":0.35}']);
  });

  testWidgets('erro do servidor aparece com opcao de tentar de novo, no celular', (t) async {
    t.view.physicalSize = const Size(375, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final cliente = MockClient((_) async => http.Response('', 500));
    await t.pumpWidget(MaterialApp(home: ServicoPrecoScreen(networkCaller: NetworkCaller(client: cliente))));
    await t.pumpAndSettle();

    expect(find.text('Falha ao carregar os preços (HTTP 500).'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
