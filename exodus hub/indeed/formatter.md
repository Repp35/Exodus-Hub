# Formatter

Ninguém além do Repp35 tem permissão pra mudar uma única linha no
formatter sem revisão ou permissão explícita dele. O formatter nunca
deve mudar e não tem motivos pra mudar.

Ele foi feito pro Exodus, mas é universal: formata qualquer Luau e não
se prende a estrutura nenhuma — não sabe o que é módulo, jogo ou pasta.

O que ele impõe, sempre igual:

- Título é `-- [[ nome do arquivo ]]`, e só. Seção é `-- seção`, uma
  palavra minúscula, e só. Diretiva `--!` fica colada abaixo do
  título; todo outro comentário sai. Sem explicação no código, sem
  banner decorativo, em Luau e em Python.
- Sem código sem seção: todo bloco vive sob uma seção. Config fica no
  início, antes só título e declarações básicas, organizada em partes
  por tipo. Nada solto fora do lugar: config fora do início é movida
  pra posição certa pela regra do formatter.
- Código minúsculo, a não ser que seja proposital (texto etc.):
  config é `local config`, nunca `CONFIG`.
- Linha em branco só abaixo do bloco título+diretiva, abaixo da
  config, acima de seção e acima do último return. Fora disso,
  nenhuma.
- Indentação e minificação pelo StyLua. Corrigir formato é corrigir a
  regra aqui e rodar; nunca arquivo por arquivo na mão.

Quem escreve código não decide formato: roda o formatter.
