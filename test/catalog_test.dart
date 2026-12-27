import 'dart:convert';

import 'package:trilhas_locais/persistent_trails.dart';

void check(bool condition, String description) {
  if (!condition) throw StateError('Teste falhou: $description');
}

void fails(void Function() action) {
  try {
    action();
  } on ArgumentError {
    return;
  } on FormatException {
    return;
  }
  throw StateError('Era esperado erro de validacao');
}

void main() {
  final catalog = TrailCatalog([
    Trail(id: 'longo', name: 'Percurso demonstrativo longo', kilometers: 7.2, difficulty: Difficulty.moderada),
    Trail(id: 'curto', name: 'Percurso demonstrativo curto', kilometers: 4.5, difficulty: Difficulty.facil),
    Trail(id: 'medio', name: 'Percurso demonstrativo medio', kilometers: 5.0, difficulty: Difficulty.facil),
  ]);

  check(catalog.find(maxKilometers: 5).length == 2, '5 km deve excluir 7.2 km');
  check(catalog.find(maxKilometers: 5).every((trail) => trail.kilometers <= 5), 'distancias validas');
  check(catalog.find(difficulty: Difficulty.facil).length == 2, 'filtro de dificuldade');
  check(catalog.find().first.id == 'curto', 'ordenar por distancia');

  final marked = catalog.withFavorite('medio', true);
  check(marked.find(favoritesOnly: true).single.id == 'medio', 'favoritos');
  check(catalog.find(favoritesOnly: true).isEmpty, 'imutabilidade');
  check(marked.withFavorite('medio', false).favorites.isEmpty, 'remover favorito');

  fails(() => catalog.withFavorite('desconhecido', true));
  fails(() => catalog.find(maxKilometers: -1));
  fails(() => TrailCatalog([catalog.trails[0], catalog.trails[0]]));
  fails(() => Trail(id: 'x', name: 'Ruim', kilometers: double.nan, difficulty: Difficulty.facil));
  fails(() => Trail.fromJson({'id': 'x', 'nome': 'x', 'distancia_km': 2, 'dificuldade': 'invalida'}));
  check(marked.report(favoritesOnly: true).contains('"favorita": true'), 'relatorio preserva favorito');
  fails(() => Trail(
    id: 'control', name: 'Trilha\nFalsa', kilometers: 2, difficulty: Difficulty.facil,
  ));
  for (final title in ['\u200b', '\u2060\u00ad', '\u0301\ufe0f', ' \u200d ']) {
    fails(() => Trail(id: 'blank', name: title, kilometers: 2,
        difficulty: Difficulty.facil));
  }
  for (final title in ['A\u0301', 'مسار', '👩‍💻', '123', '¡!']) {
    check(Trail(id: 'visible', name: title, kilometers: 2,
        difficulty: Difficulty.facil).name == title, 'titulo visivel preservado');
  }
  check(Trail(id: 'ok', name: 'Trilha São José', kilometers: 2,
      difficulty: Difficulty.facil).name == 'Trilha São José', 'valid Portuguese title');

  fails(() => catalog.find(maxKilometers: 501));
  final many = List.generate(10001, (index) => Trail(
    id: 'trail-$index', name: 'Trilha $index', kilometers: 1,
    difficulty: Difficulty.facil,
  ));
  fails(() => TrailCatalog(many));
  final sample = many.take(6000).toList();
  final all = sample.map((trail) => trail.id).toSet();
  final indexed = TrailCatalog(sample, favorites: all);
  check(indexed.find(favoritesOnly: true).length == 6000, 'todos os favoritos válidos');
  final without = indexed.withFavorite(sample.last.id, false);
  check(without.favorites.length == 5999 && indexed.favorites.length == 6000,
    'remoção não afeta catálogo original');
  fails(() => TrailCatalog(sample, favorites: {...all, 'inexistente'}));

  check(catalog.find(maxKilometers: 500).length == 3, 'max boundary');

  final tiedTrails = ['c', 'a', 'b'].map((id) => Trail(
    id: id, name: 'Percurso fictício', kilometers: 4, difficulty: Difficulty.facil,
  )).toList();
  for (final input in [tiedTrails, tiedTrails.reversed.toList()]) {
    final tied = TrailCatalog(input);
    final pages = List.generate(3, (offset) =>
      (jsonDecode(tied.report(offset: offset, limit: 1)) as List).single['id']);
    check(pages.join(',') == 'a,b,c', 'empates de distância e nome usam ID antes da paginação');
  }

  final summary = jsonDecode(marked.report(summaryOnly: true)) as Map;
  check(summary['total'] == 3 && summary['favoritas'] == 1 &&
      summary['nao_favoritas'] == 2 && summary['por_dificuldade']['facil'] == 2 &&
      summary['por_dificuldade']['moderada'] == 1 &&
      summary['por_dificuldade']['dificil'] == 0, 'resumo agrega sem detalhes');
  final empty = jsonDecode(marked.report(summaryOnly: true, search: 'nenhum')) as Map;
  check(empty['total'] == 0 && empty['favoritas'] == 0 &&
      (empty['por_dificuldade'] as Map).values.every((v) => v == 0),
      'resumo vazio mantém categorias');
  fails(() => catalog.report(countOnly: true, summaryOnly: true));
  fails(() => catalog.report(summaryOnly: true, limit: 1));
  // Library callers deserve the same pagination restrictions as CLI users.
  fails(() => catalog.report(limit: 0));
  fails(() => catalog.report(offset: -1));
  fails(() => catalog.report(countOnly: true, limit: 1));
  fails(() => catalog.report(limit: 1001));

  print('PASS: distance, difficulty, favorites, ordering, validation and JSON report');
}
