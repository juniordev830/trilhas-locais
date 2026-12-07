# Reserva de tempo para pausas

Quem dispõe de 90 minutos e quer reservar 20 para pausas deve ver só
trilhas cuja caminhada estimada caiba nos 70 restantes.

- `--pausa=MINUTOS` é opcional, exige `--minutos` e aceita inteiros
  de zero até o orçamento total. Igual ao orçamento resulta em lista vazia.
- A reserva é descontada uma vez. O campo `tempo_estimado_min`
  continua representando apenas caminhada; filtros e ordenação não mudam.
- Sem a opção, a CLI e a biblioteca mantêm o comportamento existente.
  Argumentos inválidos falham sem escrever arquivos.
- A estimativa é aritmética, não usa GPS e não é indicação de segurança.

Um percurso cuja estimativa cai exatamente em um minuto inteiro deve caber no
limite correspondente. Diferenças de precisão do cálculo não somam um minuto;
frações de minuto reais continuam arredondadas para cima.
