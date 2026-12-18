# Regras de manutenção do Exodus Hub

## Entrega

Faça as alterações diretamente na main, em um único commit por solicitação.
Não crie branches ou pull requests. Crie ou altere documentação somente quando
o usuário pedir explicitamente (este arquivo registra a política dele).

## Validação

Um comando avalia o hub como um todo e mostra todos os erros agrupados:
`python3 "exodus hub/indeed/validate.py" --require-tools` (sintaxe, globais do
Roblox, globais de executor, API interna, config/UI, fronteira da UI, gerados).
Não crie teste de funcionalidade por feature. O Action gera `dist/` e valida a
cada mudança na main; gerados não se editam na mão.

## Arquitetura (reforma de 18/12/2026)

O Exodus é um hub de verdade: integração declarativa tipo HTML, modulada ou não
no mesmo formato. Jogo simples é um arquivo (`games/<id>.luau`); jogo grande é
pasta com `init.luau` + módulos. O universal é um jogo como os outros
(`universal/init.luau` + módulos), só roda em todo lugar.

- **Loader** (`loader.luau`): baixa o bundle (`dist/runtime.json`, um arquivo só
  contra rate limit), seleciona o jogo, compila módulos com `import(id)` e roda
  tudo antes de qualquer UI aparecer. Sem notificação (só aviso mínimo de erro
  antes da UI). Atualização: checa `dist/index.json` a cada 10s sem baixar
  repetido; bundle novo baixa uma vez e só aplica quando o jogo não estiver
  bloqueado (`updateBlocked`). Fechar: animação da UI primeiro, teardown depois.
- **Core** (`core/`): bootstrap, config (schema inferido das declarações,
  persistência compatível), session, lifetime (um scope), character, scheduler,
  pages do sistema, services, diagnostics, registry, env.
- **Permissão por construção**: jogo/universal só recebem a `api` pública
  (config, notify, scope, character, scheduler, services, player, env, import
  do próprio namespace + universal, capacidades de UI prontas). Só código de
  `ui/` cria GUI; a validação aponta quem furar. Acesso privado fica em
  `access.luau` (ausência de regra = público).
- **UI** (`ui/`): um sistema de motion (`ui/motion.luau`, único lugar com
  TweenService), uma notificação (corner/toast = mesmo card), modal animado,
  componentes declarativos. Jogos declaram páginas/seções/componentes com
  `key` + `default`; o schema de config nasce daí. Componente `custom` é a
  única válvula, recebendo kit/motion/theme.
- **Módulos**: cada `.luau` retorna uma tabela; id = caminho sem extensão
  (`games/mm2/combat`). Sem `__contract`/`__config`. Globais de executor só via
  `core/env` (`env.get("nome")`), nunca globais nus.
- **Gerados**: `dist/index.json` + `dist/runtime.json` pelo
  `indeed/tools/build_hub_catalog.py`. Catálogos `.luau` não existem mais.

## Regras que continuam valendo

- Menu estático, páginas ordenadas por importância; nada aparece/some conforme
  partida ou cargo.
- Toda Mini UI usa o mesmo componente, com formato, cor, indicador e tamanho
  configuráveis; transições animadas. Cada Mini UI tem tamanho independente; a
  escala geral multiplica sem sobrescrever ajustes individuais.
- Páginas de uma coluna usam a mesma largura e centralização; duas colunas
  mantêm seus lados.
- Configurações têm dono: cada integração só mexe nas próprias chaves.
  Desligar libera o escopo e restaura propriedades; teardown é idempotente.
- Universais contínuos usam o agendador compartilhado, sem trabalho duplicado.
- Ícones internos usam a máscara gerada e a cor do tema `#DCE6FF`.
- Localização distingue metadados do servidor da aproximação do endpoint.
- Formatação StyLua: Luau, coluna 160, 2 espaços, aspas duplas.
