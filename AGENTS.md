# Regras de manutenção do Exodus Hub

Só o útil e atemporal mora aqui: princípios, contratos e regras que continuam
valendo se a implementação trocar. Detalhe de implementação atual, histórico e
nome de módulo passageiro não entram — isso apodrece. Mesma regra pra qualquer
MD do repo e pra teste/validação: teste não sabe qual módulo é qual; ele cobra
contrato e comportamento descobertos da estrutura, não lista hardcoded.
Exceção só onde a implementação obviamente muda muito e o teste específico é
o ponto.

## Código

- Sem explicação no código, em Luau e em Python. Título é
  `-- [[ nome do arquivo ]]`, seção é `-- seção`, diretiva é `--!`, e
  só. Banner decorativo e frase explicativa não existem. O formatter
  remove o resto e impõe o resto: quem escreve não decide formato.
- Título e `--!` colados, sem linha entre eles; a linha em branco fica
  abaixo do bloco título+diretiva. Linha em branco só abaixo desse
  bloco, abaixo da config, acima de seção e acima do último return do
  módulo. Fora disso, nenhuma: quem mantém legível é minificação e
  indentação, não linha em branco.
- Sem código sem seção: todo bloco vive sob uma seção, várias seções
  por parte. Seção separa o código em blocos por parte/tipo e nomeia
  aquela parte; seção genérica cobrindo centenas de linhas não
  organiza nada e não vale. Seção organiza código, não só
  declaração: corpo de função, lógica e handler também vivem em
  blocos por seção. Sem exagero: seção separa parte real, nunca tipo
  primitivo. Config de módulo é `local config`, minúsculo,
  organizado em partes por papel, seção pra cada parte.
  Código minúsculo, a não ser que seja proposital (texto etc.).
- Formatter não se muda: ninguém além do Repp35 toca numa linha dele
  sem revisão ou permissão explícita dele. Ele nunca deve mudar, não
  tem motivo pra mudar, é universal e não se prende a estrutura
  nenhuma. Detalhe em `exodus hub/indeed/formatter.md`. Corrigir
  formato é corrigir a regra no formatter e rodar ele; nunca arquivo
  por arquivo na mão.

## Entrega

- Direto na main, um commit por solicitação. Sem branch, sem PR.
- Documentação só muda quando o usuário pede explicitamente.
- Gerado não se edita na mão; o Action regenera e valida a cada mudança.
- Validação é um comando só, que avalia o hub inteiro e agrupa os erros:
  `python3 "exodus hub/indeed/validate.py" --require-tools`.
  Não crie teste de funcionalidade por feature.

## Princípios

- **Declarativo.** Jogo/universal declara páginas, seções e componentes com
  `key` + `default`; UI, schema e persistência nascem da declaração. Opção
  nova é um lugar só. Todo jogo tem o mesmo esqueleto: `pages` declara,
  `lifecycle` liga; universal é um jogo como os outros, roda em todo
  lugar, sem caso especial.
- **Permissão por construção.** Jogo/universal só recebem a `api` pública.
  Só código de UI cria GUI. Global de executor só pela porta única de env,
  nunca global nu. Acesso privado é dado separado da lógica; ausência de
  regra é público.
- **Um módulo = um arquivo**, retorna uma tabela, id = caminho sem extensão.
  Módulo novo entra criando o arquivo na estrutura; nenhuma lista pra editar.
- **Poucos módulos, cada um completo.** Módulo é assunto inteiro e
  independente, com sua parte importante; módulos se ajudam, nenhum
  acumula função alheia nem é só repasse. Não existe modulação de
  parte: um assunto, um arquivo — método de envio um só, sync um só.
  Entrar no módulo é ter tudo que precisa ver e mexer. Excesso de
  modulação inútil, arquivo jogado e monólito fingindo um assunto
  são o mesmo erro. Nome completo e correto: nome diz o assunto
  inteiro, nem mais nem menos.
- **Árvore é pasta por tipo.** Nenhuma pasta é pilha de arquivo
  solto: quem abre qualquer pasta vê partes, cada subpasta nomeia o
  tipo e o módulo mora dentro dela; raiz de jogo só `pages` e
  `lifecycle`. Vale pra core, ui, universal, cada jogo e tooling,
  com o mesmo critério — pasta pra parte real, não pasta por
  arquivo. Mesmo papel, mesmo nome em todo jogo.
