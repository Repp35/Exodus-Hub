# Como criar uma integração

Declarativo, tipo HTML: você declara, o Exodus constrói UI, liga clique, salva
config e anima. Modulado ou não, o formato é o mesmo.

## Jogo simples: 1 arquivo

`games/<id>.luau` retornando a declaração:

```lua
return {
  title = "Meu Jogo",
  places = { 123456 },       -- ou universes = { ... }
  pages = {
    { id = "meu-jogo", title = "Meu Jogo", sections = {
      { title = "Geral", components = {
        { kind = "toggle", title = "Ativar", key = "MeuToggle", default = false,
          onChange = function(api, value) end },
        { kind = "slider", title = "Velocidade", key = "MeuSpeed", default = 16, min = 0, max = 100 },
        { kind = "button", title = "Fazer algo", action = function(api) end },
      } },
    } },
  },
}
```

A chave de config e o default nascem no componente — um lugar só. Registre o
jogo em `core/registry.luau` (id + módulo) e rode a validação.

## Jogo grande: pasta

`games/<id>/init.luau` com a mesma declaração + módulos ao lado
(`games/<id>/combat.luau` etc.), importados por id com namespace do jogo:
`import("games/<id>/combat")`. Dois jogos podem ter `utils.luau` sem brigar.

## Hooks opcionais (na mesma tabela)

`defaults`, `fingerprint = function() return bool end`, `access = "private"`
(allowlist em `access.luau`), `updateBlocked = function(api) return bool end`
(a atualização baixa mesmo bloqueada e aplica quando liberar),
`onLoad(api)` / `onUnload(api)`, `minis`, `translations`, `migrateConfig`,
`resolveDefaults`, `additions` (seção extra na página Universal).

## A api que o jogo recebe

`api.config.get/set/observe`, `api.notify(title, body, opts)` (body é string
ou `segments = { { text, color?, size?, bold?, transparency? }, ... }` para
hierarquia de texto; `opts.channel = "corner" | "toast"`), `api.scope`,
`api.character`,
`api.scheduler`, `api.services`, `api.player`, `api.env.get("globalDoExecutor")`,
`api.import(id)`, `api.ui` (capacidades prontas: markers, native ability/mouse
lock, isInputCaptured) e `api.log`. Jogo não cria GUI — só declara. Componente
`kind = "custom"` recebe kit/motion/theme para o caso que o pronto não resolve.

O universal segue exatamente as mesmas regras: é o jogo que roda em todo lugar
(`universal/init.luau` + módulos).

## Hierarquia

O hub tem uma árvore de organização que existe sempre, desenhada ou não:
hub → páginas → blocos → seções → componentes, derivada das declarações
(`core/pages` monta, a UI consome). Dois tipos de filho:

- `parentKey = "Chave"` (ou `children = { ... }` inline): filho dependente,
  abre/esconde com o `^` do pai.
- `under = "Chave"`: filho **independente** — ligado ao pai na árvore
  (indentado e menor), mas sempre visível e editável, sem depender do pai
  ligado. Ex.: o Legit do MM2 é `under = "AutoShootMurder"`.

`under` e `parentKey`/`parentId`/`parentAction` são mutuamente exclusivos.
O pai precisa existir na mesma página/bloco, sem ciclo e com profundidade
sensata (validação aponta). As linhas de árvore (guias tipo pasta) são só
desenho: a opção **Linhas de hierarquia** na Interface liga/desliga;
desligada, a hierarquia continua organizando indentação e animação.
