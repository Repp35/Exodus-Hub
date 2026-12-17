# Refatoração da infraestrutura compartilhada

Base analisada: `e80f9ac81ff3169034edf431137f16d7d58226f4` (`main`).

## Implementações estudadas

- [Linoria — Library.lua](https://github.com/violin-suzutsuki/LinoriaLib/blob/main/Library.lua): fábrica de controles, registro de estilo e descarregamento de sinais. Serviu também de contraponto ao estado global e ao arquivo monolítico.
- [Fluent — Creator.lua](https://github.com/dawid-scripts/Fluent/blob/master/src/Creator.lua): propriedades padrão, criação de Instances e tratamento central de sinais/tema. Mantida a identidade visual do Exodus, sem importar a biblioteca ou seu motor de animação.
- [Fusion — doCleanup](https://github.com/dphfox/Fusion/blob/2790f7b6272bdf7cd0bbfee259a2f9d79ea20810/src/Memory/doCleanup.luau) e [New](https://github.com/dphfox/Fusion/blob/2790f7b6272bdf7cd0bbfee259a2f9d79ea20810/src/Instances/New.luau): recursos pertencem ao escopo desde a construção; liberação inversa. Não foi introduzido um grafo reativo.
- [Cmdr — Registry](https://github.com/Evaera/Cmdr/blob/ba4f0ffed0c3a0c90932f8e541cd362160bffd81/Cmdr/CmdrClient/Shared/Registry.luau): validação central dos campos e rejeição de registros duplicados. Mantida a descoberta automática já existente no Exodus.

## Problemas e decisões

| Problema observado no código | Mudança e motivo |
| --- | --- |
| Sessão, toolkit e localização repetiam observadores com contratos diferentes | Um evento ordenado, com snapshot de assinaturas e isolamento de erros |
| Sessão mantinha dois registros próprios de conexões | Escopos compartilhados possuem recursos, limpeza e contagem |
| Chaves de lock eram adicionadas depois de a política capturar a propriedade | Preparação dos schemas antes da validação dos contratos |
| Linker deslocava personagem depois da ordenação | Ordem topológica preservada; ativação do personagem é uma etapa explícita |
| Adaptadores reconstruíam a fronteira do jogo | Uma fronteira compartilhada entre composição, API e bind |
| Criação visual e estado local estavam duplicados | Fábrica visual comum e um adaptador de estado com contrato explícito |
| Toolkit conhecia a chave de desktop do hub | Binding genérico fornecido pela composição |
| Falhas podiam abandonar UI parcial; modais duplicavam estrutura e fechamento | Construção com rollback por escopo e um modal comum ao seletor de cor |
| Handle antigo de modal podia fechar outro modal | Fechamento vinculado à própria instância |
| Timers de preload, persistência, diagnóstico e transição sobreviviam ao dono | Tarefas pertencem aos escopos existentes |
| Descritores de opções eram copiados/congelados por múltiplas camadas | Schema publica descritores imutáveis reutilizáveis; options expõe binding de leitura |

## Revisão e limites

Revisão manual dos caminhos loader → preparação → contratos → setup → personagem → bind → UI e do encerramento inverso, inclusive falhas parciais. Foram conferidos consumidores, aliases, exports, callbacks, propriedade de configurações e recursos. A revisão também corrigiu o encaminhamento separado do domínio de persistência e de seu lifetime.

Os sistemas existentes de transporte, integridade, persistência por domínio, agendamento físico, arbitragem de propriedades, tema e algoritmos dos jogos foram preservados quando não exigiam alteração. Não foram adicionadas dependências de execução, suítes de testes nem sistemas de mocks.

Verificação mecânica limitada a sintaxe/compilação, análise estática de contratos e dependências, fronteira visual e integridade dos arquivos gerados. A compilação Luau de 189 arquivos distribuíveis e a auditoria estática de APIs, dependências e fronteiras visuais concluíram sem erros; os catálogos e o runtime foram regenerados. Nenhum comportamento visual ou de jogo foi executado no Roblox; renderização, input real, latência e APIs de executor continuam dependendo de validação nesse ambiente.
