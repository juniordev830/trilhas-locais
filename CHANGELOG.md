# Histórico de versões

## Não lançado

- Relatórios detalhados do catálogo e do planejador escapam controles de apresentação nas observações, preservando os valores JSON decodificados e a origem.

- Empacotamento recusa arquivos vinculados ou alterados durante a coleta, antes de criar o ZIP.

- Títulos recusam controles de apresentação bidirecional e separadores Unicode, sem remover caracteres válidos nem alterar o catálogo original.

- Consulta e exportação recusam chaves JSON duplicadas, inclusive equivalentes após decodificar escapes, sem expor dados do catálogo.

- Exportação de favoritos recusa campos desconhecidos no catálogo e nas trilhas, preservando extensões que não poderia serializar; consultas permanecem compatíveis.

- Resumo agregado por dificuldade e favoritos, após filtros e sem detalhes individuais.
- Biblioteca valida limites de paginação e rejeita consultas agregadas paginadas.

- Recusa diretórios, links simbólicos finais e FIFOs como entrada, antes de abrir o catálogo.

## 0.1.1

- Erros de JSON/UTF-8 não revelam o conteúdo do catálogo.
- Diagnósticos da CLI omitem valores inválidos, IDs inexistentes e caminhos
  locais; a confirmação da exportação não imprime o caminho.
- Nomes e observações rejeitam Unicode incompleto, inclusive escapes JSON;
  emojis válidos e observações multilinha são preservados.
- Verificação de pacote fonte reproduzível e regressões de privacidade no CI.