- **Cada mudança tem seu sentido.** Fusão, separação, pasta e nome
  pagam o custo fazendo diferença real — achar, mexer, entender,
  não duplicar. Seja criativo onde o padrão óbvio não resolve.
  Organizar só pra ficar bonito é erro; não mudar também é, quando
  o estado atual está ruim.
- **Bundle único.** Um arquivo contra rate limit; atualização baixa uma vez,
  agenda se o jogo bloquear (`updateBlocked`) e aplica quando liberar.
  Loader da raiz é gerado do loader interno — uma fonte só.
- **Load nunca trava.** Carregamento é agendado por orçamento dinâmico de
  tempo por frame: essencial primeiro, resto em fatias. Quase instantâneo,
  zero freeze, em qualquer jogo.
- **Sem animação de UI.** Nunca houve. Todo estado muda instantaneamente pro
  estado final íntegro. Partícula do painel não é animação de UI e fica.
- **Simples, direto, prático.** Descrição só onde é útil, curta e explicativa.
  Nome diz o que faz; se promete mais ou menos que o handler, o nome muda.
  Sem vidro, não sem transparência: toda transparência tem blur atrás.
  Interagir com componente não clareia o componente — só o contorno muda.
  Contorno é um algoritmo genérico só, que não sabe o que é menu ou mini.
- **Tema é só visual** (cor, transparência, blur, contorno, efeitos, raio, em
  tokens semânticos por elemento/estado). Estrutura, tamanho, fonte e lógica
  são fixos e não mudam com o tema.

## Hierarquia

Filho é sobre o pai, mas não depende dele estar ligado: hierarquia é
organização, nunca trava, apaga, esconde ou ignora valor. Filho normal
recolhe no `^` do pai; filho de seção é sempre visível e fica logo depois
daquilo que serve — a opção acima ou o grupo acima. Posição é significado:
nunca depois de opção alheia. Página é assunto que se procura na navegação;
seção é grupo dentro dele. Menu estático, páginas por importância; nada
aparece ou some conforme partida ou cargo.

## Mini UIs

- Toda Mini UI usa o mesmo componente e tem o conjunto completo de configs:
  mostrar, tamanho, formato (bola), invisível, transparência, permitir mover
  e travar posição. Tamanho é independente por mini; a escala geral multiplica
  sem sobrescrever o ajuste individual.
- Nenhuma Mini UI pode ser ativada ou ficar visível por padrão, em hipótese
  alguma, em nenhum jogo. Todas começam ocultas e só são habilitadas
  manualmente pelo jogador; defaults, migrações e callbacks não podem
  habilitá-las automaticamente. A visibilidade escolhida manualmente pode
  ser salva na configuração.

## Configuração

- Config tem dono: cada integração só mexe nas próprias chaves.
- Key existente não se renomeia sem migração — quebra config salva.
- Desligar libera o escopo e restaura propriedades; teardown é idempotente.
- Trabalho contínuo usa o agendador compartilhado, sem duplicação.

## Fronteiras de dependência

```
loader -> core/bootstrap -> core/* -> ui/* -> (declarações de games/universal)
games/*     -> api pública + import do próprio namespace + universal/* + core/env
universal/* -> api pública + import de universal/*
ui/*        -> core (env/config/state); NUNCA games/universal
core/*      -> NUNCA ui/games/universal (bootstrap é a única ponte)
```

Import cruzado entre jogos é erro de validação, por regra genérica de
namespace — nunca por lista de jogos. Compartilhado entre jogos nasce só do
que for idêntico de verdade; lógica parecida com dono diferente fica
separada. Dependência se lê no módulo dono, sem registro central.

## Padrões

- Arquivo/pasta `snake_case`; pasta de jogo `kebab-case`; gênero só com 2+
  jogos do gênero. Função `camelCase`; constante `UPPER_SNAKE`; key de
  config `PascalCase`, com prefixo do dono quando ambígua.
- Cabeçalho de módulo: `-- [[ nome do arquivo ]]`, `--!optimize 2`, e
  só. Sem explicação no código.
- Declaração de componente: ordem de campos `kind, title, description?, key,
  default, min/max/step ou options, parentKey/sectionChild, onChange/action`.
- Gerado tem cabeçalho de gerado e não se edita na mão.
- Formatação StyLua: Luau, coluna 160, 2 espaços, aspas duplas.
