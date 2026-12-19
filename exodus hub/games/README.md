# Como criar uma integração

Declarativo: você declara, o Exodus constrói a UI, liga o clique e salva a
config. Árvore é pasta por parte: dentro de `games/<jogo>/`, módulo de
feature mora na subpasta da sua parte, nunca pilha de arquivo solto,
igual core/ui/universal. O universal segue exatamente as
mesmas regras: é o jogo que roda em todo lugar.

Todo jogo tem o mesmo esqueleto, de responsabilidade e não de quantidade:

- `init.luau` declara: quem o jogo é (`title`, `places`/`universes`), o
  que ele mostra (`pages` → seções → componentes, cada um com `key` +
  `default` quando tem valor), `defaults`, `translations`, `fingerprint`.
- `wiring.luau` liga: handlers, `onLoad`/`onUnload`, `updateBlocked`,
  `abilities`, observe de config. `attach(declaration)` no rodapé do
  init, sem side effect.
- `deps.luau` só build e estado compartilhado, quando precisa. Jogo
  pequeno tem o esqueleto enxuto, sem arquivo vazio por formalidade.
- Módulo de feature é uma responsabilidade, nome `snake_case` dizendo o
  que é. Mesmo papel, mesmo nome em todo jogo: `remote`, `native`,
  `match`, `input`, `clock`...
- Import por id dentro do namespace do jogo e do universal; módulo novo
  entra criando o arquivo, sem lista pra editar. Registre o jogo no
  registry e rode a validação.

## Contrato

- O jogo só recebe a `api` pública: config, notify, scope, character,
  scheduler, services, player, env, import do próprio namespace e do
  universal, capacidades de UI prontas e log. Jogo não cria GUI — declara.
  Componente `custom` é a válvula pro caso que o pronto não resolve.
- Config tem dono: o jogo só mexe nas próprias chaves. Key existente não se
  renomeia sem migração.
- Descrição só onde é útil, curta e explicativa. Nome diz o que faz.
- Mini UI começa sempre oculta e só aparece se o jogador habilitar
  manualmente; toda mini tem o conjunto completo de configs (mostrar,
  tamanho, formato, invisível, transparência, mover, travar).
- Sem explicação no código, sem código sem seção, config no início e
  por tipo: o formatter impõe, quem escreve não decide formato.

## Hierarquia

Filho é sobre o pai, mas não depende dele estar ligado — hierarquia é
organização, nunca trava. Filho normal (`parentKey` ou `children` inline)
recolhe no `^` do pai. Filho de seção (`sectionChild = true`) é sempre
visível e fica logo depois daquilo que serve: a opção acima ou o grupo
acima. Posição é significado, então filho de seção nunca fica depois de
opção alheia. Os dois são mutuamente exclusivos com as outras formas de
parentesco, o pai mora na mesma página e ciclo é erro de validação.
