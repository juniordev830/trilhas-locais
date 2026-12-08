# Planejamento de ida e volta

A opção `--ida-e-volta` exige `--minutos`. Use-a apenas quando a distância cadastrada representa a ida e o retorno percorre a mesma distância no ritmo estimado.

A opção dobra a distância usada no cálculo, antes de arredondar para cima. A pausa continua sendo uma única reserva do orçamento. O limite `--max`, a validação de 500 km, o campo `distancia_km` e o catálogo continuam usando a distância cadastrada; só o tempo estimado e a seleção pelo orçamento podem mudar. Sem a opção, a saída continua igual.

Com 4 km inventados a 4 km/h e 15 minutos de pausa, o percurso cabe em 90 minutos sem a opção (60 minutos estimados), não cabe em 90 com a opção e cabe exatamente em 135 (120 minutos estimados). Busca e demais filtros continuam combináveis. Usar a opção sem minutos deve falhar sem criar saída nem alterar a entrada. A estimativa não é uma avaliação de segurança nem uma recomendação de rota.
