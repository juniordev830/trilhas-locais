import 'dart:io';

import 'package:trilhas_locais/pace.dart';
import 'package:trilhas_locais/storage.dart';
import 'package:trilhas_locais/persistent_trails.dart';

int parsePageNumber(String argument, String option, int min, int max) {
  final text = argument.substring(option.length + 1);
  final value = RegExp(r'^[0-9]+$').hasMatch(text) ? int.tryParse(text, radix: 10) : null;
  if (value == null || value < min || value > max) {
    throw FormatException('$option exige um inteiro de $min a $max');
  }
  return value;
}

double parseNumber(String argument, String option) {
  final value = double.tryParse(argument.substring(option.length + 1));
  if (value == null) throw FormatException('$option exige um numero');
  return value;
}

int parseInteger(String argument, String option) {
  final value = int.tryParse(argument.substring(option.length + 1));
  if (value == null) throw FormatException('$option exige um inteiro');
  return value;
}

void main(List<String> args) {
  try {
    const usage =
        'Uso: dart run bin/trilhas.dart catalogo.json '
        '[--min=2] [--max=5] [--dificuldade=facil] [--favoritas|--nao-favoritas] [--busca=termo] '
        '[--minutos=90] [--ritmo=4] [--pausa=20] [--min-caminhada=30] [--ida-e-volta] [--saldo-tempo] [--mais-longas-primeiro] '
        '[--offset=0] [--limit=100] [--contagem|--resumo|--resumo-tempo|--resumo-faixas-tempo] [--sem-observacoes] '
        '[--favoritar=id | --desfavoritar=id] [--salvar=novo.json]';
    if (args.length == 1 && (args.single == '--help' || args.single == '-h')) {
      stdout.writeln(usage);
      return;
    }
    if (args.isEmpty) throw FormatException(usage);

    double? minKm;
    double? maxKm;
    Difficulty? difficulty;
    bool onlyFavorites = false;
    bool onlyNonFavorites = false;
    int? availableMinutes;
    double? speedKmH;
    int? reserveMinutes;
    int? minimumWalkingMinutes;
    bool roundTrip = false;
    bool showTimeBalance = false;
    bool longestFirst = false;
    String? favoriteToAdd;
    String? favoriteToRemove;
    String? destination;
    String? search;
    bool countOnly = false;
    bool summaryOnly = false;
    bool timeSummaryOnly = false;
    bool timeBandsOnly = false;
    bool includeNotes = true;
    int? offset;
    int? limit;
    final seen = <String>{};

    for (final arg in args.skip(1)) {
      final option = arg.split('=').first;
      if (!seen.add(option)) {
        throw FormatException('Opcao duplicada: $option');
      }
      if (arg.startsWith('--min=')) {
        minKm = parseNumber(arg, '--min');
      } else if (arg.startsWith('--max=')) {
        maxKm = parseNumber(arg, '--max');
      } else if (arg.startsWith('--dificuldade=')) {
        final name = arg.substring('--dificuldade='.length);
        final options = Difficulty.values.where((value) => value.name == name);
        if (options.isEmpty) throw FormatException('Dificuldade invalida');
        difficulty = options.single;
      } else if (arg.startsWith('--busca=')) {
        search = arg.substring('--busca='.length);
      } else if (arg.startsWith('--offset=')) {
        offset = parsePageNumber(arg, '--offset', 0, 2147483647);
      } else if (arg.startsWith('--limit=')) {
        limit = parsePageNumber(arg, '--limit', 1, 1000);
      } else if (arg == '--contagem') {
        countOnly = true;
      } else if (arg == '--resumo') {
        summaryOnly = true;
      } else if (arg == '--resumo-tempo') {
        timeSummaryOnly = true;
      } else if (arg == '--resumo-faixas-tempo') {
        timeBandsOnly = true;
      } else if (arg == '--sem-observacoes') {
        includeNotes = false;
      } else if (arg == '--favoritas') {
        onlyFavorites = true;
      } else if (arg == '--nao-favoritas') {
        onlyNonFavorites = true;
      } else if (arg.startsWith('--minutos=')) {
        availableMinutes = parseInteger(arg, '--minutos');
      } else if (arg.startsWith('--pausa=')) {
        reserveMinutes = parseInteger(arg, '--pausa');
      } else if (arg.startsWith('--min-caminhada=')) {
        minimumWalkingMinutes = parsePageNumber(arg, '--min-caminhada', 0, 720);
      } else if (arg == '--ida-e-volta') {
        roundTrip = true;
      } else if (arg == '--mais-longas-primeiro') {
        longestFirst = true;
      } else if (arg == '--saldo-tempo') {
        showTimeBalance = true;
      } else if (arg.startsWith('--ritmo=')) {
        speedKmH = parseNumber(arg, '--ritmo');
      } else if (arg.startsWith('--favoritar=')) {
        favoriteToAdd = arg.substring('--favoritar='.length);
      } else if (arg.startsWith('--desfavoritar=')) {
        favoriteToRemove = arg.substring('--desfavoritar='.length);
      } else if (arg.startsWith('--salvar=')) {
        destination = arg.substring('--salvar='.length);
        if (destination.isEmpty) {
          throw FormatException('Informe um arquivo de saida');
        }
      } else {
        throw FormatException('Parametro desconhecido; consulte --help');
      }
    }

    if ([countOnly, summaryOnly, timeSummaryOnly, timeBandsOnly].where((v) => v).length > 1) {
      throw FormatException('Escolha apenas um tipo de resumo ou contagem');
    }
    if ((timeSummaryOnly || timeBandsOnly) && availableMinutes == null) {
      throw FormatException('Resumo de tempo exige --minutos');
    }
    final aggregateOnly = countOnly || summaryOnly || timeSummaryOnly || timeBandsOnly;
    if (longestFirst && (availableMinutes == null || aggregateOnly)) {
      throw FormatException('--mais-longas-primeiro exige --minutos e uma consulta detalhada');
    }
    if (speedKmH != null && availableMinutes == null) {
      throw FormatException('--ritmo exige --minutos');
    }
    if (reserveMinutes != null && availableMinutes == null) {
      throw FormatException('--pausa exige --minutos');
    }
    if (minimumWalkingMinutes != null && availableMinutes == null) {
      throw FormatException('--min-caminhada exige --minutos');
    }
    if (roundTrip && availableMinutes == null) {
      throw FormatException('--ida-e-volta exige --minutos');
    }
    if (showTimeBalance && availableMinutes == null) {
      throw FormatException('--saldo-tempo exige --minutos');
    }
    if (favoriteToAdd != null && favoriteToRemove != null) {
      throw FormatException('Escolha somente uma alteracao de favorito');
    }
    final changingFavorite = favoriteToAdd != null || favoriteToRemove != null;
    if (onlyNonFavorites && (onlyFavorites || changingFavorite || destination != null)) {
      throw FormatException('--nao-favoritas vale apenas para consultas sem --favoritas');
    }
    if (!includeNotes && (aggregateOnly || changingFavorite || destination != null)) {
      throw FormatException('--sem-observacoes só vale para consultas detalhadas');
    }
    if (aggregateOnly && (offset != null || limit != null || showTimeBalance ||
        changingFavorite || destination != null)) {
      throw FormatException('${countOnly ? '--contagem' : timeSummaryOnly ? '--resumo-tempo' : timeBandsOnly ? '--resumo-faixas-tempo' : '--resumo'} não aceita paginação, saldo de tempo ou alterações de favoritos');
    }
    if ((offset != null || limit != null) && (changingFavorite || destination != null)) {
      throw FormatException('Paginação não pode ser combinada com alterar ou salvar favoritos');
    }
    if (changingFavorite != (destination != null)) {
      throw FormatException('Alterar favorito exige --salvar=novo.json, e vice-versa');
    }

    final source = File(args.first);
    var catalog = TrailCatalogStorage.load(source, rejectUnknownFields: changingFavorite);
    if (favoriteToAdd != null) {
      catalog = catalog.withFavorite(favoriteToAdd, true);
    } else if (favoriteToRemove != null) {
      catalog = catalog.withFavorite(favoriteToRemove, false);
    }

    if (onlyNonFavorites) {
      catalog = TrailCatalog(catalog.trails
          .where((trail) => !catalog.favorites.contains(trail.id)).toList());
    }

    final output = availableMinutes == null
        ? catalog.report(
            minKilometers: minKm,
            maxKilometers: maxKm,
            difficulty: difficulty,
            favoritesOnly: onlyFavorites,
            search: search,
            countOnly: countOnly,
            summaryOnly: summaryOnly,
            includeNotes: includeNotes,
            offset: offset ?? 0,
            limit: limit,
          )
        : TrailTimePlanner.report(
            catalog,
            availableMinutes: availableMinutes,
            reserveMinutes: reserveMinutes ?? 0,
            minimumWalkingMinutes: minimumWalkingMinutes ?? 0,
            timeSummaryOnly: timeSummaryOnly,
            timeBandsOnly: timeBandsOnly,
            roundTrip: roundTrip,
            showTimeBalance: showTimeBalance,
            longestFirst: longestFirst,
            speedKmH: speedKmH ?? 4,
            minKilometers: minKm,
            maxKilometers: maxKm,
            difficulty: difficulty,
            favoritesOnly: onlyFavorites,
            search: search,
            countOnly: countOnly,
            summaryOnly: summaryOnly,
            includeNotes: includeNotes,
            offset: offset ?? 0,
            limit: limit,
          );

    if (destination != null) {
      final file = File(destination);
      if (file.absolute.path == source.absolute.path) {
        throw FormatException('Use arquivo de saida diferente do catalogo original');
      }
      TrailCatalogStorage.saveNew(file, catalog);
      stderr.writeln('Catalogo salvo no arquivo solicitado');
    }
    stdout.writeln(output);
  } on FormatException catch (error) {
    stderr.writeln('Erro: $error');
    exitCode = 2;
  } on ArgumentError catch (error) {
    stderr.writeln('Erro: $error');
    exitCode = 2;
  } on FileSystemException {
    stderr.writeln('Erro: Nao foi possivel ler ou criar o arquivo solicitado');
    exitCode = 2;
  }
}
