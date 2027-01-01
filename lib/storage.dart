import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'persistent_trails.dart';

/// Dados manuais locais: nunca consulta GPS, mapas ou serviços remotos.
class TrailCatalogStorage {
  static const int maxInputBytes = 1024 * 1024;

  /// Queries tolerate future fields; a rewrite must not silently discard them.
  static TrailCatalog load(File source, {bool rejectUnknownFields = false}) {
    // Check before opening: a FIFO may block indefinitely waiting for a writer.
    // Do not follow a final symbolic link. Parent directories must be trusted.
    if (FileSystemEntity.typeSync(source.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FormatException('Catalogo deve ser um arquivo regular');
    }
    if (!Platform.isWindows && (source.statSync().mode & 0xf000) != 0x8000) {
      throw FormatException('Catalogo deve ser um arquivo regular');
    }
    final input = source.openSync(mode: FileMode.read);
    late final Object? decoded;
    try {
      final bytes = BytesBuilder(copy: false);
      while (true) {
        final remaining = maxInputBytes + 1 - bytes.length;
        if (remaining <= 0) {
          throw FormatException('Catalogo excede o limite de 1 MiB');
        }
        final chunk = input.readSync(remaining > 8192 ? 8192 : remaining);
        if (chunk.isEmpty) break;
        bytes.add(chunk);
        if (bytes.length > maxInputBytes) {
          throw FormatException('Catalogo excede o limite de 1 MiB');
        }
      }
      late final String raw;
      try {
        raw = utf8.decode(bytes.takeBytes(), allowMalformed: false);
        decoded = jsonDecode(raw);
      } on FormatException {
        // Dart's parser attaches the original source to FormatException.
        // Never expose catalog contents through diagnostic output.
        throw FormatException('Catalogo com JSON ou UTF-8 invalido');
      }
      _rejectDuplicateKeys(raw);
    } finally {
      input.closeSync();
    }
    if (decoded is! Map<String, dynamic>) {
      throw FormatException('Catalogo deve ser um objeto JSON');
    }
    if (rejectUnknownFields &&
        decoded.keys.any((key) => !const {'trilhas', 'favoritas'}.contains(key))) {
      throw FormatException('Catalogo contem campos desconhecidos; exportacao recusada');
    }
    final trails = decoded['trilhas'];
    final favorites = decoded['favoritas'];
    if (trails is! List || favorites is! List) {
      throw FormatException('Esperadas listas trilhas e favoritas');
    }
    if (favorites.any((item) => item is! String)) {
      throw FormatException('Favoritas precisam ser identificadores de texto');
    }
    final ids = favorites.cast<String>();
    if (ids.toSet().length != ids.length) {
      throw FormatException('Favoritas contem IDs duplicados');
    }

    if (rejectUnknownFields && trails.any((item) =>
        item is Map<String, dynamic> && item.keys.any((key) =>
            !const {'id', 'nome', 'distancia_km', 'dificuldade', 'observacoes'}.contains(key)))) {
      throw FormatException('Trilha contem campos desconhecidos; exportacao recusada');
    }
    return TrailCatalog(
      trails.map((item) => Trail.fromJson(item)).toList(),
      favorites: ids.toSet(),
    );
  }

  // Dart's decoder validates JSON syntax but collapses duplicate keys. In
  // the already validated document, inspect only object boundaries and string
  // tokens followed by a colon. Decode key escapes exactly as jsonDecode does.
  // Iterative traversal also covers objects in arrays and unknown extensions.
  static void _rejectDuplicateKeys(String raw) {
    final objects = <Set<String>>[];
    var i = 0;
    while (i < raw.length) {
      final unit = raw.codeUnitAt(i++);
      if (unit == 0x7b) { // {
        objects.add(<String>{});
      } else if (unit == 0x7d) { // }
        objects.removeLast();
      } else if (unit == 0x22) { // string
        final start = i - 1;
        while (i < raw.length) {
          final character = raw.codeUnitAt(i++);
          if (character == 0x5c) {
            i++; // Escaped code unit, including a quote or backslash.
          } else if (character == 0x22) {
            break;
          }
        }
        final end = i;
        while (i < raw.length && const {0x20, 0x09, 0x0a, 0x0d}.contains(raw.codeUnitAt(i))) {
          i++;
        }
        if (i < raw.length && raw.codeUnitAt(i) == 0x3a) {
          final key = jsonDecode(raw.substring(start, end)) as String;
          if (!objects.last.add(key)) {
            throw FormatException('Catalogo contem chaves JSON duplicadas');
          }
        }
      }
    }
  }

  static Map<String, Object> _document(TrailCatalog catalog) {
    final favorites = catalog.favorites.toList()..sort();
    return <String, Object>{
      'trilhas': catalog.trails
          .map((trail) => <String, Object>{
                'id': trail.id,
                'nome': trail.name,
                'distancia_km': trail.kilometers,
                'dificuldade': trail.difficulty.name,
                'observacoes': trail.notes,
              })
          .toList(),
      'favoritas': favorites,
    };
  }

  /// Formato persistido e legível de volta pelo parser do catálogo.
  static String encode(TrailCatalog catalog) =>
      const JsonEncoder.withIndent('  ').convert(_document(catalog)) + '\n';

  /// Grava em arquivo NOVO. Jamais sobrescreve o catálogo de origem.
  static void saveNew(File destination, TrailCatalog catalog) {
    final document = _document(catalog);
    var bytes = utf8
        .encode(const JsonEncoder.withIndent('  ').convert(document) + '\n');
    if (bytes.length > maxInputBytes) {
      bytes = utf8.encode(jsonEncode(document));
      if (bytes.length < maxInputBytes) {
        bytes = Uint8List(bytes.length + 1)
          ..setRange(0, bytes.length, bytes)
          ..[bytes.length] = 0x0a;
      }
    }
    if (bytes.length > maxInputBytes) {
      throw FormatException('Catalogo excede o limite de 1 MiB');
    }
    destination.createSync(exclusive: true);
    try {
      // The exclusive creation reserves an empty file. Restrict permissions
      // before writing any catalog content, including personal observations.
      if (Platform.isLinux || Platform.isMacOS) {
        final ProcessResult result;
        try {
          result = Process.runSync('chmod', ['600', destination.absolute.path]);
        } on ProcessException {
          throw const FileSystemException('Nao foi possivel restringir permissoes do catalogo');
        }
        if (result.exitCode != 0 ||
            destination.statSync().mode & 0x1ff != 0x180) {
          throw const FileSystemException('Nao foi possivel restringir permissoes do catalogo');
        }
      }
      destination.writeAsBytesSync(bytes, flush: true);
    } catch (_) {
      if (destination.existsSync()) destination.deleteSync();
      rethrow;
    }
  }
}
