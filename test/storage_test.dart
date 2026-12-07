import 'dart:convert';
import 'dart:io';

import 'package:trilhas_locais/storage.dart';
import 'package:trilhas_locais/persistent_trails.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError('Teste falhou: $message');
}

void rejects(void Function() operation) {
  try {
    operation();
  } on FormatException {
    return;
  } on ArgumentError {
    return;
  } on FileSystemException {
    return;
  }
  throw StateError('Era esperado um erro de validacao');
}

void main() {
  final directory = Directory.systemTemp.createTempSync('trilhas-test-');
  try {
    final source = File('${directory.path}/entrada.json');
    source.writeAsStringSync(jsonEncode({
      'trilhas': [
        {
          'id': 'curta', 'nome': 'Percurso curto',
          'distancia_km': 2.5, 'dificuldade': 'facil',
          'observacoes': 'Ficticio',
        },
        {
          'id': 'media', 'nome': 'Percurso medio',
          'distancia_km': 5.0, 'dificuldade': 'facil',
          'observacoes': '',
        },
        {
          'id': 'longa', 'nome': 'Percurso longo',
          'distancia_km': 8.2, 'dificuldade': 'moderada',
          'observacoes': '',
        },
      ],
      'favoritas': ['curta'],
    }));

    final original = source.readAsStringSync();
    final catalog = TrailCatalogStorage.load(source);
    check(catalog.find(maxKilometers: 5).length == 2,
        '5 km excluem percurso de 8.2 km');
    check(catalog.find(difficulty: Difficulty.facil).length == 2,
        'filtro de dificuldade');
    check(catalog.find(favoritesOnly: true).single.id == 'curta',
        'favorita importada');

    final updated = catalog.withFavorite('media', true);
    final output = File('${directory.path}/exportado.json');
    TrailCatalogStorage.saveNew(output, updated);
    check(source.readAsStringSync() == original,
        'exportacao nao modifica catalogo original');
    final reloaded = TrailCatalogStorage.load(output);
    check(reloaded.favorites.containsAll(['curta', 'media']),
        'favoritos salvos e carregados novamente');
    check(reloaded.favorites.length == 2,
        'sem entradas duplicadas na exportacao');
    check(reloaded.find(maxKilometers: 5).length == 2,
        'filtros preservados apos exportacao');
    check(jsonDecode(output.readAsStringSync())['favoritas'].join(',') ==
        'curta,media', 'ordem estavel dos favoritos');
    rejects(() => TrailCatalogStorage.saveNew(output, catalog));
    check(TrailCatalogStorage.load(output).favorites.length == 2,
        'saida existente preservada');

    final invalid = File('${directory.path}/invalido.json');
    invalid.writeAsStringSync('{"trilhas":[],"favoritas":["x","x"]}');
    rejects(() => TrailCatalogStorage.load(invalid));
    invalid.writeAsStringSync('{"trilhas":[],"favoritas":["x"]}');
    rejects(() => TrailCatalogStorage.load(invalid));
    invalid.writeAsStringSync('{"trilhas":[],"favoritas":{}}');
    rejects(() => TrailCatalogStorage.load(invalid));
    invalid.writeAsStringSync('{"trilhas":[]}');
    rejects(() => TrailCatalogStorage.load(invalid));
    invalid.writeAsStringSync('[1,2]');
    rejects(() => TrailCatalogStorage.load(invalid));
    invalid.writeAsStringSync('invalido');
    rejects(() => TrailCatalogStorage.load(invalid));
    invalid.writeAsStringSync(List.filled(TrailCatalogStorage.maxInputBytes + 1, ' ').join());
    rejects(() => TrailCatalogStorage.load(invalid));
    invalid.writeAsBytesSync([0xC3, 0x28]);
    rejects(() => TrailCatalogStorage.load(invalid));

    final hugeCatalog = TrailCatalog(List.generate(
      1200,
      (index) => Trail(
        id: 'trail-$index',
        name: 'Trilha demonstrativa $index',
        kilometers: 1,
        difficulty: Difficulty.facil,
        notes: List.filled(1000, 'x').join(),
      ),
    ));
    final tooLargeOutput = File('${directory.path}/saida-grande.json');
    rejects(() => TrailCatalogStorage.saveNew(tooLargeOutput, hugeCatalog));
    check(!tooLargeOutput.existsSync(), 'saida acima do limite nao cria arquivo');

    final cliSaved = File('${directory.path}/via-cli.json');
    final result = Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', source.path,
       '--favoritar=media', '--salvar=${cliSaved.path}', '--favoritas'],
    );
    check(result.exitCode == 0, 'CLI salva favorito: ${result.stderr}');
    check(TrailCatalogStorage.load(cliSaved).favorites.contains('media'),
        'CLI persistiu o favorito');
    check(jsonDecode(result.stdout as String).length == 2,
        'filtro por favoritas considera alteracao');
    check(source.readAsStringSync() == original,
        'CLI preserva entrada de origem');

    final duplicate = Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', source.path,
       '--favoritar=media', '--salvar=${cliSaved.path}'],
    );
    check(duplicate.exitCode == 2, 'CLI bloqueia sobrescrita');

    final missingOutput = Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', source.path, '--favoritar=media'],
    );
    check(missingOutput.exitCode == 2,
        'alteracao sem destino explicito e rejeitada');

    final searched = Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', source.path, '--busca=MÉDIO', '--max=5'],
    );
    check(searched.exitCode == 0, 'CLI aplica a busca: ${searched.stderr}');
    check(jsonDecode(searched.stdout as String).single['id'] == 'media',
        'CLI busca nome com acento ignorado');

    final planned = Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', source.path, '--busca=CURTO',
       '--minutos=60', '--favoritas'],
    );
    check(planned.exitCode == 0, 'CLI planeja com busca: ${planned.stderr}');
    final row = jsonDecode(planned.stdout as String).single;
    check(row['id'] == 'curta' && row['tempo_estimado_min'] == 38,
        'CLI combina busca, favorita e tempo');
    check(source.readAsStringSync() == original, 'busca não modifica o catálogo');

    print('PASS: persistencia, filtros, validacao, CLI e protecao do arquivo original');
  } finally {
    directory.deleteSync(recursive: true);
  }
}
