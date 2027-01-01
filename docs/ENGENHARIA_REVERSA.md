# Engenharia reversa e estudo — Trilhas Locais

## Objetivo e fluxo

Catálogo local de trilhas e planejamento por ritmo. bin/trilhas.dart liga os comandos ao catálogo persistente e storage.dart cuida do arquivo. pace.dart estima tempo a partir das entradas disponíveis. Os diagnósticos
da CLI não repetem valores inválidos, IDs de favoritos inexistentes ou
caminhos locais; os relatórios JSON solicitados mantêm os campos previstos.
Catálogo e planejador compartilham validação dos parâmetros de relatório
e agregação por dificuldade e favoritos; filtros são aplicados antes de
contar, sem detalhes individuais ou alteração do arquivo.
`encodeDetailedReport` compartilha a proteção de apresentação do JSON
detalhado: controles DEL/C1, separadores e controles de direção são
escapados mantendo os valores decodificados. Não altera a persistência nem
substitui a proteção visual de um consumidor que decodifique os dados.

**Tecnologias identificadas** · Dart.

**Revisão de referência** · `627e658b4fec`.

## Mapa do código

| Caminho | Papel de leitura | Símbolos selecionados |
| --- | --- | --- |
| [bin/main.dart](../bin/main.dart) | Ponto de leitura para entrada ou composição | `check`, `runTests`, `main` |
| [bin/trilhas.dart](../bin/trilhas.dart) | Implementação | `main` |
| [lib/pace.dart](../lib/pace.dart) | Implementação | `TrailEstimate`, `TrailTimePlanner`, `estimateMinutes`, `plan`, `report` |
| [lib/persistent_trails.dart](../lib/persistent_trails.dart) | Implementação | `Difficulty`, `Trail`, `TrailCatalog`, `validateReportOptions`, `summarizeTrails`, `encodeDetailedReport` |
| [lib/storage.dart](../lib/storage.dart) | Implementação | `TrailCatalogStorage`, `saveNew`, `load`, `encode` |
| [lib/trails.dart](../lib/trails.dart) | Implementação | `Trail`, `TrailCatalog`, `add`, `favorite` |

## Configuração e referências

Ambiente e dependências: [pubspec.yaml](../pubspec.yaml).

## Roteiro de estudo e desenvolvimento

1. Comece pelo fluxo descrito acima e localize seus pontos de entrada no mapa. Acompanhe uma entrada válida até a transformação ou a resposta.
2. Abra um teste relacionado ao fluxo e descreva qual regra ele protege. Compare o tratamento esperado para entradas válidas, inválidas e nos limites.
3. Ao adicionar uma regra, determine qual módulo controla o dado e cubra o caso nesse nível. Em seguida, confira o efeito no comando, na API ou na interface de entrada.

**Pergunta de entrevista**

Quais entradas deveriam alterar a previsão de duração, mantendo o percurso original?

## Testes versionados

Arquivos para começar a leitura dos cenários de teste: [test/catalog_test.dart](../test/catalog_test.dart), [test/pace_test.dart](../test/pace_test.dart), [test/storage_test.dart](../test/storage_test.dart) e [test/privacy_test.dart](../test/privacy_test.dart).

Os comandos e versões de runtime usados no CI ficam em [.github/workflows/ci.yml](../.github/workflows/ci.yml).

[Voltar ao README](../README.md).

O modo `--resumo-tempo` de planejamento retorna o total e as durações estimadas mínima e máxima das alternativas filtradas, sem detalhes individuais. Em conjunto vazio, os limites são nulos. O cálculo não é uma avaliação de segurança de rota.

O modo `--resumo-faixas-tempo` usa as mesmas alternativas filtradas para contabilizar quatro faixas de duração exclusivas (até 30, 31–60, 61–120 e acima de 120 minutos), sem dados individuais. Não altera o catálogo.
