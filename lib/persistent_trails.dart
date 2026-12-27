import 'dart:convert';

String _searchKey(String text) => text.toLowerCase().trim()
    .replaceAll(RegExp(r'[áàâãä]'), 'a')
    .replaceAll(RegExp(r'[éèêë]'), 'e')
    .replaceAll(RegExp(r'[íìîï]'), 'i')
    .replaceAll(RegExp(r'[óòôõö]'), 'o')
    .replaceAll(RegExp(r'[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll(RegExp(r'[\u0300-\u036f]'), '');

// JSON can contain escaped, unmatched UTF-16 surrogate code units even
// when its original bytes are valid UTF-8. Reject them at the domain boundary.
bool _hasIncompleteUnicode(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (++i >= text.length) return true;
      final next = text.codeUnitAt(i);
      if (next < 0xdc00 || next > 0xdfff) return true;
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      return true;
    }
  }
  return false;
}

// A title must contain at least one graphic character, not merely spacing,
// formatting controls or unattached combining marks. Preserve valid Unicode
// sequences (including emoji joiners) when accompanied by graphic content.
final _visibleTitle = RegExp(r'[\p{L}\p{N}\p{S}\p{P}]', unicode: true);

enum Difficulty { facil, moderada, dificil }

class Trail {
  final String id;
  final String name;
  final double kilometers;
  final Difficulty difficulty;
  final String notes;

  Trail({
    required this.id,
    required this.name,
    required this.kilometers,
    required this.difficulty,
    this.notes = '',
  }) {
    if (!RegExp(r'^[a-z0-9-]{1,60}$').hasMatch(id)) {
      throw ArgumentError('ID da trilha invalido');
    }
    if (name.length > 120 || !_visibleTitle.hasMatch(name) ||
        RegExp(r'[\x00-\x1F\x7F-\x9F\u061C\u200E\u200F\u2028-\u202E\u2066-\u2069]').hasMatch(name)) {
      throw ArgumentError('Nome invalido');
    }
    if (!kilometers.isFinite || kilometers <= 0 || kilometers > 500) {
      throw ArgumentError('Distancia precisa ser positiva, ate 500 km');
    }
    if (notes.length > 1000) throw ArgumentError('Observacoes muito extensas');
    if (_hasIncompleteUnicode(name) || _hasIncompleteUnicode(notes)) {
      throw ArgumentError('Nome ou observacoes com Unicode incompleto');
    }
  }

  factory Trail.fromJson(Object? input) {
    if (input is! Map<String, dynamic>) {
      throw FormatException('Trilha deve ser um objeto JSON');
    }
    final id = input['id'];
    final name = input['nome'];
    final km = input['distancia_km'];
    final difficulty = input['dificuldade'];
    final notes = input['observacoes'] ?? '';
    if (id is! String || name is! String || km is! num ||
        difficulty is! String || notes is! String) {
      throw FormatException('Campos de trilha invalidos');
    }
    final level = Difficulty.values.where((e) => e.name == difficulty).toList();
    if (level.isEmpty) throw FormatException('Dificuldade invalida');
    return Trail(
      id: id, name: name, kilometers: km.toDouble(),
      difficulty: level.single, notes: notes,
    );
  }

  Map<String, Object> toJson({bool favorite = false, bool includeNotes = true}) => {
    'id': id,
    'nome': name,
    'distancia_km': kilometers,
    'dificuldade': difficulty.name,
    if (includeNotes) 'observacoes': notes,
    'favorita': favorite,
  };
}

/// Shared query contract for the library and CLI, independent of the data.
void validateReportOptions({
  required bool countOnly,
  required bool summaryOnly,
  required int offset,
  required int? limit,
}) {
  if (offset < 0 || offset > 2147483647 || (limit != null && (limit < 1 || limit > 1000))) {
    throw ArgumentError('Paginacao invalida');
  }
  if (countOnly && summaryOnly) {
    throw ArgumentError('Escolha contagem ou resumo');
  }
  if ((countOnly || summaryOnly) && (offset != 0 || limit != null)) {
    throw ArgumentError('Consulta agregada nao aceita paginacao');
  }
}

