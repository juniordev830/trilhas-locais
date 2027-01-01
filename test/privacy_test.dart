import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:trilhas_locais/persistent_trails.dart';
import 'package:trilhas_locais/storage.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<void> main() async {
  final directory = Directory.systemTemp.createTempSync('trilhas-privacy-');
  try {
    final source = File('${directory.path}/catalog.json');
    final output = File('${directory.path}/output.json');
    for (final body in [
      '{"trilhas":[{"nome":"PRIVATE_FIXTURE_MARKER" garbage}], "favoritas":[]}',
      r'{"trilhas":[{"id":"demo","nome":"PRIVATE_FIXTURE_MARKER\ud800","distancia_km":1,"dificuldade":"facil"}],"favoritas":[]}',
      r'{"trilhas":[{"id":"demo","nome":"Trilha","observacoes":"PRIVATE_FIXTURE_MARKER\udc00","distancia_km":1,"dificuldade":"facil"}],"favoritas":[]}',
    ]) {
      source.writeAsStringSync(body);
      final result = Process.runSync(Platform.resolvedExecutable, [
        'run', 'bin/trilhas.dart', source.path,
        '--favoritar=demo', '--salvar=${output.path}',
      ]);
      check(result.exitCode == 2 && result.stdout == '', 'entrada inválida recusada');
      check(!result.stderr.toString().contains('PRIVATE_FIXTURE_MARKER'),
          'diagnóstico não deve revelar conteúdo privado');
      check(!output.existsSync() && source.readAsStringSync() == body,
          'erro preserva origem e não cria exportação');
    }

    // A one-line catalog title must not inject line boundaries or bidi layout.
    for (final code in [0x0085, 0x009f, 0x2028, 0x2029, 0x061c,
        0x200e, 0x200f, 0x202a, 0x202e, 0x2066, 0x2069]) {
      final body = jsonEncode({
        'trilhas': [
          {'id': 'demo', 'nome': 'PRIVATE_FIXTURE_MARKER${String.fromCharCode(code)}fim',
           'distancia_km': 1, 'dificuldade': 'facil'},
        ],
        'favoritas': [],
      });
      source.writeAsStringSync(body);
      for (final options in [
        ['--contagem'], ['--favoritar=demo', '--salvar=${output.path}'],
      ]) {
        final result = Process.runSync(Platform.resolvedExecutable,
            ['run', 'bin/trilhas.dart', source.path, ...options]);
        check(result.exitCode == 2 && result.stdout == '' &&
            !result.stderr.toString().contains('PRIVATE_FIXTURE_MARKER'),
            'titulo com controle visual deve ser recusado sem divulgar dados');
        check(!output.existsSync() && source.readAsStringSync() == body,
            'titulo invalido nao cria exportacao nem escreve na origem');
      }
    }

    // Invisible-only titles must not create blank entries or exports.
    for (final title in ['\u200b', '\u2060\u00ad', '\u0301\ufe0f', ' \u200d ']) {
      final body = jsonEncode({
        'trilhas': [{'id': 'demo', 'nome': title, 'distancia_km': 1,
          'dificuldade': 'facil', 'observacoes': 'PRIVATE_FIXTURE_MARKER'}],
        'favoritas': [],
      });
      source.writeAsStringSync(body);
      for (final options in [
        ['--contagem'], ['--minutos=90', '--resumo'],
        ['--favoritar=demo', '--salvar=${output.path}'],
      ]) {
        final result = Process.runSync(Platform.resolvedExecutable,
            ['run', 'bin/trilhas.dart', source.path, ...options]);
        check(result.exitCode == 2 && result.stdout == '' &&
            !result.stderr.toString().contains('PRIVATE_FIXTURE_MARKER'),
            'titulo sem conteudo visivel recusado sem divulgar dados');
        check(!output.existsSync() && source.readAsStringSync() == body,
            'titulo invisivel preserva origem e nao cria exportacao');
      }
    }

    // Even a rejected private CLI value or path must not be echoed in logs.
    source.writeAsStringSync(jsonEncode({'trilhas': [], 'favoritas': []}));
    final original = source.readAsStringSync();
    const marker = 'PRIVATE_FIXTURE_MARKER';
    for (final options in [
      ['--min=$marker'], ['--max=$marker'], ['--ritmo=$marker'],
      ['--minutos=$marker'], ['--pausa=$marker'],
      ['--unknown=$marker'],
      ['--favoritar=$marker', '--salvar=${output.path}'],
    ]) {
      final result = Process.runSync(Platform.resolvedExecutable, [
        'run', 'bin/trilhas.dart', source.path, ...options,
      ]);
      check(result.exitCode == 2 && result.stdout == '',
          'CLI rejeita opção inválida');
      check(!result.stderr.toString().contains(marker),
          'diagnóstico não deve divulgar valor privado de opção');
      check(!output.existsSync() && source.readAsStringSync() == original,
          'erro de opção preserva origem e não cria exportação');
    }
    final missing = Process.runSync(Platform.resolvedExecutable, [
      'run', 'bin/trilhas.dart', '${directory.path}/$marker.json',
      '--contagem',
    ]);
    check(missing.exitCode == 2 && missing.stdout == '' &&
        !missing.stderr.toString().contains(marker),
        'erro de arquivo não revela caminho privado');

    // The CLI must not follow a source alias or wait for a pipe writer.
    if (!Platform.isWindows) {
      final alias = Link('${directory.path}/$marker-link.json');
      alias.createSync(source.path);
      final fifo = '${directory.path}/$marker-fifo.json';
      final mkfifo = Process.runSync('mkfifo', [fifo]);
      check(mkfifo.exitCode == 0, 'criação de FIFO fictício');
      for (final path in [fifo, alias.path, directory.path]) {
        final child = await Process.start(Platform.resolvedExecutable,
            ['run', 'bin/trilhas.dart', path, '--contagem']);
        final out = child.stdout.transform(utf8.decoder).join();
        final err = child.stderr.transform(utf8.decoder).join();
        int code;
        try {
          code = await child.exitCode.timeout(const Duration(seconds: 10));
        } on TimeoutException {
          child.kill(ProcessSignal.sigkill);
          await child.exitCode;
          throw StateError('entrada especial bloqueou a consulta');
        }
        check(code == 2 && await out == '' &&
            !(await err).contains(marker),
            'entrada não regular recusada sem revelar caminho');
      }
      check(source.readAsStringSync() == original,
          'origem preservada ao recusar aliases e entradas especiais');
    }

    final legacy = Process.runSync(Platform.resolvedExecutable, [
      'run', 'bin/main.dart', marker,
    ]);
    check(legacy.exitCode == 2 && legacy.stdout == '' &&
        !legacy.stderr.toString().contains(marker),
        'CLI legada também não revela número inválido');

    final trail = Trail(id: 'demo', name: 'Trilha 🚲 👩‍💻 مسار', kilometers: 1,
        difficulty: Difficulty.facil, notes: 'Observação 📚\nSegunda linha');
    TrailCatalogStorage.saveNew(output, TrailCatalog([trail]));
    final restored = TrailCatalogStorage.load(output).trails.single;
    check(restored.name == trail.name && restored.notes == trail.notes,
        'Unicode válido e notas multilinha preservados');
    check(jsonDecode(output.readAsStringSync())['trilhas'].length == 1,
        'exportação JSON válida');
    // JSON reports can be displayed directly in a terminal. Preserve the
    // decoded note exactly while escaping line boundaries and bidi controls.
    final presentationControls = [0x0000, 0x001b, 0x0085, 0x009f, 0x007f, 0x061c,
      0x200e, 0x200f, 0x2028, 0x2029, 0x202a, 0x202e, 0x2066, 0x2069];
    final note = 'Observação 📚\n' +
        String.fromCharCodes(presentationControls) + r' literal \u202e';
    final presentationSource = File('${directory.path}/presentation.json');
    TrailCatalogStorage.saveNew(presentationSource, TrailCatalog([
      Trail(id: 'fixture-note', name: 'Fictícia', kilometers: 1,
          difficulty: Difficulty.facil, notes: note)
    ]));
    final presentationOriginal = presentationSource.readAsBytesSync().toString();
    for (final options in [<String>[], ['--minutos=90']]) {
      final result = Process.runSync(Platform.resolvedExecutable,
          ['run', 'bin/trilhas.dart', presentationSource.path, ...options]);
      check(result.exitCode == 0 && result.stderr == '', 'relatorio de nota valido');
      final rendered = result.stdout as String;
      check(presentationControls.every((cp) => !rendered.contains(String.fromCharCode(cp))),
          'JSON detalhado nao deve emitir controles de apresentacao crus');
      check(jsonDecode(rendered).single['observacoes'] == note,
          'JSON preserva nota exata, inclusive escape literal');
      final withoutNotes = Process.runSync(Platform.resolvedExecutable,
          ['run', 'bin/trilhas.dart', presentationSource.path,
           ...options, '--sem-observacoes']);
      check(withoutNotes.exitCode == 0 &&
          !jsonDecode(withoutNotes.stdout as String).single.containsKey('observacoes'),
          'omissao de observacoes permanece compativel');
    }
    check(presentationSource.readAsBytesSync().toString() == presentationOriginal,
        'relatorios preservam arquivo original');
    // CLI summary scans only the filtered set, preserving the source,
    // without serializing names, IDs, distances or notes.
    final summarySource = File('${directory.path}/summary.json');
    TrailCatalogStorage.saveNew(summarySource, TrailCatalog([
      Trail(id: 'fixture-a', name: marker, kilometers: 2,
          difficulty: Difficulty.facil, notes: marker),
      Trail(id: 'fixture-b', name: 'Fictícia B', kilometers: 5,
          difficulty: Difficulty.moderada),
      Trail(id: 'fixture-c', name: 'Fictícia C', kilometers: 8,
          difficulty: Difficulty.dificil),
    ], favorites: {'fixture-a', 'fixture-c'}));
    final summaryOriginal = summarySource.readAsBytesSync().toString();
    ProcessResult summaryRun(List<String> options) => Process.runSync(
        Platform.resolvedExecutable, ['run', 'bin/trilhas.dart', summarySource.path, ...options]);
    final aggregated = summaryRun(['--resumo', '--max=5']);
    check(aggregated.exitCode == 0 && aggregated.stderr == '' &&
        !aggregated.stdout.toString().contains(marker) &&
        !aggregated.stdout.toString().contains('fixture-a'),
        'resumo filtrado sem identificação');
    check(jsonEncode(jsonDecode(aggregated.stdout as String)) ==
        '{"total":2,"favoritas":1,"nao_favoritas":1,"por_dificuldade":{"facil":1,"moderada":1,"dificil":0}}',
        'resumo por dificuldade e favoritos');
    final planned = summaryRun(['--resumo', '--minutos=90', '--pausa=20']);
    check(planned.exitCode == 0 && jsonDecode(planned.stdout as String)['total'] == 1,
        'resumo aplica filtro aritmético de tempo e pausa');
    final times = summaryRun(['--minutos=90', '--pausa=15', '--resumo-tempo']);
    check(times.exitCode == 0 && times.stderr == '' &&
        jsonEncode(jsonDecode(times.stdout as String)) ==
          '{"total":2,"minimo_min":30,"maximo_min":75}',
        'resumo de duração após pausa, sem identificação');
    final none = summaryRun(['--minutos=90', '--pausa=90', '--resumo-tempo']);
    check(none.exitCode == 0 && jsonEncode(jsonDecode(none.stdout as String)) ==
        '{"total":0,"minimo_min":null,"maximo_min":null}',
        'resumo vazio sem duração inventada');
    for (final options in [
      ['--resumo-tempo'], ['--minutos=90', '--resumo-tempo', '--contagem'],
      ['--minutos=90', '--resumo-tempo', '--limit=1'],
      ['--minutos=90', '--resumo-tempo', '--saldo-tempo'],
    ]) {
      final invalid = summaryRun(options);
      check(invalid.exitCode == 2 && invalid.stdout == '',
          'resumo de duração recusa combinação incompatível');
    }
    final bands = summaryRun(['--minutos=120', '--resumo-faixas-tempo']);
    check(bands.exitCode == 0 && bands.stderr == '' &&
        jsonEncode(jsonDecode(bands.stdout as String)) ==
          '{"total":3,"ate_30_min":1,"de_31_a_60_min":0,"de_61_a_120_min":2,"acima_120_min":0}',
        'faixas de tempo exclusivas e inclusivas');
    final filteredBands = summaryRun(['--minutos=90', '--pausa=15', '--resumo-faixas-tempo']);
    check(filteredBands.exitCode == 0 &&
        jsonDecode(filteredBands.stdout as String)['total'] == 2 &&
        !filteredBands.stdout.toString().contains(marker),
        'faixas respeitam filtros e não identificam trilhas');
    final emptyBands = summaryRun(['--minutos=90', '--pausa=90', '--resumo-faixas-tempo']);
    check(emptyBands.exitCode == 0 &&
        jsonDecode(emptyBands.stdout as String).values.every((v) => v == 0),
        'faixas vazias retornam zeros');
    for (final options in [
      ['--resumo-faixas-tempo'], ['--minutos=90', '--resumo-faixas-tempo', '--resumo-tempo'],
      ['--minutos=90', '--resumo-faixas-tempo', '--limit=1'],
      ['--minutos=90', '--resumo-faixas-tempo', '--favoritar=fixture-b', '--salvar=${directory.path}/forbidden.json'],
    ]) {
      final invalid = summaryRun(options);
      check(invalid.exitCode == 2 && invalid.stdout == '',
          'faixas recusam combinação incompatível');
    }
    final nonFavorites = summaryRun(['--resumo', '--nao-favoritas']);
    check(nonFavorites.exitCode == 0 && jsonDecode(nonFavorites.stdout as String)['favoritas'] == 0 &&
        jsonDecode(nonFavorites.stdout as String)['total'] == 1, 'resumo não favoritas');
    for (final options in [
      ['--contagem'], ['--offset=0'], ['--limit=1'], ['--sem-observacoes'],
      ['--minutos=90', '--saldo-tempo'], ['--minutos=90', '--mais-longas-primeiro'],
      ['--favoritar=fixture-b', '--salvar=${directory.path}/forbidden.json'],
    ]) {
      final invalidSummary = summaryRun(['--resumo', ...options]);
      check(invalidSummary.exitCode == 2 && invalidSummary.stdout == '',
          'resumo recusa combinação incompatível');
    }
    check(!File('${directory.path}/forbidden.json').existsSync() &&
        summarySource.readAsBytesSync().toString() == summaryOriginal,
        'resumo preserva bytes e não cria exportação');
    final privateDestination = File('${directory.path}/$marker.json');
    privateDestination.writeAsStringSync('existing fixture');
    final occupied = Process.runSync(Platform.resolvedExecutable, [
      'run', 'bin/trilhas.dart', output.path,
      '--favoritar=demo', '--salvar=${privateDestination.path}',
    ]);
    check(occupied.exitCode == 2 && occupied.stdout == '' &&
        !occupied.stderr.toString().contains(marker) &&
        privateDestination.readAsStringSync() == 'existing fixture',
        'destino existente preservado sem divulgar caminho');
    final saved = Process.runSync(Platform.resolvedExecutable, [
      'run', 'bin/trilhas.dart', output.path,
      '--favoritar=demo', '--salvar=${directory.path}/$marker-novo.json',
      '--favoritas',
    ]);
    check(saved.exitCode == 0 && !saved.stderr.toString().contains(marker) &&
        jsonDecode(saved.stdout as String).single['id'] == 'demo',
        'gravação solicitada não registra caminho privado no diagnóstico');
    print('PASS: 3 entradas inválidas, 11 cenários CLI de privacidade, 16 cenários de resumo, 12 casos de títulos invisíveis, 4 casos de apresentação segura de notas, roundtrip Unicode e entradas especiais (POSIX)');
  } finally {
    directory.deleteSync(recursive: true);
  }
}
