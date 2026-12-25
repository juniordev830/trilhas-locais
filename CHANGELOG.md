# Histórico de versões

## 0.1.1

- Erros de JSON/UTF-8 não revelam o conteúdo do catálogo.
- Nomes e observações rejeitam Unicode incompleto, inclusive escapes JSON;
  emojis válidos e observações multilinha são preservados.
- Verificação de pacote fonte reproduzível e regressões de privacidade no CI.