/// Counts only, never includes IDs, titles, notes or individual distances.
String summarizeTrails(Iterable<Trail> trails, Set<String> favorites) {
  final counts = {for (final difficulty in Difficulty.values) difficulty.name: 0};
  var total = 0;
  var selected = 0;
  for (final trail in trails) {
    total++;
    counts.update(trail.difficulty.name, (value) => value + 1);
    if (favorites.contains(trail.id)) selected++;
  }
  return jsonEncode({
    'total': total,
    'favoritas': selected,
    'nao_favoritas': total - selected,
    'por_dificuldade': counts,
  });
}

/// Escape presentation controls in detailed JSON without changing decoded
/// values. JSON's default encoder already escapes ASCII C0 controls, but
/// leaves DEL, C1, Unicode line separators and bidi controls in string values.
String encodeDetailedReport(List<Map<String, Object>> rows) {
  final json = const JsonEncoder.withIndent('  ').convert(rows);
  return json.replaceAllMapped(
    RegExp(r'[\x7F-\x9F\u061C\u200E\u200F\u2028-\u202E\u2066-\u2069]'),
    (match) => r'\u' + match.group(0)!.codeUnitAt(0).toRadixString(16).padLeft(4, '0'),
  );
}

class TrailCatalog {
  final List<Trail> trails;
  final Set<String> favorites;
  late final Set<String> _trailIds;

  TrailCatalog(List<Trail> source, {Set<String>? favorites})
      : trails = List.unmodifiable(source),
        favorites = Set.unmodifiable(favorites ?? <String>{}) {
    if (trails.length > 10000) {
      throw ArgumentError('Limite de 10000 trilhas excedido');
    }
    _trailIds = trails.map((trail) => trail.id).toSet();
    if (_trailIds.length != trails.length) {
      throw ArgumentError('ID de trilha duplicado');
    }
    if (!this.favorites.every(_trailIds.contains)) {
      throw ArgumentError('Favorita referencia trilha inexistente');
    }
  }

  TrailCatalog withFavorite(String id, bool selected) {
    if (!_trailIds.contains(id)) {
      throw ArgumentError('Trilha nao encontrada');
    }
    final updated = Set<String>.from(favorites);
    if (selected) {
      updated.add(id);
    } else {
      updated.remove(id);
    }
    return TrailCatalog(trails, favorites: updated);
  }

  List<Trail> find({
    double? minKilometers,
    double? maxKilometers,
    Difficulty? difficulty,
    bool favoritesOnly = false,
    String? search,
  }) {
    if (maxKilometers != null &&
        (!maxKilometers.isFinite || maxKilometers <= 0 || maxKilometers > 500)) {
      throw ArgumentError('Distancia maxima invalida');
    }
    if (minKilometers != null &&
        (!minKilometers.isFinite || minKilometers <= 0 || minKilometers > 500)) {
      throw ArgumentError('Distancia minima invalida');
    }
    if (minKilometers != null && maxKilometers != null &&
        minKilometers > maxKilometers) {
      throw ArgumentError('Distancia minima nao pode exceder a maxima');
    }
    final term = search == null ? null : _searchKey(search);
    if (term != null && (term.isEmpty || term.length > 120)) {
      throw ArgumentError('Busca deve ter entre 1 e 120 caracteres');
    }
    final filtered = trails.where((trail) =>
      (term == null || trail.id.contains(term) || _searchKey(trail.name).contains(term)) &&
      (minKilometers == null || trail.kilometers >= minKilometers) &&
      (maxKilometers == null || trail.kilometers <= maxKilometers) &&
      (difficulty == null || trail.difficulty == difficulty) &&
      (!favoritesOnly || favorites.contains(trail.id))
    ).toList();
    filtered.sort((a, b) {
      final distance = a.kilometers.compareTo(b.kilometers);
      if (distance != 0) return distance;
      final name = a.name.compareTo(b.name);
      return name != 0 ? name : a.id.compareTo(b.id);
    });
    return List.unmodifiable(filtered);
  }

  String report({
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
    final results = find(
      minKilometers: minKilometers,
      maxKilometers: maxKilometers,
      difficulty: difficulty,
      favoritesOnly: favoritesOnly,
      search: search,
    );
    if (countOnly) return jsonEncode({'total': results.length});
    if (summaryOnly) return summarizeTrails(results, favorites);
    final remaining = results.skip(offset);
    final page = limit == null ? remaining : remaining.take(limit);
    return encodeDetailedReport(
      page.map((trail) =>
        trail.toJson(favorite: favorites.contains(trail.id), includeNotes: includeNotes)).toList()
    );
  }
}
