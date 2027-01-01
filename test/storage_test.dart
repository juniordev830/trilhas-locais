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
  for (final option in ['--help', '-h']) {
    final help = Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', option],
    );
    if (help.exitCode != 0 || help.stderr.toString().isNotEmpty ||
        !help.stdout.toString().contains('--mais-longas-primeiro')) {
      throw StateError('A ajuda deve listar as opções sem abrir um catálogo');
    }
  }
  final noArgs = Process.runSync(
    Platform.resolvedExecutable,
    ['run', 'bin/trilhas.dart'],
  );
  if (noArgs.exitCode != 2 || noArgs.stdout.toString().isNotEmpty ||
      !noArgs.stderr.toString().contains('Uso:')) {
    throw StateError('Sem argumentos a CLI deve sinalizar erro de uso');
  }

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
    if (Platform.isLinux || Platform.isMacOS) {
      check(output.statSync().mode & 0x1ff == 0x180,
          'exportacao publica arquivo com permissoes privadas');
      final blocked = File('${directory.path}/sem-chmod.json');
      final failed = Process.runSync(
        Platform.resolvedExecutable,
        ['run', 'bin/trilhas.dart', source.path,
         '--favoritar=media', '--salvar=${blocked.path}'],
        environment: {'PATH': '${directory.path}/ferramentas-inexistentes'},
      );
      check(failed.exitCode == 2 && failed.stdout == '' &&
          !failed.stderr.toString().contains(directory.path) &&
          !blocked.existsSync() && source.readAsStringSync() == original,
          'falha ao restringir permissoes nao publica catalogo nem caminhos');
    }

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

    // A newer schema may carry fields this version cannot serialize. Queries
    // can still read known fields; mutation/export must not lose the extras.
    final extendedSource = File('${directory.path}/extended.json');
    final extendedOutput = File('${directory.path}/extended-out.json');
    for (final rootExtension in [true, false]) {
      final document = jsonDecode(original) as Map<String, dynamic>;
      if (rootExtension) {
        document['PRIVATE_EXTENSION'] = {'opaque': 1};
      } else {
        (document['trilhas'] as List).first['PRIVATE_EXTENSION'] = ['opaque'];
      }
      final raw = jsonEncode(document);
      extendedSource.writeAsStringSync(raw);
      final query = Process.runSync(Platform.resolvedExecutable,
          ['run', 'bin/trilhas.dart', extendedSource.path, '--contagem']);
      check(query.exitCode == 0 && query.stdout == '{"total":3}\n',
          'consulta aceita campos novos sem regravar');
      for (final flag in ['--favoritar=media', '--desfavoritar=curta']) {
        final rejected = Process.runSync(Platform.resolvedExecutable,
            ['run', 'bin/trilhas.dart', extendedSource.path,
             flag, '--salvar=${extendedOutput.path}']);
        check(rejected.exitCode == 2 && rejected.stdout == '' &&
            !rejected.stderr.toString().contains('PRIVATE_EXTENSION') &&
            !extendedOutput.existsSync() && extendedSource.readAsStringSync() == raw,
            'exportação rejeita extensão desconhecida sem perder dados');
      }
    }

    // JSON decoding alone retains only the last duplicate property.
    final ambiguous = File('${directory.path}/ambiguous.json');
    final ambiguousOut = File('${directory.path}/ambiguous-out.json');
    final singleTrail = '{"id":"curta","nome":"Percurso","distancia_km":2,"dificuldade":"facil"}';
    for (final raw in [
      '{"trilhas":[],"trilhas":[$singleTrail],"favoritas":[]}',
      r'{"trilhas":[{"id":"curta","nome":"ANTIGO","n\u006fme":"NOVO","distancia_km":2,"dificuldade":"facil"}],"favoritas":[]}',
      '{"trilhas":[$singleTrail],"favoritas":[],"extra":[{"PRIVATE_FIELD":1,"PRIVATE_FIELD":2}]}',
    ]) {
      ambiguous.writeAsStringSync(raw);
      for (final args in [
        ['--contagem'],
        ['--favoritar=curta', '--salvar=${ambiguousOut.path}'],
      ]) {
        final result = Process.runSync(Platform.resolvedExecutable,
            ['run', 'bin/trilhas.dart', ambiguous.path, ...args]);
        check(result.exitCode == 2 && result.stdout == '' &&
            !result.stderr.toString().contains('PRIVATE_FIELD') &&
            !ambiguousOut.existsSync() && ambiguous.readAsStringSync() == raw,
            'chave JSON duplicada recusada sem divulgar ou gravar dados');
      }
    }
    // Braces, colons and escaped quotes in values are not object keys.
    ambiguous.writeAsStringSync(jsonEncode({
      'trilhas': [
        {'id': 'curta', 'nome': 'Percurso', 'distancia_km': 2,
          'dificuldade': 'facil', 'observacoes': '{"nome": "valor"}: \\"'},
      ],
      'favoritas': [],
      'extra': [{'nome': 'A'}, {'nome': 'B'}],
    }));
    check(TrailCatalogStorage.load(ambiguous).trails.single.id == 'curta',
        'chaves em objetos distintos e texto com pontuação permanecem válidos');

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

    check(cliSaved.readAsStringSync().startsWith('{\n  "trilhas":'),
        'catalogo pequeno conserva JSON indentado');

    String nearLimitCatalog(int bytes) {
      final trails = List.generate(900, (i) => {
        'id': 'ficticia-$i',
        'nome': 'Catálogo fictício $i',
        'distancia_km': 2.5,
        'dificuldade': 'facil',
        'observacoes': List.filled(500, 'é').join(),
      });
      final document = {'trilhas': trails, 'favoritas': <String>[]};
      final missing = bytes - utf8.encode(jsonEncode(document) + '\n').length;
      check(missing >= 0, 'fixture abaixo do limite antes do ajuste');
      for (var i = 0; i < trails.length; i++) {
        final count = missing ~/ trails.length + (i < missing % trails.length ? 1 : 0);
        trails[i]['observacoes'] =
            '${trails[i]['observacoes']}${List.filled(count, 'x').join()}';
      }
      final result = jsonEncode(document) + '\n';
      check(utf8.encode(result).length == bytes, 'fixture com tamanho exato em bytes');
      return result;
    }

    final edgeSource = File('${directory.path}/limite.json');
    final edgeOutput = File('${directory.path}/compacto.json');
    const limit = TrailCatalogStorage.maxInputBytes;
    const target = 'ficticia-0';
    final favoriteBytes = utf8.encode(jsonEncode(target)).length;
    final edgeFixture = nearLimitCatalog(limit - favoriteBytes);
    edgeSource.writeAsStringSync(edgeFixture);
    ProcessResult edgeCli(File input, List<String> options) => Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', input.path, ...options],
    );
    final packed = edgeCli(edgeSource, [
      '--favoritar=$target', '--salvar=${edgeOutput.path}', '--favoritas',
    ]);
    check(packed.exitCode == 0, 'CLI recorre ao JSON compacto: ${packed.stderr}');
    check(edgeOutput.lengthSync() == limit, 'saída compacta cabe no limite em bytes');
    final packedText = edgeOutput.readAsStringSync();
    check(!packedText.startsWith('{\n'), 'JSON compacto sem indentação');
    final reopened = edgeCli(edgeOutput, ['--favoritas']);
    check(reopened.exitCode == 0 && reopened.stdout == packed.stdout,
        'CLI reabre a saída compacta com o mesmo favorito e os dados Unicode');
    check(jsonDecode(reopened.stdout as String).single['id'] == target,
        'favorito correto foi gravado');
    check(edgeSource.readAsStringSync() == edgeFixture,
        'exportação compacta preserva a entrada');
    final collision = edgeCli(edgeSource, [
      '--favoritar=$target', '--salvar=${edgeOutput.path}', '--favoritas',
    ]);
    check(collision.exitCode == 2 && edgeOutput.readAsStringSync() == packedText,
        'saída compacta não sobrescreve destino existente');

    final exactFixture = nearLimitCatalog(limit - favoriteBytes + 1);
    edgeSource.writeAsStringSync(exactFixture);
    final exactOutput = File('${directory.path}/compacto-limite-exato.json');
    final exactResult = edgeCli(edgeSource, [
      '--favoritar=$target', '--salvar=${exactOutput.path}', '--favoritas',
    ]);
    check(exactResult.exitCode == 0,
        'CLI aceita documento de 1 MiB sem quebra final: ${exactResult.stderr}');
    check(exactOutput.lengthSync() == limit &&
        exactOutput.readAsBytesSync().last == 0x7d,
        'quebra final opcional não impede exportação no limite');
    final exactReopened = edgeCli(exactOutput, ['--favoritas']);
    check(exactReopened.exitCode == 0 && exactReopened.stdout == exactResult.stdout,
        'CLI reabre catálogo no limite exato');
    check(edgeSource.readAsStringSync() == exactFixture,
        'exportação no limite preserva a entrada');

    final overFixture = nearLimitCatalog(limit - favoriteBytes + 2);
    edgeSource.writeAsStringSync(overFixture);
    final rejectedPath = File('${directory.path}/compacto-grande.json');
    final rejected = edgeCli(edgeSource, [
      '--favoritar=$target', '--salvar=${rejectedPath.path}', '--favoritas',
    ]);
    check(rejected.exitCode == 2 && rejected.stdout == '' &&
        (rejected.stderr as String).contains('1 MiB') && !rejectedPath.existsSync(),
        'nem a saída compacta cabe: erro sem criar destino');
    check(edgeSource.readAsStringSync() == overFixture, 'erro preserva a entrada');

    final missingOutput = Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/trilhas.dart', source.path, '--favoritar=media'],
    );
    check(missingOutput.exitCode == 2,
        'alteracao sem destino explicito e rejeitada');

    final interval = edgeCli(source, ['--min=2.5', '--max=5']);
    check(interval.exitCode == 0, 'intervalo inclusivo da CLI: ${interval.stderr}');
    check(jsonDecode(interval.stdout as String).map((row) => row['id']).join(',') ==
        'curta,media', 'inclui ambos os limites e exclui percurso longo');
    final singleDistance = edgeCli(source, [
      '--min=5', '--max=5', '--minutos=75', '--ritmo=4', '--dificuldade=facil',
    ]);
    check(singleDistance.exitCode == 0 &&
        jsonDecode(singleDistance.stdout as String).single['id'] == 'media',
        'intervalo de um ponto combina com estimativa e dificuldade');
    for (final options in [
      ['--min=0'], ['--min=NaN'], ['--min=501'], ['--min=5', '--max=4'],
    ]) {
      final invalidInterval = edgeCli(source, options);
      check(invalidInterval.exitCode == 2 && invalidInterval.stdout == '' &&
          (invalidInterval.stderr as String).contains('Distancia minima'),
          'distancia minima invalida sem relatorio: $options');
    }
    final unsaved = File('${directory.path}/nao-exportado.json');
    final invalidSave = edgeCli(source, [
      '--min=5', '--max=4', '--favoritar=media', '--salvar=${unsaved.path}',
    ]);
    check(invalidSave.exitCode == 2 && !unsaved.existsSync() &&
        source.readAsStringSync() == original,
        'intervalo invalido nao altera nem exporta o catalogo');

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

    final roundSource = File('${directory.path}/ida-ficticia.json');
    final roundFixture = jsonEncode({
      'trilhas': [
        {'id': 'demonstrativa', 'nome': 'Trilha fictícia',
          'distancia_km': 4, 'dificuldade': 'facil'},
        {'id': 'outra', 'nome': 'Outra caminhada',
          'distancia_km': 2, 'dificuldade': 'facil'},
      ],
      'favoritas': ['demonstrativa'],
    });
    roundSource.writeAsStringSync(roundFixture);

    ProcessResult roundCli(List<String> options) => Process.runSync(
      Platform.resolvedExecutable, ['run', 'bin/trilhas.dart', roundSource.path, ...options],
    );

    final discovery = roundCli(['--nao-favoritas', '--limit=1']);
    check(discovery.exitCode == 0 &&
        jsonDecode(discovery.stdout as String).single['id'] == 'outra',
        'exclui favoritas antes de paginar');
    final discoveryPlan = roundCli(['--nao-favoritas', '--minutos=90']);
    check(discoveryPlan.exitCode == 0 &&
        jsonDecode(discoveryPlan.stdout as String).single['id'] == 'outra',
        'planeja apenas trilhas não favoritas');
    final incompatible = roundCli(['--nao-favoritas', '--favoritas']);
    check(incompatible.exitCode == 2 && incompatible.stdout == '' &&
        roundSource.readAsStringSync() == roundFixture,
        'filtros incompatíveis não alteram o catálogo');

    const filters = ['--ritmo=4', '--pausa=15', '--busca=FICTICIA', '--max=4', '--favoritas'];
    final oneWay = roundCli(['--minutos=90', ...filters]);
    check(oneWay.exitCode == 0, 'CLI aceita ida como padrão: ${oneWay.stderr}');
    final oneWayRow = jsonDecode(oneWay.stdout as String).single;
    check(oneWayRow['distancia_km'] == 4 && oneWayRow['tempo_estimado_min'] == 60,
        'ida de 4 km mantém JSON e estima 60 minutos');

    final tooShort = roundCli(['--minutos=90', '--ida-e-volta', ...filters]);
    check(tooShort.exitCode == 0, 'CLI aceita ida e volta: ${tooShort.stderr}');
    check(jsonDecode(tooShort.stdout as String).isEmpty, 'ida e volta não cabe em 90 com pausa');

    final atLimit = roundCli(['--minutos=135', '--ida-e-volta', ...filters]);
    check(atLimit.exitCode == 0, 'CLI aceita orçamento exato: ${atLimit.stderr}');
    final roundRow = jsonDecode(atLimit.stdout as String).single;
    check(roundRow['id'] == 'demonstrativa' && roundRow['distancia_km'] == 4
        && roundRow['tempo_estimado_min'] == 120,
        'combina busca, favorita, pausa, distância cadastrada e ida e volta');
    check(roundRow.keys.toSet().containsAll(oneWayRow.keys)
        && roundRow.length == oneWayRow.length, 'nenhum campo novo no JSON');

    final withBalance = roundCli([
      '--minutos=135', '--ida-e-volta', '--saldo-tempo', ...filters,
    ]);
    check(withBalance.exitCode == 0, 'CLI aceita saldo: ${withBalance.stderr}');
    final balancedRow = jsonDecode(withBalance.stdout as String).single;
    check(balancedRow['saldo_min'] == 0 && balancedRow['tempo_estimado_min'] == 120,
        'saldo desconta a pausa e é zero quando caminhada ocupa todo o tempo');
    final positive = roundCli(['--minutos=90', '--saldo-tempo', ...filters]);
    check(positive.exitCode == 0 &&
        jsonDecode(positive.stdout as String).single['saldo_min'] == 15,
        'saldo positivo usa o tempo disponível para caminhada');
    check(!oneWayRow.containsKey('saldo_min'), 'modo padrão mantém esquema JSON');
    final balanceDestination = File('${directory.path}/sem-saldo.json');
    final noBudget = roundCli([
      '--saldo-tempo', '--favoritar=outra', '--salvar=${balanceDestination.path}',
    ]);
    check(noBudget.exitCode == 2 && noBudget.stdout == '' &&
        (noBudget.stderr as String).contains('--saldo-tempo exige --minutos') &&
        !balanceDestination.existsSync(), 'saldo exige orçamento e não gera saída parcial');

    final badExport = File('${directory.path}/nao-criar.json');
    final noMinutes = roundCli([
      '--ida-e-volta', '--favoritar=outra', '--salvar=${badExport.path}',
    ]);
    check(noMinutes.exitCode == 2 && (noMinutes.stdout as String).isEmpty
        && (noMinutes.stderr as String).contains('--ida-e-volta exige --minutos'),
        'ida e volta sem minutos é recusada explicitamente');
    check(!badExport.existsSync() && roundSource.readAsStringSync() == roundFixture,
        'comando inválido não cria saída e nenhum teste modifica o catálogo');

    final catalogPage = roundCli(['--dificuldade=facil', '--offset=1', '--limit=1']);
    check(catalogPage.exitCode == 0, 'CLI pagina resultado do catálogo: ${catalogPage.stderr}');
    check(jsonDecode(catalogPage.stdout as String).single['id'] == 'demonstrativa',
        'offset é aplicado após a ordenação por distância');
    final planPage = roundCli(['--minutos=90', '--saldo-tempo', '--offset=1']);
    check(planPage.exitCode == 0, 'CLI pagina resultado do plano: ${planPage.stderr}');
    final plan = jsonDecode(planPage.stdout as String).single;
    check(plan['id'] == 'demonstrativa' && plan['saldo_min'] == 30,
        'a página conserva os campos do plano');
    final beyond = roundCli(['--offset=2147483647', '--limit=1000']);
    check(beyond.exitCode == 0 && jsonDecode(beyond.stdout as String).isEmpty,
        'limite máximo de offset produz uma página vazia');
    final filteredPage = roundCli(['--favoritas', '--limit=1']);
    check(filteredPage.exitCode == 0 &&
        jsonDecode(filteredPage.stdout as String).single['id'] == 'demonstrativa',
        'limite conta só resultados aprovados nos filtros');
    final plannedEmpty = roundCli(['--minutos=40', '--offset=1']);
    check(plannedEmpty.exitCode == 0 && jsonDecode(plannedEmpty.stdout as String).isEmpty,
        'offset conta só trilhas que cabem no tempo disponível');
    final pagedDestination = File('${directory.path}/pagina-nao-criar.json');
    for (final options in [
      ['--offset=-1'], ['--offset=2147483648'], ['--limit=0'], ['--limit=1001'],
      ['--limit=1.5'], ['--limit=1', '--limit=2'],
      ['--favoritar=outra', '--salvar=${pagedDestination.path}', '--offset=0'],
      ['--desfavoritar=demonstrativa', '--salvar=${pagedDestination.path}', '--limit=1'],
    ]) {
      final rejected = roundCli(options);
      check(rejected.exitCode == 2 && rejected.stdout == '' && rejected.stderr != '',
          'paginação inválida rejeitada sem saída parcial: $options');
    }
    check(!pagedDestination.existsSync() && roundSource.readAsStringSync() == roundFixture,
        'consultas paginadas não alteram catálogo nem criam destino');

    final summary = roundCli(['--contagem', '--favoritas', '--busca=ficticia']);
    check(summary.exitCode == 0 && summary.stdout == '{"total":1}\n',
        'contagem usa filtros e não divulga trilhas: ${summary.stderr}');
    final countAtLimit = roundCli(['--contagem', '--minutos=135', '--ida-e-volta', ...filters]);
    check(countAtLimit.exitCode == 0 && countAtLimit.stdout == '{"total":1}\n',
        'contagem do planejador respeita pausa e ida e volta no limite');
    final emptyCount = roundCli(['--contagem', '--minutos=134', '--ida-e-volta', ...filters]);
    check(emptyCount.exitCode == 0 && emptyCount.stdout == '{"total":0}\n',
        'contagem zero quando a opção filtrada não cabe no tempo');
    for (final options in [
      ['--limit=1'], ['--offset=0'], ['--minutos=90', '--saldo-tempo'],
      ['--favoritar=outra', '--salvar=${pagedDestination.path}'],
    ]) {
      final rejected = roundCli(['--contagem', ...options]);
      check(rejected.exitCode == 2 && rejected.stdout == '' &&
          (rejected.stderr as String).contains('--contagem'),
          'contagem rejeita opção incompatível: $options');
    }
    check(!pagedDestination.existsSync() && roundSource.readAsStringSync() == roundFixture,
        'contagem não escreve no catálogo nem em um destino');

    for (final options in [
      ['--limit=1'], ['--minutos=135', '--saldo-tempo', '--favoritas'],
    ]) {
      final normal = roundCli(options);
      final shared = roundCli([...options, '--sem-observacoes']);
      check(normal.exitCode == 0 && shared.exitCode == 0, 'consulta sem observações');
      final rows = jsonDecode(normal.stdout as String) as List;
      check(rows.isNotEmpty && rows.every((row) => row.containsKey('observacoes')),
          'saída padrão mantém observações');
      for (final row in rows) {
        row.remove('observacoes');
      }
      check(jsonEncode(rows) == jsonEncode(jsonDecode(shared.stdout as String)),
          'somente observações foram omitidas');
    }
    final privateDestination = File('${directory.path}/nao-salvar-sem-notas.json');
    final refused = roundCli([
      '--sem-observacoes', '--favoritar=outra', '--salvar=${privateDestination.path}',
    ]);
    check(refused.exitCode == 2 && refused.stdout == '' && !privateDestination.existsSync(),
        'modo para compartilhar não altera favoritos nem grava outro catálogo');
    check(roundSource.readAsStringSync() == roundFixture, 'origem preservada');

    print('PASS: persistencia, filtros, validacao, CLI e protecao do arquivo original');
  } finally {
    directory.deleteSync(recursive: true);
  }
}
