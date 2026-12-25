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

    final trail = Trail(id: 'demo', name: 'Trilha 🚲', kilometers: 1,
        difficulty: Difficulty.facil, notes: 'Observação 📚\nSegunda linha');
    TrailCatalogStorage.saveNew(output, TrailCatalog([trail]));
    final restored = TrailCatalogStorage.load(output).trails.single;
    check(restored.name == trail.name && restored.notes == trail.notes,
        'Unicode válido e notas multilinha preservados');
    check(jsonDecode(output.readAsStringSync())['trilhas'].length == 1,
        'exportação JSON válida');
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
    print('PASS: 3 entradas inválidas, 11 cenários CLI de privacidade, roundtrip Unicode e entradas especiais (POSIX)');
  } finally {
    directory.deleteSync(recursive: true);
  }
}
