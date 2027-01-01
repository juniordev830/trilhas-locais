# Trilhas Locais

**Navegação** · [Funcionalidades](#funcionalidades) · [Executar](#executar) · [Escopo atual](#escopo-atual) · [Código e estudo](docs/ENGENHARIA_REVERSA.md)

MVP demonstrativo em **Dart 3**, para catalogar percursos cadastrados manualmente, filtrando por distância, dificuldade e favoritos — **sem coletar geolocalização**.

## Funcionalidades

- Cadastrar percursos no catálogo JSON (ID, nome, distância, dificuldade e observações).
- Validar nomes, IDs e distâncias positivas e finitas. Nomes devem conter pelo menos uma letra, número, símbolo ou sinal de pontuação; espaços, marcas combinantes isoladas e caracteres de formato sozinhos não constituem um título.
- Filtrar pela faixa de distância informada e por dificuldade (`facil`, `moderada`, `dificil`).
- Gerenciar favoritos com estado imutável e exportar um catálogo JSON atualizado para **novo arquivo**, sem sobrescrever o original.
- Buscar trecho do nome ou ID, sem distinguir maiúsculas e acentos.
- Ordenar resultados por distância, nome e ID (desempate antes da paginação).
- Consultar contagens e resumo por dificuldade e favoritos sem listar registros individuais.
- Testar que filtro de até 5 km exclui percurso de 7,2 km.

## Arquitetura e fluxo dos dados

<!-- mapa-arquitetura: referencia-2026-12-17 -->
```mermaid
flowchart TD
    subgraph MAPA["Fluxo do projeto"]
        subgraph ui["Interface de terminal"]
            cli("Argumentos, diagnóstico sem valores privados e saída JSON<br/>bin/trilhas.dart")
        end
        subgraph domain["Catálogo e planejamento"]
            catalog("Validação, favoritos, resumo e JSON de apresentação<br/>lib/persistent_trails.dart")
            time("Estimativa, faixa e resumos de duração<br/>lib/pace.dart")
            time -->|"reusa filtros"| catalog
        end
        subgraph data["Arquivos locais"]
            io("Leitura de arquivo regular, JSON inequívoco e gravação<br/>lib/storage.dart")
            source("Catálogo de exemplo<br/>examples/trilhas.json")
            export("Novo arquivo com favoritos<br/>Destino de --salvar · modo 0600 Linux/macOS")
            pack("Fontes permitidas · leitura verificada<br/>tools/package_source.py")
            zip("ZIP reproduzível")
            pack -->|"reconfere fontes; ZIP temporário validado e publicação exclusiva"| zip
            io -->|"lê"| source
            io -.->|"grava se formato conhecido"| export
        end
        cli -->|"carrega ou salva"| io
        cli -->|"consulta ou altera favorito"| catalog
        cli -->|"filtra duração mínima e orçamento"| time
        io -->|"restaura catálogo"| catalog
    end

    classDef terminal fill:#DCEBFA,stroke:#54779D,color:#172B41,rx:8px,ry:8px
    classDef rules fill:#DDF0E5,stroke:#51846D,color:#183A2B,rx:8px,ry:8px
    classDef files fill:#FBE8D7,stroke:#A37549,color:#462E1B,rx:8px,ry:8px
    class cli terminal
    class catalog,time rules
    class io,source,export,pack,zip files
    style ui fill:#F1F6FD,stroke:#54779D,color:#172B41,rx:12px,ry:12px
    style domain fill:#EFF8F2,stroke:#51846D,color:#183A2B,rx:12px,ry:12px
    style data fill:#FFF6ED,stroke:#A37549,color:#462E1B,rx:12px,ry:12px
    style MAPA fill:#e4e8fb,stroke:#9b8cba,color:#232642,rx:14,ry:14
```

A [CLI](bin/trilhas.dart) carrega os dados com [storage.dart](lib/storage.dart).
A [consulta](lib/persistent_trails.dart) e o [planejador](lib/pace.dart) aplicam
os filtros antes da paginação; a saída pode listar as trilhas, informar
a contagem ou resumir por dificuldade e favoritos. Ao alterar um favorito, a gravação exige um arquivo novo e
preserva o original. Nenhum desses fluxos consulta mapas ou GPS.

## Executar

Requer SDK Dart 3.3 ou superior:

```bash
dart pub get
dart analyze
dart run test/catalog_test.dart
dart run test/pace_test.dart
dart run test/storage_test.dart
dart run bin/trilhas.dart examples/trilhas.json --max=5
dart run bin/trilhas.dart examples/trilhas.json --max=5 --dificuldade=facil --favoritas
dart run bin/trilhas.dart examples/trilhas.json --busca=mirante
```

Consulte todas as opções com `dart run bin/trilhas.dart --help` (ou
`-h`), sem indicar um arquivo de catálogo.

Use `--min=2.5 --max=5` para consultar uma faixa de distância com limites
inclusivos. Cada limite deve ser positivo e de até 500 km; se ambos forem
informados, o mínimo não pode superar o máximo. A faixa usa a distância
registrada no catálogo, mesmo com `--ida-e-volta` no planejador. Sem
`--min`, o filtro existente por distância máxima permanece igual.

O filtro `--busca=termo` aceita de 1 a 120 caracteres após normalização e funciona com os demais filtros, inclusive o planejador. Sem esse parâmetro, os resultados não mudam.

O arquivo `examples/trilhas.json` contém **percursos fictícios** sem latitude, longitude ou instruções de navegação. Não são recomendações reais para caminhada.

Para receber uma página dos resultados ordenados, use
`--offset=10 --limit=5`. O deslocamento (0 a 2147483647) conta os resultados
a pular e o limite (1 a 1000) indica o máximo a retornar. Sem deslocamento,
a consulta começa no primeiro resultado; sem limite, devolve todos os
resultados restantes. O catálogo e o planejador aplicam os filtros primeiro,
mantêm o mesmo formato JSON e retornam `[]` se a página estiver vazia.
A paginação não pode ser combinada com alterações ou gravação de favoritos.

Para consultar ou compartilhar apenas a quantidade de trilhas, use
`--contagem`. A saída é um objeto JSON, por exemplo `{"total":2}`, sem nomes,
IDs ou observações. São contadas todas as trilhas que passam pelos filtros
(inclusive o orçamento de tempo do planejador). A opção é somente leitura
e não pode ser combinada com paginação, saldo de tempo ou alterações de
favoritos.

```bash
dart run bin/trilhas.dart examples/trilhas.json --minutos=90 --favoritas --contagem
```

Para conferir a distribuição sem listar registros individuais, utilize
`--resumo` (alternativa a `--contagem`):

```bash
dart run bin/trilhas.dart examples/trilhas.json --resumo
```

A resposta contém somente `total`, `favoritas`, `nao_favoritas` e
`por_dificuldade` (com `facil`, `moderada` e `dificil`, inclusive
categorias de valor zero). O total corresponde ao conjunto **após todos
os filtros**, incluindo o orçamento aritmético do planejador quando
solicitado. Não publica nomes, IDs, observações ou distâncias
individuais, mas uma contagem de grupos muito pequenos não garante
anonimato. É uma operação somente leitura e não aceita paginação,
`--contagem`, `--sem-observacoes`, saldo de tempo, ordenação por tempo
decrescente ou alterações de favoritos. A biblioteca aplica os mesmos
limites de paginação da CLI e rejeita paginação nas consultas agregadas.

## Escopo atual

É um catálogo de domínio com CLI e testes, **com persistência local de favoritos por exportação de JSON**. Ainda não há Flutter, mapa ou sincronização automática. Não monitora a posição do usuário. Rotas reais, mapas offline e interface móvel acessível são evoluções futuras.


## Planejador de tempo de caminhada

É possível combinar limite de tempo e ritmo médio estimado, além dos filtros existentes:

```bash
dart run test/pace_test.dart
dart run bin/trilhas.dart examples/trilhas.json --minutos=90 --ritmo=4
dart run bin/trilhas.dart examples/trilhas.json --minutos=90 --ritmo=5 --dificuldade=facil --favoritas
```

O planejador calcula `ceil(distância_km / ritmo_km_h × 60)` minutos. Apenas percursos que cabem no tempo informado aparecem no resultado. O ritmo deve estar entre 1 e 12 km/h e o limite entre 1 e 720 minutos. As estimativas **não consideram elevação, terreno, clima, descanso, trânsito ou segurança**. Não são rotas reais nem orientações de navegação.

Para comparar quanto tempo ainda sobra em cada opção, use
`--minutos=90 --pausa=20 --saldo-tempo`. O JSON acrescenta `saldo_min`,
que é o tempo disponível menos a pausa e a duração estimada da caminhada.
A opção só funciona no planejador e respeita `--ida-e-volta`. Sem ela, o
formato do JSON não muda.

Use `--mais-longas-primeiro` com `--minutos` para ver primeiro as trilhas
com maior tempo estimado que cabem no orçamento. A ordenação ocorre depois
dos filtros e antes da paginação, com empate por ID. Sem essa opção,
o planejador mantém a ordem do menor para o maior tempo.

Para explorar trilhas ainda não favoritadas, use `--nao-favoritas`.
O filtro vale no catálogo e no planejador, antes de contar ou paginar.
Não pode ser combinado com `--favoritas` nem com alterações de favoritos.

```bash
dart run bin/trilhas.dart examples/trilhas.json --minutos=90 --nao-favoritas --contagem
```

## Salvar favoritos localmente

O comando de consulta não altera arquivos. Para incluir ou retirar um favorito, informe **um novo caminho de saída**. Isso preserva o arquivo original e permite usar o exportado em consultas futuras.

```bash
dart run bin/trilhas.dart examples/trilhas.json --favoritar=trilha-02 --salvar=trilhas-atualizadas.json
dart run bin/trilhas.dart trilhas-atualizadas.json --favoritas
dart run bin/trilhas.dart trilhas-atualizadas.json --desfavoritar=trilha-02 --salvar=trilhas-revisadas.json
```

O programa recusa sobrescrever arquivos existentes, inclusive o próprio catálogo de entrada. A exportação normalmente usa JSON indentado. Se apenas a versão compacta couber em 1 MiB, ela é salva sem indentação (e sem quebra de linha final se atingir o limite exato); se nenhuma couber, o programa não cria o arquivo. Também rejeita IDs de favoritos inexistentes, IDs repetidos no JSON, campos inválidos e arquivos de entrada acima de **1 MiB**. Consultas e exportações recusam chaves JSON repetidas no mesmo objeto, incluindo formas equivalentes com escapes Unicode e objetos presentes em extensões, sem revelar o texto da chave. Consultas reconhecem os campos conhecidos mesmo se houver extensões válidas no JSON;
a alteração de favoritos/exportação recusa campos desconhecidos na raiz ou
nos registros, em vez de criar uma cópia que descarte esses dados. A recusa
não expõe nomes dos campos nem conteúdo. A biblioteca oferece a mesma
proteção com `TrailCatalogStorage.load(arquivo, rejectUnknownFields: true)`
antes de alterar e salvar. Não use catálogos pessoais como exemplos versionados no Git.
Em Linux e macOS, a exportação exige o comando `chmod` disponível em um PATH confiável e, antes de escrever os dados, verifica o modo privado 0600 do arquivo exclusivo vazio. Se não puder restringir as permissões, a exportação falha sem publicar o catálogo. No Windows, configure ACLs privadas. A saída permanece em texto claro; use diretórios confiáveis, sem alterações concorrentes externas.

A implementação persistente está isolada em `lib/persistent_trails.dart`, `lib/storage.dart` e `lib/pace.dart`; o núcleo legado de `lib/trails.dart` permanece compatível. Os testes do projeto podem ser executados com:

```bash
dart analyze --fatal-infos
dart run test/catalog_test.dart
dart run test/pace_test.dart
dart run test/storage_test.dart
```

O catálogo persistente aceita até 10.000 trilhas e distâncias máximas de consulta de até 500 km, coerentes com o limite dos registros. Nomes de trilhas rejeitam caracteres de controle (quebras de linha, tabulações e sequências ANSI), mantendo acentos portugueses válidos.

## Código e roteiro de estudo

Quais entradas deveriam alterar a previsão de duração, mantendo o percurso original? O [guia de engenharia reversa](docs/ENGENHARIA_REVERSA.md) reúne o mapa dos módulos e uma pergunta técnica baseada no projeto.

Mantido por [João Junior](https://github.com/juniordev830).

### Filtrar por duração mínima da caminhada

`--min-caminhada=45` exige `--minutos`; aceita um inteiro entre zero e o orçamento restante após a pausa. O limite é inclusivo e aplicado à estimativa arredondada (inclusive ida e volta), antes de ordenar, paginar e calcular totais. Não altera o catálogo. Por exemplo:

```sh
dart run bin/trilhas.dart examples/trilhas.json --minutos=90 --pausa=15 --min-caminhada=45
```

O resultado não constitui avaliação de aptidão, terreno ou segurança.

### Reservar tempo para pausas

```sh
dart run bin/trilhas.dart examples/trilhas.json --minutos=90 --pausa=20
```

O filtro considera 70 minutos para caminhada. `tempo_estimado_min` não
inclui a pausa e o catálogo não é alterado. Veja a
[especificação da reserva](docs/SPEC-TEMPO-DE-PAUSA.md).

### Contar ida e volta

Se o catálogo informa só a distância da ida e o retorno tem a mesma distância,
use `--minutos=135 --pausa=15 --ritmo=4 --ida-e-volta`. A opção dobra a distância
apenas no cálculo de tempo, sem mudar `distancia_km`, `--max` ou o catálogo. Não use
em trilhas cuja distância registrada já inclui o retorno. Veja a
[especificação de ida e volta](docs/SPEC-IDA-E-VOLTA.md).

### Compartilhar sem observações

Use `dart run bin/trilhas.dart examples/trilhas.json --sem-observacoes` para
omitir o campo `observacoes` do JSON. O catálogo e o planejador mantêm os
demais campos, filtros e paginação. A opção não modifica arquivos e não se
combina com `--contagem` ou com a alteração de favoritos.

## Privacidade e pacote fonte (0.1.1)

Erros de sintaxe JSON ou UTF-8 não exibem trechos do catálogo.
Os comandos também não repetem valores inválidos de opções, IDs de favoritos
inexistentes ou caminhos de arquivos nos diagnósticos. A confirmação da
exportação não imprime o caminho. O relatório JSON solicitado continua
contendo os campos permitidos pelos filtros: nenhuma anonimização automática
de nomes e IDs é feita. Nomes e
observações recusam pares substitutos Unicode incompletos, mesmo em escapes
JSON. Títulos (nomes) também recusam controles C0/C1, DEL, separadores de
linha/parágrafo e controles explícitos de direção bidirecional, evitando que
o texto simule outras linhas ou reordene visualmente o relatório. Letras de
idiomas com escrita da direita para a esquerda, emojis válidos (inclusive
sequências com ZWJ) e observações multilinha permanecem compatíveis.
Nos relatórios JSON detalhados do catálogo e do planejador, controles DEL/C1,
separadores de linha/parágrafo e controles explícitos de direção bidirecional
nas observações são representados por escapes Unicode. Isso protege a
visualização direta do JSON, sem alterar o valor decodificado, emojis,
acentuação, escapes literais ou o arquivo de entrada. O consumidor que
decodificar as observações para exibição deverá aplicar sua própria proteção
visual; o relatório não anonimiza nem sanitiza o valor decodificado.
A entrada deve ser um arquivo regular; diretórios, links simbólicos finais
e FIFOs são recusados antes de abrir o catálogo. Essa verificação não é
proteção contra troca simultânea do caminho: use diretórios confiáveis.
A proteção não anonimiza campos em relatórios detalhados: use
`--contagem` ou `--sem-observacoes` conforme o objetivo e mantenha catálogos
em pastas privadas de confiança. A exportação não oferece criptografia
nem transação contra falhas de energia ou alterações externas de diretório.

Com Dart 3.5.4 e Python 3, gere e valide o pacote local:

```sh
python3 tools/package_source.py
python3 tools/verify_source.py
```

O ZIP inclui apenas fontes, testes, exemplos fictícios e documentação.
Antes de criar o ZIP, o empacotador recusa arquivos não regulares, links
físicos múltiplos, links simbólicos, fontes acima de 2 MiB (inclusive se
crescerem durante a leitura) e alterações detectadas durante a leitura e
montagem. O ZIP temporário privado é verificado por CRC e lista de membros,
sincronizado e publicado por link físico exclusivo; falhas não deixam um ZIP
parcial no destino, nem substituem um pacote preexistente. O filesystem de
destino precisa suportar links físicos.
A comparação de identidade e metadados não garante snapshot atômico; use
checkout e diretório de destino confiáveis.
A verificação compara três arquivos, inclusive o reconstruído após extração,
executa regressões do empacotador, análise, suítes e CLI após
extração isolada, sem dependências de terceiros. Não sobrescreve arquivo
de pacote existente. Para retornar à versão anterior, reconstrua o commit
anterior em pasta separada, preservando o catálogo original.

Consulte o [histórico](CHANGELOG.md). O software ainda não possui licença
autoral declarada. O pacote é destinado à validação privada pelo mantenedor,
sem publicação comercial.

### Medição local de referência

Em Linux, Dart 3.5.4, consulta CLI `--max=5 --contagem` com registros
fictícios e distâncias de 1 km, uma execução de aquecimento e mediana de
três execuções seguintes. Inclui inicialização do processo Dart e leitura
integral do arquivo, não representa SLA nem desempenho em celular.

| Registros | Bytes | Mediana (ms) |
| ---: | ---: | ---: |
| 10 | 728 | 546,175 |
| 1.000 | 73.808 | 596,260 |
| 5.000 | 377.808 | 579,760 |

A consulta valida a entrada, filtra e ordena os registros antes de contar;
o custo cresce com o catálogo e a ordenação. O limite permanece 1 MiB e
10.000 trilhas. Nenhuma rota real ou serviço externo foi utilizado.

### Resumo das durações estimadas

`dart run bin/trilhas.dart examples/trilhas.json --minutos=90 --pausa=15 --resumo-tempo`

O relatório agrega apenas alternativas que passam por todos os filtros: total,
menor e maior duração estimada em minutos (null quando vazio). Não expõe
títulos, observações ou IDs, nem altera o catálogo. Não representa soma
de percursos, itinerário, avaliação de segurança ou anonimização.
Exige orçamento de tempo; não combina com outras agregações, paginação,
saldo, ordenação explícita ou gravação.

### Distribuição por faixas de duração

`dart run bin/trilhas.dart examples/trilhas.json --minutos=120 --resumo-faixas-tempo`

Retorna JSON agregado com `total`, `ate_30_min`, `de_31_a_60_min`,
`de_61_a_120_min` e `acima_120_min`. Cada alternativa elegível integra
uma única faixa pela duração estimada arredondada para cima; as contagens
somam o total. Um conjunto vazio retorna zeros. Os filtros, ritmo, pausa e
ida e volta são aplicados antes da contagem. Não lista trilhas, não modifica
o catálogo e não representa um itinerário ou avaliação de segurança.
As restrições de combinação são as mesmas de `--resumo-tempo`.
