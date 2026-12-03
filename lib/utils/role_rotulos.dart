/// Itens do seletor de roles. Nomes repetidos ganham a chave para dar para diferenciar.
List<Map<String, dynamic>> rotularRoles(List<dynamic> dados) {
  final vezes = <String, int>{};
  for (final r in dados) {
    final nome = '${r['description'] ?? ''}'.trim().toLowerCase();
    vezes[nome] = (vezes[nome] ?? 0) + 1;
  }
  final saida = <Map<String, dynamic>>[
    for (final r in dados)
      {
        'id': r['id'],
        'description': vezes['${r['description'] ?? ''}'.trim().toLowerCase()]! > 1
            ? '${r['description'] ?? ''} (${r['key']})'
            : '${r['description'] ?? ''}',
      }
  ];
  return saida..sort((a, b) => '${a['description']}'.toLowerCase().compareTo('${b['description']}'.toLowerCase()));
}
