import 'dart:convert';
import 'package:trilhas_locais/persistent_trails.dart';
import 'package:trilhas_locais/pace.dart';

void check(bool condition, String explanation) {
  if (!condition) throw StateError('Teste falhou: $explanation');
}

void invalid(void Function() operation) {
  try {
    operation();
  } on ArgumentError {
    return;
  }
  throw StateError('Esperado erro de argumento');
}

TrailCatalog catalog() => TrailCatalog([
  Trail(id: 'curta', name: 'Caminhada curta', kilometers: 2, difficulty: Difficulty.facil),
  Trail(id: 'media', name: 'Caminhada media', kilometers: 5, difficulty: Difficulty.facil),
  Trail(id: 'longa', name: 'Caminhada longa', kilometers: 8, difficulty: Difficulty.moderada),
]);

void main() {
  final source = catalog();
  final suggestions = TrailTimePlanner.plan(source, availableMinutes: 90);
  check(suggestions.length == 2, '90 minutos excluem 8 km a 4 km/h');
  check(suggestions.map((e) => e.trail.id).join(',') == 'curta,media',
    'ordem por tempo estimado');
  check(suggestions.first.estimatedMinutes == 30, '2 km a 4 km/h = 30 min');
  check(suggestions.last.estimatedMinutes == 75, '5 km a 4 km/h = 75 min');

  final tied = TrailCatalog([
    ...source.trails,
    Trail(id: 'a-empate', name: 'Outro percurso', kilometers: 5,
        difficulty: Difficulty.facil),
  ]);
  final longest = TrailTimePlanner.plan(tied,
      availableMinutes: 90, reserveMinutes: 15, longestFirst: true);
  check(longest.map((e) => e.trail.id).join(',') == 'a-empate,media,curta',
      'ordem decrescente com empate por ID e exclusão pelo orçamento');
  final page = jsonDecode(TrailTimePlanner.report(tied, availableMinutes: 90,
      reserveMinutes: 15, longestFirst: true, offset: 1, limit: 1,
      showTimeBalance: true)) as List;
  check(page.single['id'] == 'media' && page.single['saldo_min'] == 0,
      'ordena antes de paginar e preserva o saldo');

  final withReserve = TrailTimePlanner.plan(source,
      availableMinutes: 90, reserveMinutes: 20);
  check(withReserve.single.trail.id == 'curta', 'reserva filtra caminhada');
  check(withReserve.single.estimatedMinutes == 30, 'reserva não aumenta a estimativa');
  final exact = TrailTimePlanner.plan(source,
      availableMinutes: 90, reserveMinutes: 15);
  check(exact.last.estimatedMinutes == 75, 'aceita limite exato de caminhada');
  check(TrailTimePlanner.plan(source,
      availableMinutes: 90, reserveMinutes: 90).isEmpty, 'reserva integral');
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 90, reserveMinutes: -1));
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 90, reserveMinutes: 91));

  final fast = TrailTimePlanner.plan(source, availableMinutes: 90, speedKmH: 6);
  check(fast.length == 3, '8 km a 6 km/h cabem em 90 min');
  check(fast.last.estimatedMinutes == 80, '8 km a 6 km/h = 80 min');

  final marked = source.withFavorite('media', true);
  final filtered = TrailTimePlanner.plan(
    marked, availableMinutes: 90,
    difficulty: Difficulty.facil, favoritesOnly: true,
  );
  check(filtered.length == 1 && filtered.single.trail.id == 'media',
    'respeita favorito e dificuldade');
  check(filtered.single.favorite, 'preserva atributo de favorito');
  check(source.favorites.isEmpty, 'nao modifica catalogo de origem');

  final match = TrailTimePlanner.plan(marked, availableMinutes: 90,
      favoritesOnly: true, search: '  MÉDIA  ');
  check(match.single.trail.id == 'media', 'busca ignora caixa e acento');
  check(TrailTimePlanner.plan(marked, availableMinutes: 90,
      favoritesOnly: true, search: 'curta').isEmpty, 'combina com favoritas');
  check(source.find(search: 'ME\u0301DIA').single.id == 'media',
      'busca ignora acento em forma decomposta');
  check(source.find(search: 'LONGA', maxKilometers: 5).isEmpty,
      'busca não ignora limite de distância');
  invalid(() => source.find(search: '  '));
  invalid(() => source.find(search: List.filled(121, 'a').join()));

  final decoded = jsonDecode(TrailTimePlanner.report(
    marked, availableMinutes: 90, reserveMinutes: 60, maxKilometers: 3,
  ));
  check(decoded is List && decoded.length == 1, 'JSON filtra distancia');
  check(decoded[0]['tempo_estimado_min'] == 30, 'JSON inclui tempo');

  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 0));
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 721));
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 90, speedKmH: 0));
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 90, speedKmH: double.nan));
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 90, maxKilometers: -1));
  invalid(() => TrailTimePlanner.estimateMinutes(-2));
  check(TrailTimePlanner.estimateMinutes(0.1, speedKmH: 4) == 2,
    'arredonda minutos para cima');
  check(TrailTimePlanner.estimateMinutes(1.05, speedKmH: 3) == 21,
    'fronteira decimal de 21 minutos nao sobe para 22');
  check(TrailTimePlanner.estimateMinutes(1.0500000001, speedKmH: 3) == 22,
    'fracao real acima do minuto ainda arredonda para cima');
  final boundary = TrailCatalog([
    Trail(id: 'limite', name: 'Percurso no limite', kilometers: 1.05,
        difficulty: Difficulty.facil),
  ]);
  check(TrailTimePlanner.plan(boundary, availableMinutes: 26,
      reserveMinutes: 5, speedKmH: 3).single.trail.id == 'limite',
    'percurso no limite cabe com a pausa reservada');
  check(TrailTimePlanner.estimateMinutes(0.1, roundTrip: true) == 3,
      'dobra a distancia antes de arredondar');
  check(TrailTimePlanner.estimateMinutes(500, speedKmH: 12, roundTrip: true)
      == 5000, 'valida 500 km cadastrados, nao a distancia dobrada');
  invalid(() => TrailTimePlanner.estimateMinutes(500.01, roundTrip: true));
  final range = TrailTimePlanner.plan(source, availableMinutes: 90,
      reserveMinutes: 15, minimumWalkingMinutes: 75);
  check(range.single.trail.id == 'media', 'limites mínimo e máximo inclusivos');
  check(TrailTimePlanner.plan(source, availableMinutes: 90,
      minimumWalkingMinutes: 76).isEmpty, 'nenhuma duração dentro da faixa');
  check(TrailTimePlanner.plan(source, availableMinutes: 90,
      minimumWalkingMinutes: 60, roundTrip: true).single.trail.id == 'curta',
      'mínimo considera duração de ida e volta');
  final rangeCount = jsonDecode(TrailTimePlanner.report(source,
      availableMinutes: 90, minimumWalkingMinutes: 60, countOnly: true)) as Map;
  check(rangeCount['total'] == 1, 'agrega após aplicar limite mínimo');
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 90,
      minimumWalkingMinutes: -1));
  invalid(() => TrailTimePlanner.plan(source, availableMinutes: 90,
      reserveMinutes: 20, minimumWalkingMinutes: 71));
  final aggregate = jsonDecode(TrailTimePlanner.report(marked, availableMinutes: 90,
      reserveMinutes: 15, summaryOnly: true)) as Map;
  check(aggregate['total'] == 2 && aggregate['favoritas'] == 1 &&
      aggregate['nao_favoritas'] == 1 && aggregate['por_dificuldade']['facil'] == 2,
      'resumo considera orçamento e pausa antes de agregar');
  invalid(() => TrailTimePlanner.report(source, availableMinutes: 90,
      summaryOnly: true, showTimeBalance: true));
  invalid(() => TrailTimePlanner.report(source, availableMinutes: 90, limit: 0));
  invalid(() => TrailTimePlanner.report(source, availableMinutes: 90, countOnly: true, offset: 1));
  invalid(() => TrailTimePlanner.report(source, availableMinutes: 90, limit: 1001));
  final bandCatalog = TrailCatalog([for (final minutes in [30, 31, 60, 61, 120, 121])
    Trail(id: 'band-$minutes', name: 'Fictícia $minutes',
          kilometers: minutes / 15, difficulty: Difficulty.facil)]);
  final bandReport = jsonDecode(TrailTimePlanner.report(bandCatalog,
      availableMinutes: 121, timeBandsOnly: true)) as Map;
  check(bandReport['total'] == 6 && bandReport['ate_30_min'] == 1 &&
      bandReport['de_31_a_60_min'] == 2 && bandReport['de_61_a_120_min'] == 2 &&
      bandReport['acima_120_min'] == 1, 'faixas incluem fronteiras sem sobreposição');
  invalid(() => TrailTimePlanner.report(bandCatalog, availableMinutes: 121,
      timeBandsOnly: true, summaryOnly: true));
  invalid(() => TrailTimePlanner.report(bandCatalog, availableMinutes: 121,
      timeBandsOnly: true, longestFirst: true));
  print('PASS: time budget, speed, filters, favorites, immutable output, argument validation');
}
