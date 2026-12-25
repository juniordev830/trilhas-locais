# Histórico de versões

## 0.1.1

- Erros de JSON/UTF-8 não revelam o conteúdo do catálogo.
- Diagnósticos da CLI omitem valores inválidos, IDs inexistentes e caminhos
  locais; a confirmação da exportação não imprime o caminho.
- Nomes e observações rejeitam Unicode incompleto, inclusive escapes JSON;
  emojis válidos e observações multilinha são preservados.
- Verificação de pacote fonte reproduzível e regressões de privacidade no CI.
