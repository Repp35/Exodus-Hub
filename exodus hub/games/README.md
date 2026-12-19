# Como criar uma integração

Declarativo: você declara, o Exodus constrói a UI, liga o clique e salva a
config. Modulado ou não, o formato é o mesmo. Jogo simples é um arquivo
retornando a declaração; jogo grande é pasta com `init.luau` declarando e
módulos ao lado, importados por id dentro do namespace do jogo. O universal
segue exatamente as mesmas regras: é o jogo que roda em todo lugar.

A declaração diz quem o jogo é (`title`, `places`/`universes`), o que ele
mostra (`pages` → seções → componentes, cada um com `key` + `default` quando
tem valor) e os hooks opcionais que ele usa: `defaults`, `fingerprint`,
`access`, `updateBlocked` (a atualização baixa mesmo bloqueada e aplica
quando liberar), `onLoad`/`onUnload`, `minis`, `translations`,
`migrateConfig`. Registre o jogo no registry e rode a validação — módulo
novo entra só criando o arquivo, sem lista pra editar.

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

## Hierarquia

Filho é sobre o pai, mas não depende dele estar ligado — hierarquia é
organização, nunca trava. Filho normal (`parentKey` ou `children` inline)
recolhe no `^` do pai. Filho de seção (`sectionChild = true`) é sempre
visível e fica logo depois daquilo que serve: a opção acima ou o grupo
acima. Posição é significado, então filho de seção nunca fica depois de
opção alheia. Os dois são mutuamente exclusivos com as outras formas de
parentesco, o pai mora na mesma página e ciclo é erro de validação.
