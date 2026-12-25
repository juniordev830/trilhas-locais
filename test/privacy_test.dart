import 'dart:convert';
import 'dart:io';

import 'package:trilhas_locais/persistent_trails.dart';
import 'package:trilhas_locais/storage.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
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

    final trail = Trail(id: 'demo', name: 'Trilha 🚲', kilometers: 1,
        difficulty: Difficulty.facil, notes: 'Observação 📚\nSegunda linha');
    TrailCatalogStorage.saveNew(output, TrailCatalog([trail]));
    final restored = TrailCatalogStorage.load(output).trails.single;
    check(restored.name == trail.name && restored.notes == trail.notes,
        'Unicode válido e notas multilinha preservados');
    check(jsonDecode(output.readAsStringSync())['trilhas'].length == 1,
        'exportação JSON válida');
    print('PASS: 3 entradas recusadas, privacidade e roundtrip Unicode');
  } finally {
    directory.deleteSync(recursive: true);
  }
}
