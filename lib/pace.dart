import 'dart:convert';
import 'persistent_trails.dart';

/// Time estimates are arithmetic only: no GPS, elevation or safety assessment.
class TrailEstimate {
  final Trail trail;
  final int estimatedMinutes;
  final bool favorite;

  const TrailEstimate({
    required this.trail,
    required this.estimatedMinutes,
    required this.favorite,
  });

  Map<String, Object> toJson({bool includeNotes = true}) => {
    ...trail.toJson(favorite: favorite, includeNotes: includeNotes),
    'tempo_estimado_min': estimatedMinutes,
  };
}

class TrailTimePlanner {
  static int estimateMinutes(double kilometers, {
    double speedKmH = 4,
    bool roundTrip = false,
  }) {
    if (!kilometers.isFinite || kilometers <= 0 || kilometers > 500) {
      throw ArgumentError('Distancia precisa estar entre 0 e 500 km');
    }
    if (!speedKmH.isFinite || speedKmH < 1 || speedKmH > 12) {
      throw ArgumentError('Ritmo deve estar entre 1 e 12 km/h');
    }
    final walkingKilometers = roundTrip ? kilometers * 2 : kilometers;
    final minutes = walkingKilometers * 60 / speedKmH;
    final nearest = minutes.round();
    // Allow only floating-point rounding noise at an integer boundary.
    const relativeTolerance = 4 * 2.220446049250313e-16;
    if (nearest > 0 && (minutes - nearest).abs() <= minutes * relativeTolerance) {
      return nearest;
    }
    return minutes.ceil();
  }

  static List<TrailEstimate> plan(
    TrailCatalog catalog, {
    required int availableMinutes,
    int reserveMinutes = 0,
    bool roundTrip = false,
    bool longestFirst = false,
    double speedKmH = 4,
    double? minKilometers,
    double? maxKilometers,
    Difficulty? difficulty,
    bool favoritesOnly = false,
    String? search,
  }) {
    if (availableMinutes < 1 || availableMinutes > 720) {
      throw ArgumentError('Tempo disponivel deve estar entre 1 e 720 minutos');
    }
    if (!speedKmH.isFinite || speedKmH < 1 || speedKmH > 12) {
      throw ArgumentError('Ritmo deve estar entre 1 e 12 km/h');
    }
    if (reserveMinutes < 0 || reserveMinutes > availableMinutes) {
      throw ArgumentError('Pausa deve estar entre zero e o tempo disponivel');
    }
    final walkingMinutes = availableMinutes - reserveMinutes;
    final estimated = catalog.find(
      minKilometers: minKilometers,
      maxKilometers: maxKilometers,
      difficulty: difficulty,
      favoritesOnly: favoritesOnly,
      search: search,
    ).map((trail) => TrailEstimate(
      trail: trail,
      estimatedMinutes: estimateMinutes(trail.kilometers,
          speedKmH: speedKmH, roundTrip: roundTrip),
      favorite: catalog.favorites.contains(trail.id),
    )).where((entry) => entry.estimatedMinutes <= walkingMinutes).toList();

    estimated.sort((a, b) {
      final byTime = longestFirst
          ? b.estimatedMinutes.compareTo(a.estimatedMinutes)
          : a.estimatedMinutes.compareTo(b.estimatedMinutes);
      return byTime != 0 ? byTime : a.trail.id.compareTo(b.trail.id);
    });
    return List.unmodifiable(estimated);
  }

  static String report(
    TrailCatalog catalog, {
    required int availableMinutes,
    int reserveMinutes = 0,
    bool roundTrip = false,
    bool showTimeBalance = false,
    bool longestFirst = false,
    double speedKmH = 4,
    double? minKilometers,
    double? maxKilometers,
    Difficulty? difficulty,
    bool favoritesOnly = false,
    String? search,
    bool countOnly = false,
    bool summaryOnly = false,
    bool includeNotes = true,
    int offset = 0,
    int? limit,
  }) {
    validateReportOptions(countOnly: countOnly, summaryOnly: summaryOnly,
        offset: offset, limit: limit);
    if ((countOnly || summaryOnly) && (showTimeBalance || longestFirst)) {
      throw ArgumentError('Consulta agregada nao aceita saldo ou ordenacao de tempo');
    }
    final entries = plan(
      catalog,
      availableMinutes: availableMinutes,
      reserveMinutes: reserveMinutes,
      roundTrip: roundTrip,
      longestFirst: longestFirst,
      speedKmH: speedKmH,
      minKilometers: minKilometers,
      maxKilometers: maxKilometers,
      difficulty: difficulty,
      favoritesOnly: favoritesOnly,
      search: search,
    );
    if (countOnly) return jsonEncode({'total': entries.length});
    if (summaryOnly) return summarizeTrails(entries.map((entry) => entry.trail), catalog.favorites);
    final remaining = entries.skip(offset);
    final page = limit == null ? remaining : remaining.take(limit);
    return const JsonEncoder.withIndent('  ').convert(
      page.map((entry) => {
        ...entry.toJson(includeNotes: includeNotes),
        if (showTimeBalance)
          'saldo_min': availableMinutes - reserveMinutes - entry.estimatedMinutes,
      }).toList(),
    );
  }
}
