# Funcionalidades do des.tino

Documento de referência com todas as funcionalidades do app, cobrindo a
versão desktop (Windows, `destino.exe`) e a versão web/PWA (site e celular,
`web/`). As duas versões compartilham o mesmo banco (Supabase Postgres) com
RLS por usuário — qualquer lançamento feito em uma aparece instantaneamente
na outra.

Legenda: **[Ambas]** funciona igual nas duas versões · **[Desktop]** só no
exe · **[Web]** só no site/PWA.

---

## 1. Conta e acesso

- **[Ambas]** Login por e-mail/senha (Supabase Auth).
- **[Web]** "Lembrar de mim" no login controla onde a sessão fica salva:
  marcado, guarda no `localStorage` e mantém o login entre fechamentos do
  navegador; desmarcado, guarda só no `sessionStorage` e expira ao fechar a
  aba/navegador.
- **[Ambas]** Criar conta nova por e-mail/senha (`/cadastro` no web) — se o
  projeto tiver confirmação de e-mail ativada, mostra aviso pra confirmar
  antes de entrar; senão, entra direto.
- **[Web]** "Esqueci minha senha" com fluxo de redefinição por e-mail
  (`/esqueci-senha`, `/reset-password`).
- **[Web]** Instalável como PWA no celular (ícone na tela inicial, abre em
  tela cheia sem barra do navegador).
- **[Web]** PWA se atualiza sozinho: ao detectar uma versão nova publicada,
  recarrega automaticamente em vez de ficar preso na versão antiga até o
  usuário fechar e reabrir o app na mão.
- **[Ambas]** Logout.

## 2. Períodos (meses)

- **[Ambas]** Cada mês é um período independente com seus próprios
  lançamentos, planejamento e saldo.
- **[Ambas]** Criar novo período ("+ Novo Período" no desktop; criado
  automaticamente ao navegar pro mês seguinte no web).
- **[Ambas]** Navegar entre meses já criados. O app e o site abrem no **mês
  atual** (ou no mais recente já começado, se o atual não existir), mesmo que
  existam meses futuros criados por parcelas de cartão.
- **[Ambas]** Dia de corte configurável (ver [Configurações](#13-configurações)) —
  define a partir de que dia do mês um lançamento importado do extrato conta
  pro mês seguinte, alinhado à data de recebimento do salário.

## 3. Lançamentos

Quatro tipos de lançamento, cada um em sua própria aba:

- **Entradas Fixas** — receitas recorrentes (salário, etc.)
- **Entradas Variáveis** — receitas pontuais
- **Saídas Fixas** — despesas recorrentes (aluguel, assinaturas)
- **Saídas Variáveis** — despesas pontuais do dia a dia

Para cada lançamento:

- **[Ambas]** Descrição, valor, categoria, forma de pagamento, data.
- **[Ambas]** 13 categorias: Alimentação, Moradia, Transporte, Saúde, Lazer,
  Educação, Vestuário, Assinaturas, Cuidados Pessoais, Viagem, Pets,
  Investimentos, Outros.
- **[Ambas]** 8 formas de pagamento: Dinheiro, Pix, Débito, Crédito, VR/VA,
  Boleto, Transferência, Outro.
- **[Ambas]** Forma de pagamento e **data do pagamento** são obrigatórias
  no lançamento — o campo de data já vem pré-preenchido com hoje (editável
  antes de salvar).
- **[Ambas]** Editar e excluir lançamentos.
- **[Ambas]** Marcar despesa/receita como "prevista" (ainda não efetivada) —
  entra no planejamento sem contar no saldo real ainda.
- **[Web]** Filtro de ordenação na tela de Lançamentos: mais recentes ↔ mais
  antigos primeiro, **pela data real do pagamento** (não pela data em que
  foi importado/cadastrado).
- **[Web]** Título do lançamento expande ao tocar, em toda lista que mostra
  descrição de lançamento (Lançamentos, histórico de fatura do cartão,
  card "Maiores gastos" do Dashboard) — em telas estreitas (mobile),
  quando o texto não cabe numa linha só, tocar no título mostra o texto
  completo (quebrando em várias linhas); tocar de novo volta a cortar
  com "...".
- **[Ambas]** Filtro por forma de pagamento — quando "Crédito" é escolhido,
  aparece um subfiltro pra restringir a um cartão específico ("Todos" ou
  o nome de cada cartão cadastrado).
- **[Ambas]** **Busca por palavras em todos os meses** (migração 058) — no
  campo de busca de Lançamentos (site) ou no botão "Buscar" ao lado de
  Exportar Excel (desktop). Todas as palavras precisam aparecer, em
  qualquer ordem, sem diferenciar acento nem maiúscula; procura também na
  descrição original do extrato, então acha lançamentos renomeados. Mostra
  a quantidade e a soma de saídas e entradas (previstos aparecem, mas ficam
  fora da soma). **[Web]** os filtros da tela valem sobre o resultado e
  tocar num lançamento abre a edição. **[Desktop]** "Abrir mês" leva ao mês
  e à aba do lançamento; a lista mostra até 150 itens, a soma usa todos.
- **[Ambas]** Percentual de cartão de crédito por lançamento (ver
  [Cartões](#4-cartões-débito-crédito-e-benefícios)).
- **[Ambas]** Trocar o **tipo** do lançamento (ex.: Entrada Variável →
  Entrada Fixa, ou Saída Fixa → Saída Variável) direto no formulário de
  edição, via seletor Fixa/Variável — muda o lançamento de aba sem
  precisar excluir e recriar. Restrito à mesma natureza (nunca troca
  entrada↔saída). **[Desktop]** o seletor só aparece durante a edição
  (uma linha "Fixa"/"Variável" abaixo de Salvar/Cancelar) — criar um
  lançamento novo continua usando o tipo da aba atual, sem escolha.

## 4. Cartões (débito, crédito e benefícios)

- **[Ambas]** Cadastro de cartões de crédito e de débito.
- **[Ambas]** **Compra parcelada real** — em vez de dividir o valor de
  cabeça e lançar já fracionado, o botão "🧾 Compra parcelada" (por cartão)
  abre um formulário (descrição, categoria, valor total, número de
  parcelas, primeira parcela) que gera e lança uma transação por mês, uma
  por parcela. A parcela do mês corrente entra como gasto real de uma vez;
  as parcelas de meses futuros entram como **previstas** (reaproveita o
  mesmo mecanismo de "previsto"/confirmação usado no resto do app) — os
  meses futuros necessários são criados automaticamente. Na lista de
  lançamentos, uma parcela aparece como "🧾 descrição (N/M)".
- **[Ambas]** "Situação dos cartões" — acompanhamento de fatura por cartão:
  gasto no ciclo aberto (ainda acumulando), fatura fechada aguardando
  pagamento (mostra o valor real até ser resolvida — não zera sozinha só
  porque um novo ciclo começou) e disponível (limite menos tudo que ainda
  não foi pago, ciclo aberto + fatura fechada).
- **[Ambas]** "Pagar Fatura" **marca** a fatura fechada como paga (fica
  registrada no histórico com todos os lançamentos originais intactos —
  eles continuam existindo e aparecendo normalmente em Lançamentos) em
  vez de apagar e consolidar tudo numa única linha. Se a fatura não for
  paga manualmente até a data de vencimento, é quitada sozinha
  automaticamente (assume paga, ex. débito automático) — verificado uma
  vez a cada abertura do app/site.
- **[Ambas]** Compra no cartão **nunca** entra no saldo/saídas/entradas
  (saldo atual, saldo acumulado, saldo após contas em aberto) — nem em
  aberto, nem depois de paga. É só controle/acompanhamento da fatura
  (Lançamentos + aba Cartões). O dinheiro saindo de verdade só é contado
  quando o pagamento da fatura aparece no **extrato da conta corrente**
  importado (ou lançado manualmente) — evita contar o mesmo gasto duas
  vezes.
- **[Ambas]** Histórico de faturas por cartão — lista as faturas já
  fechadas e resolvidas (pagas ou vencidas automaticamente), com período,
  total e data; cada fatura pode ser expandida pra ver os lançamentos que
  a compõem.
- **[Ambas]** Bloco **"Fatura em aberto"** em Lançamentos (site) e Saídas
  Variáveis (desktop), migração 057: mostra as compras no cartão de meses
  **anteriores** ao mês aberto cuja fatura ainda não foi paga, com
  quantidade e total; tocar/clicar abre a lista. É só leitura e **não soma
  no total nem nas categorias do mês** — cada compra existe uma vez só, no
  mês em que foi feita. A compra sai do bloco quando a fatura é paga (ou
  quitada sozinha no vencimento). Sem nada em aberto, o bloco não aparece.
- **[Ambas]** Saldo de benefícios (VR/VA) com controle de uso separado do
  saldo em conta.
- **[Web]** Tela dedicada "Cartões" (`/cartoes`) reúne cartões de
  crédito/débito e benefícios num só lugar (a antiga rota `/beneficios`
  redireciona pra cá).

## 5. Planejamento mensal

- **[Ambas]** Definir um valor planejado por categoria para o mês.
- **[Ambas]** Comparação visual entre planejado x realizado por categoria.
- **[Ambas]** Mesmas 13 categorias dos lançamentos (`PLAN_CATEGORIES`).
- **[Ambas]** A renda do mês é montada como **uma ou mais entradas
  esperadas**, cada uma com valor e o dia do mês em que costuma cair (ex.:
  "R$5000 no dia 5" + "R$2860 no dia 24"), em vez de um número único —
  botão "✎ Editar entradas" abre a lista pra adicionar/remover/ajustar.
  Continua sendo só uma estimativa/meta do Planejamento — **nunca lança
  nenhuma transação real**, igual Dívidas/Metas/Contas Fixas.
- **[Ambas]** Plano gerado **automaticamente** ao criar um período novo —
  sem precisar clicar em "Gerar plano do mês": as entradas de renda
  esperadas são copiadas do mês imediatamente anterior (mesmo dia, mesmo
  valor — corrente contínua: editar num mês vira a base copiada pros
  seguintes, sem afetar meses passados) e as categorias usam a mesma
  sugestão por histórico ponderado do botão manual. Só não acontece
  quando o mês anterior não tinha plano (ex.: primeiro mês de uso do
  app) — nesse caso, cai no fluxo manual de sempre. Nunca sobrescreve um
  plano já existente.
- **[Ambas]** Na revisão (antes de confirmar), editar as entradas de renda
  recalcula as sugestões por categoria com a renda corrigida — categorias
  que o usuário ainda não tinha ajustado manualmente recebem o novo
  valor sugerido; categorias já editadas à mão mantêm o valor digitado
  (só a referência "sugerido: R$..." é atualizada). Linhas de dívida
  (travadas) nunca mudam, pois não dependem de renda.
- **[Ambas]** A tela de acompanhamento (planejado x realizado) se
  atualiza sozinha quando um lançamento muda em outra tela (novo
  lançamento, importação de extrato, pagamento de fatura/dívida etc.),
  sem precisar sair e voltar pro Planejamento — no desktop, via o mesmo
  mecanismo de aba desatualizada já usado no Dashboard; na web, a tela
  observa os mesmos dados de lançamentos que as outras telas já
  invalidam ao salvar.

## 6. Compromissos (Dívidas, Metas e Contas Fixas)

- **[Ambas]** As três funcionalidades abaixo vivem numa única tela
  "Compromissos", com uma aba pra cada uma — todas compartilham a mesma
  ideia: uma lista de itens com um cronograma de parcelas/instâncias com
  status pago/pendente/atrasado, e marcar como pago **nunca lança
  despesa nem mexe no saldo automaticamente** (é só um checklist de
  controle).
- **[Desktop]** Tela acessada pela barra lateral ("📋 Compromissos"), com
  as 3 abas dentro.
- **[Web]** Aba "Compromissos" (`/compromissos`) — na barra inferior no
  celular, ou direto na barra lateral no desktop —, com seletor de sub-aba
  (`?tab=dividas|metas|contas-fixas`). As rotas antigas (`/dividas`,
  `/metas`, `/contas-fixas`) redirecionam pra cá.

### 6.1 Dívidas

- **[Ambas]** Cadastro de dívidas com parcelas (nome, valor total, número de
  parcelas, vencimentos).
- **[Ambas]** Taxa de juros mensal opcional (financiamento de carro, imóvel,
  etc.) — com a taxa preenchida, "Gerar parcelas" calcula o valor de cada
  parcela pela Tabela Price (`PMT = valor_total × i / (1 - (1+i)⁻ⁿ)`) em vez
  de dividir o total igualmente; sem taxa, continua o split simples de
  sempre. A taxa é exibida ao lado do valor total no card da dívida.
- **[Ambas]** Marcar parcela como paga — **não gera lançamento nem mexe no
  saldo automaticamente** (é só um checklist de controle; o pagamento real,
  se quiser refletir no saldo, é lançado manualmente como uma Saída).
- **[Ambas]** Desfazer pagamento de parcela.
- **[Ambas]** Editar valor de uma parcela específica (as parcelas geradas
  pela Tabela Price continuam editáveis manualmente depois, pra ajustar
  arredondamento do banco ou trocar pra sistema SAC).
- **[Ambas]** Cada parcela tem status **paga**, **pendente** ou **atrasada**
  (vencimento já passou e não foi marcada como paga), com filtro por status
  e um resumo no topo mostrando total em aberto e quantas parcelas estão
  atrasadas.

### 6.2 Metas de poupança

Três tipos de meta, lado a lado:

- **Meta simples** — **[Ambas]** valor-alvo único, contribuições avulsas até
  bater a meta.
- **Meta recorrente (mensal)** — **[Ambas]**
  - Valor mensal fixo, com ou sem valor-alvo total definido (aceita meta
    "sem fim", recorrente indefinidamente).
  - Gera um cronograma de parcelas mês a mês a partir de um mês inicial
    escolhido.
  - Cada parcela pode ser paga/desfeita individualmente, e seu valor pode
    ser editado parcela a parcela.
  - "Gerar mais parcelas" quando o cronograma atual se esgota.
  - Alvo definido é sempre recalculado como a soma das parcelas do
    cronograma (o alvo *é* o cronograma).
- **Meta de cronograma personalizado** — **[Ambas]**
  - Em vez de valor mensal fixo, o usuário monta o cronograma manualmente:
    cada parcela com **qualquer dia e qualquer valor** — ideal pra juntar um
    valor usando datas variadas dentro do mês (ex: dia 20 e dia 24, datas de
    salário) em vez de uma cadência mensal única.
  - Botão **"+ Adicionar parcela"** (em vez de "Gerar mais parcelas") abre
    o mesmo formulário de data + valor a qualquer momento.
  - Pagar/desfazer/editar valor de uma parcela funcionam exatamente igual
    às demais metas — nunca lança despesa nem mexe no saldo.
  - Com valor-alvo definido, mostra a **soma das parcelas cadastradas vs. o
    alvo** ("Cronograma: R$ X de R$ Y planejados") — aqui o alvo é
    independente e **não** é recalculado automaticamente pela soma (ao
    contrário da meta mensal), então dá pra ver o progresso de montar o
    cronograma até completar o valor desejado.

### 6.3 Contas Fixas

- **[Ambas]** Cadastro de contas recorrentes mensais — internet, luz, água,
  aluguel, condomínio etc. — cada uma com nome, valor esperado, dia de
  vencimento, categoria e forma de pagamento padrão.
- **[Ambas]** Instância do mês **corrente real** (calendário, não o mês de
  cobrança deslocado pelo dia de corte da importação) é criada
  automaticamente ao abrir a tela ou o Dashboard.
- **[Ambas]** Marcar como "paga"/"pendente" é um checklist puro — igual
  Dívidas e Metas, **não lança despesa nem mexe no saldo automaticamente**.
  Valor de cada instância do mês é editável antes de marcar como paga
  (ex.: luz/água variam mês a mês).
- **[Ambas]** Novo card no Dashboard: **"Saldo após contas em aberto"** =
  saldo atual menos as contas do mês real ainda não pagas — mostra também
  um aviso compacto quando alguma conta pendente já passou do vencimento
  (ex.: "Internet venceu dia 20"), sem aumentar o tamanho do card.
- **[Ambas]** O Guru Financeiro cruza as contas fixas ativas com o extrato
  importado recente — ver [10.1](#101-guru-financeiro).

## 7. Investimentos

- **[Ambas]** Registro de aportes e resgates por categoria: Ações, FIIs,
  Criptomoedas, CDB/LCI/LCA, Tesouro Direto, Previdência, Poupança, Outros.
- **[Ambas]** Acompanhamento do total investido e evolução do patrimônio.
- **[Ambas]** Detecção automática de aporte/resgate na importação de extrato
  (palavras-chave: "Tesouro Direto", "Aplicação", "Resgate", "CDB", "LCI",
  "LCA", "Fundo de Investimento", "Selic") — sugerido como categoria
  "Investimentos" nos dois sentidos (tanto o aporte saindo quanto o
  resgate voltando pra conta), confirmado pelo usuário na revisão.
- **[Ambas]** Aporte/resgate de investimento importado **não conta** nos
  cards "Entradas" e "Saídas" do mês — é dinheiro que só mudou de lugar
  (conta ↔ investimento), não renda nem gasto real. Um ícone "i" nos dois
  cards explica isso. O **Saldo** (e saldo projetado/acumulado) continua
  somando esses valores normalmente — reflete o dinheiro real da conta,
  então um resgate de R$100 aparece no saldo como R$100 a mais, mesmo não
  aparecendo em "Entradas". A marcação é estrutural
  (`transactions.is_investment_movement`, setada só pela importação),
  não depende da categoria escolhida — trocar a categoria de um
  lançamento depois não muda esse comportamento.

### 7.1 Perfil de Investidor, Alocação e Carteiras Fictícias

A aba Investimentos ganhou sub-abas (`?tab=` no site, igual
Compromissos; abas internas no desktop): **Carteira** (a tela acima,
sem mudanças) · **Perfil de Investidor** · **Alocação** · **Carteiras
Fictícias**. As três novas sub-abas trazem um aviso permanente e
discreto: *"Conteúdo educativo e informativo, não é recomendação de
investimento e não substitui a orientação de um profissional
certificado."* — o tom em todo texto de diagnóstico é sempre apontar
desbalanceamento em relação à meta, nunca recomendar comprar/vender um
produto específico.

- **[Ambas] Perfil de Investidor** — questionário de 10 perguntas de
  múltipla escolha (horizonte, reação a queda de 20%, objetivo,
  experiência prévia, estabilidade de renda, reserva de emergência, %
  do patrimônio investido, reação a alta de 30%, conhecimento do
  mercado, diversificação atual). Cada resposta vale pontos
  (perguntas de horizonte e tolerância a perda pesam mais); a
  pontuação normalizada (0-100) mapeia pra **Conservador** (até 33),
  **Moderado** (até 66) ou **Arrojado** (acima de 66). Perguntas,
  pesos e faixas de corte ficam num único par de arquivos
  (`utils/investor_profile_quiz.py` /
  `web/src/lib/investorProfileQuiz.ts`). Cada tentativa é salva como
  uma linha nova em `investor_profile_results` (nunca sobrescreve) —
  o perfil atual é sempre a tentativa mais recente; histórico completo
  fica visível na tela, com opção de refazer o teste a qualquer
  momento (confirmação "Tem certeza?" antes de refazer).
- **[Ambas] Classe de ativo por investimento** — campo opcional
  `investments.asset_class` (7 classes: Reserva/Liquidez, Renda Fixa
  Pós-fixada, Renda Fixa Inflação/Prefixada, Ações, FIIs,
  Internacional, Criptomoedas), editável no diálogo de editar
  investimento, separado da `category` existente (que continua
  alimentando o dropdown de categoria e a heurística de concentração
  do Guru Financeiro, sem nenhuma mudança). Investimentos sem classe
  definida aparecem como "Não classificado" na comparação. Migração
  046 faz um backfill automático por categoria (ex.: "Tesouro Direto"
  vira "Renda Fixa Pós-fixada"), sempre sobrescrevível depois.
- **[Ambas] Metas de alocação por perfil (editáveis)** — % alvo e
  faixa de tolerância por classe de ativo, por perfil
  (`investor_target_allocations`, uma linha por usuário × perfil ×
  classe). Semeada sob demanda: a primeira vez que o usuário abre
  "Editar metas" pra um perfil, grava os valores-padrão de
  `utils/target_allocation_defaults.py` /
  `targetAllocationDefaults.ts` — dali em diante é 100% editável pelo
  próprio usuário (inclui "Restaurar padrão").
- **[Ambas] Comparação carteira real × alvo** — tabela por classe
  (valor atual, % atual, % alvo, desvio, status dentro/acima/abaixo da
  faixa de tolerância) + diagnóstico em texto no mesmo estilo do Guru
  Financeiro (ícone, título, corpo com números concretos, até 5 dicas,
  alertas primeiro): desvio fora da faixa por classe, concentração
  (um único investimento acima de 25% do total) e reserva de
  emergência (classe "Reserva/Liquidez" comparada a 3-6 meses do gasto
  do mês mais recente). Sugestão de quanto mover entre classes é só
  informativa — nunca cria nenhum lançamento nem movimentação.
  Cálculo centralizado em `utils/allocation_strategy.py` /
  `web/src/lib/allocationStrategy.ts` (função pura, mesmo resultado
  nas duas plataformas).
- **[Ambas] Carteiras fictícias** — simulações sem nenhum efeito em
  saldo, lançamentos ou totais reais (`mock_portfolios` +
  `mock_portfolio_items`, nunca escrevem em `transactions` nem
  `investment_movements`). Três formas de criar: do zero (escolhe
  classe + valor de cada item), copiando a carteira real atual, ou
  partindo da meta do perfil (informa um valor total hipotético, os
  itens são pré-preenchidos proporcionalmente à meta). Tela de
  comparação lado a lado (Real × Fictícia × Alvo) reaproveita o mesmo
  módulo de cálculo da comparação acima.
- **[Ambas] Exportar/importar carteira** — exporta a carteira atual ou
  uma fictícia pra um arquivo `.json` versionado (`schema_version`),
  com valores em R$ ou só percentuais por classe (pra compartilhar sem
  revelar o patrimônio) — nunca inclui identificador pessoal
  (user_id/e-mail/nome). Importar um arquivo **sempre cria uma
  carteira fictícia nova**, nunca sobrescreve dado real nem uma
  carteira existente, com prévia antes de confirmar. Validação
  estrita (rejeita o arquivo inteiro em qualquer problema: versão não
  suportada, tipo errado, valor negativo, soma de percentuais fora de
  100%±1%, mais de 200 itens, arquivo maior que 1 MB) — diferente do
  import de extrato bancário, que tolera linha malformada; aqui o
  arquivo é pequeno e autoral, então importação parcial seria
  enganosa. Campos desconhecidos no JSON são ignorados, não rejeitam.
  Lógica de validação/montagem do arquivo centralizada em
  `utils/portfolio_io.py` / `web/src/lib/portfolioIo.ts`.

## 8. Resumo dos Compromissos (Compromissos Futuros)

- **[Ambas]** Tela dedicada que soma, mês a mês (próximos 6 meses a partir
  do mês corrente), **tudo** que já está comprometido pra frente: parcelas
  de compras no cartão ainda previstas, dívidas em aberto e contas fixas
  pendentes — três subtotais por mês mais o total geral.
- **[Ambas]** O subtotal de cartão também inclui a **fatura em aberto**
  (gasto real do ciclo atual ainda não pago) de cada cartão, não só as
  parcelas futuras previstas. A fatura é rotulada pelo **mês em que o
  ciclo do cartão começou** (dia de fechamento configurado em cada
  cartão) — ex.: cartão que fecha dia 4 e vence dia 12: a fatura que
  fecha 04/09 é "a fatura de Agosto" (ciclo começou 04/08); a que abre a
  partir de 04/09 é "a de Setembro". Isso é independente do dia de corte
  global da importação de extrato (Configurações), que só decide em qual
  mês um lançamento importado cai — os dois não têm relação entre si.
- **[Ambas]** Rotulada "Resumo dos Compromissos" em toda a interface
  (barra lateral e título da tela) — mesmo nome nas duas versões.
- **[Desktop]** Tela acessada pela barra lateral do app ("💳 Resumo dos
  Compromissos").
- **[Web]** Tela acessada direto pela barra lateral no desktop, ou pela
  página "Mais" no celular (`/compromissos-futuros`).

## 9. Aviso proativo de risco de cartão

- **[Ambas]** Banner de alerta visível direto no Dashboard (sem precisar
  abrir a tela de Cartões) quando algum cartão está em nível de risco
  vermelho — limite quase estourado (≥90% usado) ou fatura vencendo em até
  3 dias com saldo negativo — reaproveita a mesma lógica de segurança já
  usada na tela de Cartões, não duplica critérios novos.
- **[Ambas]** Aviso adicional quando o **mês seguinte** já tem mais de
  R$300 em parcelas de cartão previstas.

### 9.1 Alerta de saldo projetado negativo

- **[Ambas]** Banner no Dashboard (mesmo estilo do aviso de risco de
  cartão) que simula, dia a dia, do dia de hoje até o fim do mês
  corrente, como o saldo vai se comportar — descontando o que vence em
  cada dia (contas fixas, parcelas de dívida, fatura de cartão em aberto
  e parcelas futuras previstas) e somando as entradas esperadas
  cadastradas no Planejamento (`plan_income_items`, uma por dia
  esperado). Existe pra pegar um "buraco" que nenhum outro resumo
  mostra: o mês pode fechar positivo no total, mas ter um dia específico
  em que várias contas vencem antes da próxima entrada cair — nesse dia
  o saldo ficaria negativo na vida real, mesmo sem aparecer em nenhum
  balanço mensal. Ex.: *"⚠ Saldo projetado fica negativo no dia 21
  (-R$180,00), antes da sua próxima entrada esperada no dia 24."*
  Silêncio total quando não encontra nenhum dia problemático, e só
  simula quando o mês selecionado é o mês corrente de verdade (não faz
  sentido projetar um mês passado ou futuro).
- **[Ambas]** Desde a migração 054, a simulação é **a mesma do card
  "Livre para gastar"** (9.3) — mesmo saldo de partida e mesmos eventos
  do Calendário (9.2), com todas as regras de lá —, só que limitada a
  hoje → fim do mês corrente. Assim o alerta e o card nunca se
  contradizem: se o alerta acusa um dia negativo, o card também mostra.
  As regras abaixo continuam valendo, agora vindas do Calendário.
- **[Ambas]** Contas fixas e fatura de cartão têm dia certo; se já
  venceram e continuam não pagas, contam como devidas **hoje** na
  simulação. Parcela de dívida não tem dia certo cadastrado (só
  mês/ano) — por decisão de produto, toda parcela de dívida não paga do
  mês corrente conta como devida **hoje** também (mais conservador:
  nunca deixa passar batido, mesmo que avise um pouco cedo demais em
  relação ao vencimento real).
- **[Ambas]** Depende do Planejamento do mês estar com as entradas de
  renda cadastradas (`plan_income_items` — ver item "planejamento gerado
  automaticamente" na seção 5); sem plano no mês, a simulação só
  desconta contas/dívidas/cartão e nunca soma entrada nenhuma.

### 9.2 Calendário financeiro

- **[Ambas]** Tela "Calendário" (desktop: botão na barra lateral; web:
  `/calendario`) — uma **visão** sobre tudo que já tem data no app, não
  uma tabela nova de compromissos: contas fixas, parcelas de dívida,
  parcelas de meta, fatura de cartão (fechada e em aberto, com a data
  de vencimento projetada pro ciclo que ainda está acumulando), parcelas
  futuras de compra no cartão e previstos/entradas do Planejamento — tudo
  via uma única RPC (`get_calendar_events`, migração 049).
- **[Ambas]** Grade mensal com navegação de mês anterior/seguinte; cada
  dia mostra o total de entradas/saídas previstas e fica destacado em
  vermelho quando tem algo vencido. Clicar no dia abre a lista de
  eventos daquele dia.
- **[Ambas]** "Marcar como feito" em cada item do dia reaproveita os
  mesmos RPCs que já existiam antes desta tela (pagar conta fixa, pagar
  parcela de dívida, aportar parcela de meta, pagar fatura de cartão,
  confirmar previsto) — nenhum fluxo de pagamento novo. Entrada prevista
  do Planejamento não tem botão de ação aqui: é só projeção, se resolve
  quando uma entrada real é lançada.
- **[Ambas]** Entrada prevista do Planejamento tem botão **"Recebido"**
  (migração 056): pra quando o dinheiro cai de um jeito que a regra
  automática não reconhece (ex.: salário dividido em dois Pix, 1.700 +
  2.000). Grava a data prevista + valor em `plan_income_receipts` e a
  entrada some da projeção. Chaveado por data+valor (não pelo item do
  plano), porque salvar o Planejamento recria os itens de renda.
- **[Ambas]** Previsto lançado num **cartão de crédito** (ex.: parcela
  futura de compra parcelada) aparece no **vencimento da fatura** do
  ciclo em que cai (`_card_due_for`, migração 056) — é quando o dinheiro
  sai —, não na data da compra.
- **[Ambas]** "+ Adicionar" dentro do dia cria um lançamento previsto
  (`is_expectation=true`) com a data daquele dia — mesmo mecanismo de
  previsto usado no resto do app. Numa saída, a opção **"Despesa
  dividida — vou receber parte de volta"** cria junto uma entrada
  prevista "(parte que volta)" com o valor e a data informados (padrão:
  metade, 7 dias depois), na categoria Receita.
- **[Ambas]** Dívida ou parcela de meta recorrente sem dia certo
  cadastrado (não é obrigatório) cai no dia 1 do mês como padrão
  visível. Saída já vencida e não paga (de qualquer fonte, de qualquer
  mês) aparece **em hoje**, marcada como vencida — mesma regra do
  alerta de saldo projetado (9.1): aparece uma vez só, no mês corrente,
  e meses futuros mostram só o que vence neles (migração 050). Entrada
  prevista atrasada fica na data original (não conta como dinheiro
  entrando hoje).
- **[Ambas]** Projeções pra meses que ainda não têm os dados criados
  (migração 051): conta fixa de mês (corrente ou futuro) cuja parcela
  mensal ainda não foi gerada aparece pelo valor esperado e dia de
  vencimento do cadastro ("Conta fixa (prevista)"; "Feito" cria a
  parcela do mês e marca paga). Mês sem planejamento de renda repete as
  entradas do último mês que tem plano ("Entrada prevista (repete o
  último plano)") — assim que o plano do mês é criado, ele passa a
  valer. Meses passados nunca são projetados.

- **[Ambas]** Regras de renda (migração 052):
  - Entrada do Planejamento pode ter dia **"Último dia útil"** (opção no
    campo de dia): último dia do mês, recuando pra sexta se cair no fim
    de semana (feriados ainda não são considerados).
  - **Recebimento antecipado ou atrasado, sem ação manual:** a entrada
    prevista some quando já existe um lançamento real de entrada até 7
    dias antes ou depois da data prevista, com valor até 20% diferente
    (renda variável). Se a data já passou há até 7 dias e nada foi
    lançado, ela aparece **hoje** marcada como "atrasada" (e conta no
    "Livre para gastar"). Mais antiga que isso, fica na data original.
  - Aporte/resgate de investimento nunca conta como recebimento.
- **[Ambas]** Dívidas e metas recorrentes ganham um botão **"📅 dia"**
  pra definir o dia de vencimento (opcional) — vale pra todas as
  parcelas, inclusive as geradas depois; só muda o dia em que aparecem
  no Calendário e no "Livre para gastar". Sem dia definido, continuam no
  dia 1 do mês. Meta de cronograma personalizado já tem dia por parcela.

### 9.3 Card "Livre para gastar"

- **[Ambas]** Card do Dashboard que responde "quanto posso gastar agora
  sem faltar dinheiro pra nada que já está previsto". Simula o saldo dia
  a dia pelos próximos 45 dias (`get_livre_para_gastar`, migração 051),
  em cima dos mesmos eventos do Calendário (9.2): parte do saldo
  acumulado real de hoje, soma as entradas e subtrai as saídas previstas
  em cada dia.
  - **Livre para gastar** = o menor saldo do período (nunca abaixo de 0).
    Não é "saldo − contas até a próxima entrada": pega o ponto mais
    apertado de todo o horizonte, mesmo que ele venha depois de uma
    entrada.
  - **Por dia** = o menor valor de saldo(t) ÷ t — o ritmo que dá pra
    manter sem que algum dia fique negativo.
  - Mostra o **ponto mais apertado** (data e saldo previsto nesse dia).
    Quando o saldo previsto fica negativo, o aviso em vermelho diz o
    **primeiro dia** em que isso acontece e, se for outro dia, o pior
    ponto: *"o saldo fica negativo a partir de 28/10 (pior ponto:
    −R$ 1.487,90 em 10/11)"* — o mesmo primeiro dia que o alerta de saldo
    projetado (9.1) mostra (migração 055). Também avisa quando não há
    nenhuma entrada prevista no período, e mostra a conta resumida (saldo
    hoje, saídas e entradas previstas).
- **[Ambas]** Entrada de valor variável (ex.: a do último dia útil, que
  muda com atraso no ponto) entra pelo valor cadastrado no Planejamento.
- **[Ambas]** Parcelas de meta e contas fixas pendentes contam como saída
  até serem marcadas como feitas, mesmo sendo só checklist (não mexem no
  saldo) — se o dinheiro já saiu da conta e você não marcou, o card
  desconta duas vezes; marque "Feito" no Calendário.
- **[Ambas]** **Simulação "E se eu gastar hoje R$ X?"** dentro do card
  (migração 053): recalcula o mesmo cálculo com uma saída hipotética
  hoje e responde "Cabe. Sobraria R$ Y livre (R$ Z/dia)" ou "Não cabe: o
  saldo ficaria negativo em dd/mm". Nada é gravado.
- **[Ambas]** O alerta de saldo projetado negativo (9.1) continua
  existindo em paralelo.

## 10. Dashboard

- **[Ambas]** 20 cards configuráveis, cada usuário escolhe quais quer ver
  e em que ordem (card novo entra no fim da lista de quem já tinha
  personalizado o Dashboard — dá pra mover em "Editar Dashboard"):

  | Card | Tipo |
  |---|---|
  | Saldo acumulado (destaque) | KPI grande |
  | Livre para gastar | KPI grande (ver 9.3) |
  | Entradas | KPI |
  | Saídas | KPI |
  | Saldo VR/VA | KPI |
  | Saldo após contas em aberto | KPI (com aviso de vencimento) |
  | Investimentos do mês | KPI |
  | Investimentos totais | KPI |
  | Despesas por categoria | Gráfico pizza |
  | Gastos por forma de pagamento | Gráfico pizza |
  | Entradas vs Saídas vs Investimentos | Gráfico |
  | Taxa de poupança | Indicador |
  | Metas de poupança | Lista |
  | Situação dos cartões | Lista |
  | Guru Financeiro (dicas) | Dicas automáticas |
  | Evolução do saldo (6 meses) | Gráfico de linha |
  | Gastos por categoria ao longo do tempo | Gráfico de linha |
  | Maiores gastos do mês | Lista |
  | Evolução do patrimônio investido | Gráfico de linha |
  | Gastos dos últimos 7 dias | Gráfico de barras |

- **[Desktop]** Edição via diálogo "Editar Dashboard" (`EditDashboardDialog`)
  — liga/desliga cards e reordena numa lista.
- **[Web]** Mesma ideia via sheet de edição arrastável (drag & drop,
  `@dnd-kit`).
- **[Ambas]** Gráficos de pizza (categoria, forma de pagamento): fatias
  abaixo de 4% não mostram o rótulo dentro da fatia (evita poluição visual),
  mas a legenda sempre mostra o percentual de cada categoria.
- **[Web]** Gráficos de linha mostram o valor de cada ponto direto no
  gráfico (não precisa passar o mouse em cima), com tooltip formatado em
  R$ ao passar o mouse.
- **[Ambas]** No card "Gastos por categoria ao longo do tempo", as
  categorias menos usadas no mês são agrupadas num grupo à parte,
  rotulado "Demais categorias" pra não confundir com a categoria
  "Outros" de verdade (que continua aparecendo do seu próprio jeito
  quando usada) — evita poluir o gráfico com muitas linhas/barras.
- **[Ambas]** Os cards "Entradas" e "Saídas" têm um ícone "i" clicável
  que explica por que aporte/resgate de investimento não aparece ali
  (mas aparece no Saldo) — evita que a diferença entre os dois números
  pareça um bug.

### 10.1 Guru Financeiro

Card de dicas automáticas — analisa o mês corrente (saldo, gastos por
categoria, histórico dos últimos meses, investimentos, metas, cartões e
dívidas) e mostra até 3 cartões, sempre nesta ordem de prioridade:

1. **Alertas** (vermelho/dourado) — o que precisa de atenção agora:
   fatura de cartão em aberto, parcela de dívida atrasada, déficit no mês,
   gastos consumindo mais de 80% da renda, alta de mais de 12% nos gastos
   vs. o mês anterior, gastos fixos acima de 55% da renda, e categorias que
   sozinhas (ou juntas, as duas maiores) consomem mais de 20% da renda.
2. **Neutros/educativos** (dourado/azul) — sinais mais sutis: gastos deste
   mês acima da **própria média histórica** do usuário (limiar adaptativo,
   não um corte fixo igual pra todo mundo — só aparece quando não há
   nenhum alerta mais forte já cobrindo o mesmo problema), taxa de
   poupança em queda ao longo de 3 meses, renda predominantemente
   variável, reserva de emergência abaixo de 6 meses de despesas,
   portfólio de investimentos concentrado, metas sem nenhum aporte,
   sugestões de quanto investir pra chegar a 10%/20% da renda, conta fixa
   ativa sem nenhum débito parecido no extrato importado recente ("ainda
   está ativa?"), e gasto recorrente (2+ meses) no extrato que não bate
   com nenhuma conta fixa cadastrada ("quer cadastrar?"). Essas duas
   últimas cruzam contas fixas ativas com o extrato importado — só
   avaliadas se houver extrato importado na janela recente (evita falso
   alarme pra quem não usa a importação) e contas fixas criadas há pouco
   tempo não entram na checagem (evita alarme prematuro).
3. **Positivos** (verde) — reconhecimento quando algo vai bem: projeção de
   data de conclusão de meta no ritmo atual de aportes, projeção de juros
   compostos em 5 e 10 anos, reserva de emergência completa, metas
   concluídas ou quase lá, boa taxa de investimento e mês equilibrado.
- **[Ambas]** Cada cartão tem um ícone (não emoji de rosto — ⚠️ alerta,
  💡 dica, 💰 investimento, ✅ positivo, 💳 fatura, ⏰ dívida atrasada),
  cor de acordo com a severidade e um texto com números concretos (R$ e
  %), nunca genérico.
- **[Ambas]** Lógica centralizada e mantida idêntica entre desktop
  (`ui/dashboard.py:_build_tips`) e web (`web/src/lib/tips.ts`) —
  mesmas regras, mesmos limiares, mesmo texto nas duas versões.

## 11. Importação de extrato bancário

- **[Ambas]** Importação de extrato da conta corrente do Banco Inter em três
  formatos: OFX, CSV e PDF.
  - **[Web]** No Safari/iOS, o seletor de arquivo aceita o .ofx mesmo sem
    esse formato ter um tipo de arquivo reconhecido pelo sistema (UTI) —
    sem isso, o app Arquivos do iPhone escondia/bloqueava os .ofx,
    deixando só .csv/.pdf selecionáveis.
- **[Ambas]** Importação de extrato da conta corrente do **Bradesco** em
  CSV e PDF (sem OFX nem fatura de cartão — não suportados por não haver
  amostra validada desses formatos). O arquivo é detectado automaticamente
  pelo conteúdo (sem precisar escolher o banco na tela) — mesmo mecanismo
  do Inter. Duas particularidades do formato do Bradesco tratadas no
  parser: o CSV traz crédito/débito em colunas separadas (em vez de uma
  única coluna com sinal) e, ao contrário do PDF, **não** traz o nome da
  contraparte de um Pix (só o tipo, ex. "PIX RECEBIDO") — limitação real
  do que o banco exporta em CSV, não um bug da importação; quem quiser a
  descrição completa (com nome de quem enviou/recebeu) deve importar o
  PDF em vez do CSV.
- **[Ambas]** Importação da **fatura do cartão de crédito** do Banco Inter
  (só exportável em .csv) — pede qual cartão cadastrado é o dono da fatura
  (um seletor único pra todo o arquivo) e já lança tudo com forma de
  pagamento "Crédito" e vinculado a esse cartão. A linha do pagamento
  automático da fatura (valor negativo) é descartada automaticamente — o
  app já tem seu próprio fluxo de "Pagar Fatura" pra isso, importar
  duplicaria o pagamento.
  - **[Ambas]** Compra parcelada identificada pela coluna "Tipo" do CSV
    (ex.: "Parcela 1/10") — a descrição do lançamento importado ganha
    "(parcela N/M)" pra deixar claro qual parcela é e de quantas. Como o
    Inter manda cada parcela como uma linha própria em faturas de meses
    diferentes (sem nenhum identificador ligando as parcelas de uma mesma
    compra entre si), a importação não agrupa isso como uma "Compra
    parcelada" de verdade (ver [Cartões](#4-cartões-débito-crédito-e-benefícios))
    — só marca a informação na descrição de cada parcela importada.
- **[Ambas]** Categorização automática por palavras-chave na descrição do
  lançamento (ex.: "IFOOD", "UBER", "NETFLIX" → categoria correspondente),
  mantida em sincronia entre desktop (`parsers/base.py`), web
  (`web/src/lib/parsers/base.ts`) e o atalho de voz (`quick-tx`). Siglas
  curtas de risco (ex.: "IFD", abreviação comum de iFood em lançamentos de
  cartão) só contam quando aparecem como palavra isolada, não coladas em
  outra palavra — evita categorizar errado por coincidência de letras.
  Essa lista vale pra todas as contas e só tem termos genéricos e redes
  conhecidas; estabelecimentos específicos ficam nas regras de cada usuário
  (abaixo).
- **[Ambas]** **Regras de categoria do usuário** (migração 058), na tela de
  importação: "se o nome contém X" e, opcionalmente, "e o valor é Y", usar
  a categoria Z (ex.: `FULANO` + `100,00` → Assinaturas). Têm
  prioridade sobre as palavras-chave do app.
  - `*` separa trechos que precisam aparecer nessa ordem (`PIX*FULANO`); nas
    pontas é ignorado (`*IFD*` = `IFD`). Acento e maiúscula não importam.
  - Se mais de uma servir, vence a que tem valor, depois a de texto mais
    longo, depois a mais nova. Salvar de novo as mesmas condições atualiza
    a regra que já existe; "Editar" muda qualquer campo.
  - **Grupos**: cada regra pode ficar num grupo criado pelo usuário (escolhe
    um existente ou digita um nome novo). É só organização da lista, não
    muda qual regra vence. As sem grupo ficam em "Sem grupo".
  - O grupo **"Padrão"** mostra, por categoria, os termos que já vêm no app.
    É igual pra todas as contas, só de leitura, e começa fechado.
  - Valem só para **saídas**; aporte/resgate continua em Investimentos.
    Não mudam lançamentos já importados nem o atalho de voz.
  - Criar ou excluir uma regra com um extrato já aberto atualiza as linhas
    na hora, menos as que o usuário já editou. A linha mostra qual regra
    foi usada.
- **[Ambas]** Reconhecimento automático de accents/acentos e caixa (ex.:
  "café", "CAFE", "Café" tratados igual).
- **[Ambas]** Detecção de possíveis duplicatas antes de confirmar a
  importação — precisa ter valor igual, **data exata** igual e descrição
  **parecida** pra ser sinalizado (lançamentos recorrentes no mesmo lugar e
  valor mas em dias diferentes, como um café comprado todo dia, **não** são
  marcados como duplicata; dois Pix de mesmo valor/dia mas pra pessoas
  diferentes também não, já que a descrição não bate).
  A data do lançamento suspeito de duplicata é exibida no aviso.
  - **[Web]** Lista de lançamentos a importar pode ser ordenada por data
    real do pagamento.
  - **[Ambas]** A comparação de descrição usa o texto **original** lido do
    extrato/fatura no momento da importação (congelado, nunca muda), não a
    descrição atual do lançamento — renomear um lançamento depois de
    importado (ex.: trocar "SL MARECHAL CURITIBA BRA" por "Padaria da
    esquina") não atrapalha a detecção de duplicata numa reimportação
    futura do mesmo extrato/fatura.
- **[Ambas]** Dia de corte configurável: lançamentos a partir do dia
  configurado nas Configurações contam pro mês seguinte, alinhando a
  importação com a data em que o salário cai.
- **[Ambas]** Detecção automática de aporte/resgate de investimento durante
  a importação.
- **[Ambas]** **Baixa automática de pendências** (Fase 4 do calendário):
  cada saída do extrato que parece pagar uma pendência do Calendário
  (conta fixa — inclusive a projetada —, parcela de dívida, parcela de
  meta, fatura de cartão fechada ou previsto) ganha, na tela de revisão,
  um "**Baixar também: …**" já marcado. Ao confirmar a importação, a
  pendência é marcada como paga/aportada pelo mesmo fluxo do botão
  "Feito" do Calendário. Nunca baixa sozinho: é só desmarcar. Critério
  (`utils/pending_match.py` ↔ `web/src/lib/pendingMatch.ts`):
  - o nome da pendência precisa estar contido na descrição do extrato
    (trecho contínuo cobrindo ≥70% do nome, sem acento/maiúscula);
  - valor até 20% diferente (conta de luz varia mês a mês);
  - pendência ainda não vencida: data do extrato até 5 dias do
    vencimento; pendência vencida (aparece em "hoje" no Calendário):
    qualquer data;
  - só saídas, nunca linha marcada como possível duplicata; compra no
    cartão só com parcela de cartão prevista; cada pendência casa com no
    máximo uma linha.
  **Previsto casado é absorvido** (desde a v4.7.6): quando a linha casa
  com um lançamento previsto (ex.: "KaBuM parcela 2/10" prevista no
  cartão), a revisão mostra "Confirmar o previsto (sem duplicar)" e, ao
  confirmar, o previsto vira real com os dados da linha (data, descrição,
  valor, mês, cartão) — **nenhum lançamento novo é criado**. Compra no
  cartão só casa com parcela de cartão prevista (sem critério de data,
  porque o previsto fica no vencimento da fatura), e "parcela n/m" só
  casa com o mesmo n/m. A detecção de duplicata ignora previstos.
  Nome no extrato muito diferente do cadastrado (ex.: "Claude Pro" ×
  "CLAUDE.AI SUBSCRIPTION") não casa — aí a baixa é manual no Calendário.
  Falha ao buscar/baixar pendências nunca bloqueia nem desfaz a
  importação.

## 12. Exportação

- **[Ambas]** Exportação do mês em **.xlsx** (Excel) formatado: cabeçalho
  com fundo escuro e texto branco em negrito, valores em moeda (R$),
  entradas em verde e saídas em vermelho, datas no formato DD/MM/AAAA,
  linha de totais, larguras de coluna ajustadas, congelamento do cabeçalho
  e filtro automático.
  - **[Desktop]** gerado com `openpyxl`.
  - **[Web]** gerado com `exceljs`, carregado sob demanda só na hora do
    clique em "Exportar" (não pesa no carregamento inicial do site).
- **[Ambas]** **Relatório Financeiro Completo em PDF**, com período
  escolhido pelo usuário (De/Até, por mês): resumo (entradas, saídas,
  saldo, taxa de poupança), evolução do saldo, gastos por categoria e por
  forma de pagamento, gastos ao longo do período, maiores gastos e a lista
  completa de lançamentos.
  - Botão "Baixar Relatório Completo" nas Configurações.
  - **[Desktop]** gerado com `matplotlib` (gráficos) + `reportlab` (PDF).
  - **[Web]** gerado com `canvas` nativo (gráficos) + `jsPDF`/`jspdf-autotable`
    (PDF), carregado sob demanda.

## 13. Configurações

- **[Ambas]** Dia de corte para importação de extrato (padrão: dia 1, ou
  seja, sem deslocamento de mês) — editável pelo usuário.
- **[Ambas]** Temas visuais (light/dark e variações), acessível pelo menu
  lateral (desktop) ou tela de Configurações (web).
- **[Ambas]** Botão "Baixar Relatório Completo" (ver [Exportação](#12-exportação)).

## 14. Atalho de voz (quick-tx)

- **[Web/Automação]** Edge Function no Supabase (`quick-tx`) que recebe um
  texto (ex. de um atalho de voz do celular) e cria um lançamento
  automaticamente, aplicando a mesma lógica de categorização por
  palavra-chave usada na importação de extrato.
- **[Web/Automação]** A resposta termina com o "Livre para gastar" já
  descontando o lançamento recém-feito (migração 053): *"Restam R$ 93,12
  pra hoje e R$ 2.512,10 livres até 10/11."* — ou um aviso, se pelos
  compromissos o saldo ficar negativo em algum dia. Usa
  `get_livre_para_gastar_as` (só a chave de serviço pode chamar). Se essa
  parte falhar, a resposta sai só com o lançamento.
- Publicada automaticamente pelo GitHub Actions (`deploy-quick-tx.yml`) a
  cada push que muda `supabase/functions/quick-tx/` (precisa do secret
  `SUPABASE_ACCESS_TOKEN` no repositório).

## 15. Infraestrutura e sincronização

- **[Ambas]** Um único banco Supabase Postgres com Row Level Security por
  usuário — qualquer lançamento feito no desktop aparece no site/celular e
  vice-versa, em tempo real.
- **[Desktop]** Distribuído como executável Windows (`destino.exe`),
  empacotado com PyInstaller, com atualizações via GitHub Releases
  (versionado, ex. `v4.4.5`).
- **[Web]** Hospedado na Vercel, deploy automático a cada push na branch
  principal; PWA instalável.

## 16. Navegação do site

- **[Web]** A partir de 1024px de largura de tela (telas de computador),
  a navegação vira uma **barra lateral fixa** à esquerda, com os 9
  destinos direto na barra (Dashboard, Lançamentos, Cartões,
  Planejamento, Compromissos, Investimentos, Resumo dos Compromissos,
  Importar Extrato, Configurações) — não precisa mais passar pela página
  "Mais".
- **[Web]** Barra lateral **retrátil/expansível**: um botão no topo
  recolhe pra só ícones (útil pra ganhar espaço de conteúdo) ou expande
  de volta mostrando os rótulos; o estado escolhido fica salvo no
  navegador entre sessões.
- **[Web]** Abaixo de 1024px (celular e tablets estreitos), a navegação
  continua sendo a barra inferior fixa com "Mais" reunindo os destinos
  extras — sem nenhuma mudança nessas larguras.

## 17. Banco de dados (Supabase Postgres)

Um único banco Postgres (Supabase) é a fonte de verdade das duas versões.
Toda tabela tem Row Level Security (RLS) ligada com a mesma política em
todo o projeto — `for all using (auth.uid() = user_id) with check
(auth.uid() = user_id)` — então cada usuário só enxerga suas próprias
linhas, sem nenhum filtro extra no código do app. A maior parte da lógica
de negócio (cálculos, regras de quando debitar saldo, etc.) mora em
**funções SQL (RPC)** chamadas pelo app — não em código Python/TS —
justamente pra desktop e web nunca divergirem: os dois chamam a mesma
função e recebem o mesmo resultado. Funções simples de leitura (sem
efeito colateral) rodam `stable`; funções que escrevem não têm essa
marcação. Todas são `SECURITY INVOKER` (padrão do Postgres) — a RLS do
usuário que chamou continua valendo dentro da função.

O schema é versionado como uma sequência de migrações SQL em
`docs/migrations/001_*.sql` a `058_*.sql` (uma por mudança, nunca
editadas depois de escritas), cada uma rodada manualmente pelo usuário no
SQL Editor do Supabase. Convenção importante: `create or replace
function` só troca a implementação se a lista de tipos de parâmetro for
idêntica à já existente — mudar a assinatura (adicionar/remover
parâmetro) sem um `drop function if exists (<assinatura antiga>)` antes
cria uma segunda função com o mesmo nome em vez de substituir, deixando
duas versões coexistindo. Toda migração deste projeto que muda uma
assinatura já dropa a versão antiga primeiro (ver 009, 021, 023, 025,
031, 040 como exemplos).

As tabelas `months`, `transactions`, `credit_cards`, `investments`,
`investment_movements` e `goals` são anteriores à pasta `docs/migrations`
(criadas direto no painel do Supabase antes desse versionamento existir)
— por isso não têm um arquivo `create table` correspondente no repositório,
só os `alter table` incrementais que vieram depois.

### 17.1 Tabelas

**`months`** — um período (mês) do app.
`id, user_id, name, year, month, created_at, opening_balance` (opening_balance:
"âncora" opcional do saldo acumulado, migração 019).

**`transactions`** — todo lançamento (entrada/saída), de qualquer origem
(manual, importado, gerado por outra feature como parcela de dívida ou
conta fixa).
`id, month_id, user_id, type, description, amount, category, created_at,
card_id, is_expectation, benefit_id, debit_card_id, payment_method,
payment_date, card_purchase_id, installment_number, installment_total,
imported, payment_time, invoice_id, import_raw, is_investment_movement`.
`type` é um de `entrada_fixa/entrada_variavel/saida_fixa/saida_variavel`.
Colunas adicionadas ao longo do tempo (por migração): `benefit_id` (003),
`debit_card_id`+`payment_method` (009), `payment_date` (014),
`card_purchase_id`+`installment_number`+`installment_total` (027),
`imported` (032), `payment_time` (033), `invoice_id` (035), `import_raw`
(038, descrição original do parser no momento da importação, imutável —
usada na detecção de duplicata pra sobreviver a renomeações),
`is_investment_movement` (041, booleana — marca aporte/resgate de
investimento identificado na importação; setada só pelo código, nunca
por escolha manual de categoria — usada por `get_month_summary` pra
excluir esses lançamentos dos cards Entradas/Saídas sem afetar o Saldo).

**`credit_cards`** — `id, user_id, name, limit, due_day, closing_day,
color, created_at`.

**`card_invoices`** (migração 035) — fatura fechada e resolvida (paga ou
vencida automaticamente) de um cartão. `id, user_id, card_id, cycle_start,
due_date, total, paid_at, auto_settled, created_at`. Uma vez criada, as
`transactions` daquele ciclo ganham `invoice_id` apontando pra cá — elas
não são apagadas nem movidas, só ganham esse vínculo extra.

**`card_purchases`** (migração 027) — cabeçalho de uma compra parcelada
real no cartão. `id, user_id, card_id, description, category,
total_amount, installment_count, created_at`. Cada parcela é uma linha
normal em `transactions` com `card_purchase_id` apontando pra cá.

**`import_rules`** (migração 058) — regras de categoria da importação.
`id, user_id, keywords, amount (null = qualquer valor), category,
group_name (null = sem grupo), created_at`. O grupo "Padrão" não fica aqui:
vem das palavras-chave do código.

**`debit_cards`** (migração 009, exclusivo web) — `id, user_id, name,
color, created_at`. Tabela separada de `credit_cards` de propósito: cartão
de débito não tem fatura/vencimento/limite, e isolar evita qualquer risco
de quebrar o desktop (que nunca lê essa tabela nem a coluna
`transactions.debit_card_id`).

**`benefit_cards`** (migração 003) — saldo de VR/VA. `id, user_id, name,
benefit_type ('VR'|'VA'), balance, renewal_day, recharge_amount,
recharge_mode ('acumula'|'zera'), last_renewal, color, archived_at,
created_at`. Exclusão é "arquivar" (`archived_at`), nunca deleta de
verdade — mantém os gastos já vinculados intactos.

**`benefit_renewals`** (migração 003) — auditoria de cada recarga
automática aplicada. `id, benefit_id, user_id, renewed_at, amount,
balance_before, balance_after, created_at`.

**`investments`** — `id, user_id, name, category, asset_class
(migração 046, nullable), archived_at, created_at`. `asset_class` é
separado de `category` de propósito (ver 7.1) — editável por
investimento, não tem dropdown fixo com check constraint no banco.

**`investment_movements`** — cada aporte/saque. `id, investment_id,
user_id, month_id, movement_type ('aporte_inicial'|'aporte'|'saque'),
amount, note, created_at`.

**`investor_profile_results`** (migração 045) — histórico de
tentativas do questionário de perfil, só-de-inserção (nunca
update/delete). `id, user_id, score, profile
('Conservador'|'Moderado'|'Arrojado'), answers (jsonb,
{question_id: option_value}), created_at`. "Perfil atual" = linha mais
recente por `user_id`, sem tabela separada.

**`investor_target_allocations`** (migração 047) — meta de alocação
editável pelo usuário, por perfil e classe de ativo. `id, user_id,
profile, asset_class, target_pct, tolerance_pct, updated_at`,
`unique(user_id, profile, asset_class)`. Semeada sob demanda com os
valores-padrão de `utils/target_allocation_defaults.py` na primeira
leitura sem linhas pra aquele perfil (ver `get_target_allocations`).

**`mock_portfolios`** (migração 048) — carteira fictícia (simulação).
`id, user_id, name, source
('scratch'|'copy_real'|'copy_target'|'import'), value_mode
('absolute'|'percentage'), created_at`. Nunca vinculada a
`transactions`/`investment_movements`.

**`mock_portfolio_items`** (migração 048) — itens de uma carteira
fictícia. `id, mock_portfolio_id (→ mock_portfolios, on delete
cascade), user_id, asset_class, label, value, created_at`. `value` é
R$ no modo `absolute`, fração 0-1 no modo `percentage` (conforme
`mock_portfolios.value_mode`).

**`goals`** — `id, user_id, name, target_amount, saved_amount,
created_at, monthly_amount, schedule_type, due_day`. `due_day` (052):
dia de vencimento opcional da meta recorrente, herdado pelas parcelas
sem dia próprio. `target_amount` é opcional
(meta recorrente "sem fim"); `monthly_amount` (022) marca meta recorrente
mensal; `schedule_type='custom'` (026) marca meta de cronograma
personalizado — sem nenhum dos dois, é uma meta simples (aporte avulso).

**`goal_installments`** (migração 022, `due_day` na 026) — parcela de uma
meta recorrente/personalizada. `id, goal_id, user_id, installment_number,
amount, due_year, due_month, contributed_at, created_at, due_day`.
`due_day` só é preenchido em metas de cronograma personalizado.

**`monthly_plans`** — um plano de orçamento por mês (`unique(month_id)`).
`id, user_id, month_id, income, status ('ativo'|'fechado'), created_at,
updated_at`.

**`monthly_plan_items`** — alocação planejada por categoria dentro de um
plano. `id, plan_id, user_id, category, suggested_amount, planned_amount,
is_eventual, is_mandatory`. `is_mandatory=true` são itens sincronizados
automaticamente a partir de dívidas em aberto (`sync_debts_into_plan`) —
o usuário não edita o valor livremente enquanto a dívida existir.

**`plan_income_items`** (migração 031) — cada entrada de renda esperada
do plano (várias por plano, com dia do mês). `id, plan_id, user_id,
amount, expected_day, created_at, is_last_business_day`.
`monthly_plans.income` continua existindo como o total (soma destes
itens). `is_last_business_day` (052): a data vira o último dia útil do
mês (sexta se cair no fim de semana); `expected_day` fica 31 só por
compatibilidade.

**`plan_income_receipts`** (migração 056) — entrada prevista marcada como
recebida no Calendário (botão "Recebido"). `id, user_id, expected_date,
amount, received_at`, único por `(user_id, expected_date, amount)`.

**`debts`** — `id, user_id, description, creditor, total_amount,
category, notes, created_at, interest_rate, due_day` (interest_rate na
migração 023, opcional, só armazenada pra exibição — quem calcula a
Tabela Price é o client antes de chamar `create_debt`; `due_day` na 052,
dia de vencimento opcional de todas as parcelas, só usado pelo
Calendário/"Livre para gastar").

**`debt_installments`** — `id, debt_id, user_id, installment_number,
amount, due_year, due_month, paid_at, expense_id`. Sem coluna de status:
`paga` = `paid_at` preenchido; `atrasada` = `(due_year,due_month)` no
passado e não paga; senão `pendente` — sempre derivado na leitura.

**`fixed_bills`** (migração 024) — template de conta recorrente. `id,
user_id, name, expected_amount, due_day, category, payment_method,
active, created_at`.

**`fixed_bill_instances`** (migração 024, `due_year`/`due_month` na 025)
— uma instância por mês de uma conta fixa ativa. `id, bill_id, user_id,
amount, paid_at, expense_id, created_at, due_year, due_month`. Usa
calendário real (`due_year`/`due_month`), não `month_id` do app (que é
deslocado pelo dia de corte da importação) — mesmo modelo de
`debt_installments`/`goal_installments`. `expense_id` ficou órfão depois
da migração 025 (pagar deixou de gerar lançamento); a coluna continua
existindo mas sempre null em instâncias novas.

**`user_settings`** — uma linha por usuário (`user_id` é a PK).
`user_id, theme, updated_at, dashboard_cards, import_cutoff_day`.
`dashboard_cards` (renomeada de `dashboard_widgets` na migração 044) é
um array json `[{id, enabled}]` na ordem de exibição; `import_cutoff_day`
(padrão 1) desloca lançamentos importados pro mês seguinte a partir
desse dia.

**`card_transactions`** e **`credit_card_payments`** — tabelas legadas,
anteriores a `docs/migrations`, de uma versão antiga do controle de
cartão (antes de `card_purchases`/`invoice_id` existirem). Não são mais
escritas por nenhum fluxo atual do app; `credit_card_payments` só
continua sendo lida (sempre retorna 0) num `LEFT JOIN` de compatibilidade
em `get_cards_overview`. Não devem ser usadas em código novo.

### 17.2 Funções (RPC)

Catálogo por domínio — nome, parâmetros principais e o que faz. Onde a
mesma função foi redefinida em várias migrações, só a versão final (mais
recente) é listada.

**Lançamentos (transactions)**
| Função | Parâmetros | O que faz |
|---|---|---|
| `add_transaction` | month_id, type, description, amount, category, card_id?, benefit_id?, is_expectation?, debit_card_id?, payment_method?, payment_date?, payment_time? | Insere um lançamento; debita saldo de VR/VA na hora se `benefit_id` + gasto real. |
| `update_transaction` | id, description, amount, category, card_id?, benefit_id?, is_expectation?, debit_card_id?, payment_method?, payment_date?, payment_time?, type? | Atualiza um lançamento (estorna e reaplica débito de VR/VA se mudou); `type` (040) permite trocar fixa↔variável. |
| `delete_transaction` | id | Remove um lançamento (estorna saldo de VR/VA se aplicável). |
| `import_transactions_bulk` | rows (jsonb[]) | Confirma uma importação de extrato/fatura: chama `add_transaction` por linha, marca `imported=true`, grava `import_raw` e `is_investment_movement` (041). |
| `get_month_summary` | month_id | Resumo do mês em JSON: entradas/saídas reais e previstas, saldo, saldo projetado, saldo acumulado, nº de previsões. Ignora compras no cartão e gastos com VR/VA no cálculo do saldo. Desde a 041, calcula dois conjuntos de entradas/saídas: um "completo" (tudo, alimenta Saldo/projetado/acumulado) e um "de exibição" que pula `is_investment_movement` (alimenta os cards Entradas/Saídas e os 4 campos por tipo). |
| `get_month_real_flow` | month_id | Helper interno de `get_saldo_acumulado`: entradas/saídas reais do mês, mesma regra do resumo. |
| `get_saldo_acumulado` | month_id | Saldo acumulado até o mês, a partir da âncora (`opening_balance`) mais recente em ou antes do mês, somando o fluxo real mês a mês. |
| `get_expenses_by_category` | month_id | Gastos reais (exclui previstos e VR/VA) somados por categoria. |
| `get_expenses_by_payment_method` | month_id | Gastos reais somados por forma de pagamento. |
| `get_month_investment_net` | month_id | Aportes menos saques do mês. |
| `get_total_investments` | — | Patrimônio total investido (todos os meses). |
| `get_benefit_balance_total` | — | Soma o saldo de todos os benefícios VR/VA ativos. |
| `billing_month` | date, cutoff_day | Calcula (ano, mês) de cobrança de uma data sob um dia de corte — réplica de `utils/helpers.py:billing_month`. |
| `recompute_cutoff_months` | cutoff_day | Remove lançamentos importados pro mês certo quando o usuário muda o dia de corte. |
| `create_month` / `ensure_month` | nome/ano/mês | Cria um período se não existir. Desde a 057, `create_month` não copia mais compras do cartão do mês anterior (ver `get_open_card_purchases`). |

**Cartões de crédito**
| Função | Parâmetros | O que faz |
|---|---|---|
| `get_cards_overview` | month_id | Por cartão: gasto no ciclo aberto ou fatura fechada pendente (o que existir), pago, em aberto, disponível, dias até fechar/vencer, `cycle_open`. `cycle_open` é `true` quando não há fatura fechada pendente (não usa mais conta de calendário — migração 039). |
| `pay_card_bill` | card_id, month_id | Cria uma linha em `card_invoices` com o total da fatura fechada e marca (`invoice_id`) as transações correspondentes — nunca apaga lançamentos. |
| `settle_due_card_invoices` | — | Quita automaticamente (auto_settled=true) qualquer fatura fechada cujo vencimento já passou sem pagamento manual; chamada uma vez por sessão. |
| `search_transactions` (058) | query, limit, offset | Lançamentos do usuário, em todos os meses, cuja descrição ou `import_raw` contém todas as palavras. Paginada (a API devolve no máximo 1000 linhas). Usa o helper `_search_norm` (maiúsculas, sem acento). |
| `get_open_card_purchases` (057) | month_id | Compras reais no cartão de meses anteriores ao informado ainda sem fatura (`invoice_id` nulo). Alimenta o bloco "Fatura em aberto"; ignora compras sem `payment_date`. |
| `get_card_invoices` | card_id | Histórico de faturas do cartão (mais recente primeiro). |
| `create_card_purchase` | card_id, description, category, installments (jsonb) | Cria `card_purchases` + uma transação por parcela (parcela do mês corrente é gasto real; futuras entram como previstas). |
| `delete_remaining_card_purchase_installments` | purchase_id | Apaga só as parcelas ainda previstas (futuras) de uma compra parcelada. |
| `get_debit_cards_overview` | month_id | Gasto do mês por cartão de débito (exclusivo web). |
| `_cycle_start` / `_cycle_due_date` / `_days_until` | closing_day / due_day | Helpers internos de data: início do ciclo atual, data de vencimento absoluta do ciclo mais recentemente fechado, dias até um dia-alvo do mês (com clamp pra meses curtos). |

**Benefícios (VR/VA)**
| Função | Parâmetros | O que faz |
|---|---|---|
| `get_benefits_overview` | — | Lista benefícios ativos com dias até a próxima renovação. |
| `create_benefit` | name, benefit_type, balance, renewal_day, recharge_amount, recharge_mode, color | Cria o benefício. |
| `apply_all_due_renewals` | — | Aplica todas as renovações pendentes de todos os benefícios (uma por mês perdido, se o app ficou muito tempo fechado), retorna um resumo pra toast; chamada uma vez por sessão. |
| `_renewal_date` / `_last_occurrence` / `_days_until_renewal` | — | Helpers internos de data de renovação (com clamp pra meses curtos). |

**Planejamento**
| Função | Parâmetros | O que faz |
|---|---|---|
| `save_plan` | month_id, income, items (jsonb), income_items (jsonb) | Cria/atualiza o plano do mês e substitui seus itens; fecha planos `ativo` de meses anteriores. Desde a 052 grava `is_last_business_day` de cada entrada (chave opcional). |
| `get_month_income` | month_id, include_expectations? | Soma de entradas do mês (usada no histórico de sugestão). |

**Dívidas**
| Função | Parâmetros | O que faz |
|---|---|---|
| `create_debt` | description, creditor, total_amount, category, notes, installments (jsonb), interest_rate? | Cria a dívida + suas parcelas. |
| `update_installment_amount` | inst_id, amount | Edita o valor de uma parcela e recalcula `total_amount` da dívida. |
| `pay_installment` | inst_id | Marca a parcela como paga — checklist puro, não lança gasto nem mexe no saldo. |
| `undo_installment_payment` | inst_id | Desfaz o pagamento. |
| `delete_installment` / `delete_debt` | inst_id / debt_id | Exclui parcela (recalcula total; some a dívida se ficou sem parcelas) ou a dívida inteira. |
| `get_month_debt_totals` | month_id | Parcelas não pagas com vencimento no mês, somadas por categoria. |
| `sync_debts_into_plan` | month_id | Sincroniza itens obrigatórios (`is_mandatory`) do plano ativo com as parcelas pendentes. |
| `get_debt_overview` | — | Resumo: total em aberto, nº de parcelas atrasadas, comprometimento dos próximos 6 meses. |

**Contas Fixas**
| Função | Parâmetros | O que faz |
|---|---|---|
| `create_fixed_bill` / `update_fixed_bill` / `delete_fixed_bill` | — | CRUD do template da conta recorrente. |
| `ensure_fixed_bill_instances` | year, month | Garante uma instância pendente no mês real pra cada conta ativa que ainda não tem uma (idempotente). |
| `update_fixed_bill_instance_amount` | instance_id, amount | Edita o valor de uma instância (ex.: luz/água variam mês a mês). |
| `pay_fixed_bill_instance` / `undo_fixed_bill_payment` | instance_id | Marca paga/pendente — checklist puro (desde a migração 025). |
| `get_pending_fixed_bills_total` | year, month | Soma das instâncias pendentes do mês real. |
| `get_fixed_bill_watch_data` | months (default 2) | Contas fixas ativas (criadas há mais de `months`) + lançamentos importados dos últimos `months` — dados brutos pro Guru Financeiro cruzar (a comparação de texto roda no cliente, não aqui). |

**Metas**
| Função | Parâmetros | O que faz |
|---|---|---|
| `create_recurring_goal` | name, target_amount?, monthly_amount, installments (jsonb) | Cria meta recorrente mensal + cronograma inicial. |
| `create_custom_goal` | name, target_amount, installments (jsonb, com dia) | Cria meta de cronograma personalizado (`schedule_type='custom'`). |
| `add_goal_installments` | goal_id, installments (jsonb) | Adiciona mais parcelas a uma meta já existente ("Gerar mais parcelas"/"+ Adicionar parcela"). |
| `contribute_goal_installment` / `undo_goal_installment_contribution` | inst_id | Marca/desmarca uma parcela como guardada; ajusta `saved_amount`. |
| `update_goal_installment_amount` / `delete_goal_installment` | inst_id, amount? | Edita/exclui uma parcela; recalcula `target_amount` como soma das parcelas **só** em metas recorrentes (não em `custom`, onde o alvo é independente). |
| `add_goal_contribution` | goal_id, amount | Aporte/saque avulso numa meta simples (valor negativo = saque); nunca deixa `saved_amount` negativo. |

**Investimentos**
| Função | Parâmetros | O que faz |
|---|---|---|
| `create_investment` | name, category, month_id, amount, note? | Cria o investimento + registra o aporte inicial. |
| `delete_investment` | investment_id | Exclui o investimento e todas as suas movimentações. |
| `create_mock_portfolio_bulk` | name, source, value_mode, items (jsonb) | Cria a carteira fictícia + todos os itens numa única operação (igual `create_investment`). |

**Compromissos futuros**
| Função | Parâmetros | O que faz |
|---|---|---|
| `get_future_commitments` | months (default 6) | Soma, mês a mês, parcelas de cartão previstas + fatura em aberto (rotulada pelo mês em que o ciclo começou) + dívidas em aberto + contas fixas pendentes. |
| `get_balance_projection` (043, redefinida na 054) | month_id | Simula dia a dia, de hoje até o fim do mês, o saldo esperado — desde a 054 com o mesmo cálculo do `get_livre_para_gastar` (saldo acumulado + `get_calendar_events`) — retorna `{day, balance, next_income_day}` do primeiro dia em que cruzaria zero, ou `null` se não é o mês corrente ou não acha nenhum dia problemático. |
| `get_livre_para_gastar` (051, redefinida na 053 e 055) | horizon_days (default 45), extra_amount?, extra_date? | Saldo acumulado real de hoje simulado dia a dia sobre `get_calendar_events`; retorna `{saldo_atual, livre, limite_dia, saldo_minimo, dia_critico, primeiro_negativo, entradas, saidas, dias, sem_renda}` — livre = menor saldo do período, limite_dia = menor saldo(t)/t, dia_critico = dia do menor saldo, primeiro_negativo (055) = primeiro dia abaixo de zero ou null. `extra_amount`/`extra_date` simulam uma saída hipotética ("e se?") sem gravar. Ver seção 9.3. |
| `get_livre_para_gastar_as` (053) | user_id, horizon_days | Mesmo cálculo pra um usuário específico — **só a role `service_role`** pode executar (usada pela Edge Function `quick-tx`, que roda com a chave de serviço); fixa o usuário na transação e chama `get_livre_para_gastar`. |
| `_card_due_for` (056) | closing_day, due_day, date | Vencimento da fatura do ciclo que contém a data (compra a partir do dia de fechamento cai no ciclo seguinte). |
| `_last_business_day` (052) | year, month | Último dia útil do mês (sexta se o último dia cair no fim de semana). |
| `get_calendar_events` (049, redefinida na 050, 051, 052 e 056) | start, end | Devolve também `raw_date` (data original, antes de "vencido → hoje"; 056). Visão unificada de tudo que tem data no intervalo — contas fixas, dívidas, metas, fatura de cartão (fechada e em aberto, via `_next_cycle_due_date`), parcelas futuras de cartão e previstos/renda planejada. Saída vencida e não paga aparece em `current_date` (mesma regra da 043); entrada fica na data real. Pura leitura — nenhuma tabela nova; ver seção 9.2. |
| `_next_cycle_due_date` (049) | closing_day, due_day | Data de vencimento projetada do ciclo de cartão **ainda aberto** (quando ele fechar e vencer) — mesma lógica de `_cycle_due_date`, um ciclo à frente. |

Grants: toda função é `grant execute ... to authenticated` — nunca
exposta a `anon`.

## 18. Arquitetura do código

### 18.1 Desktop (Python + CustomTkinter)

**Ponto de entrada — `main.py`**: `MainWindow(ctk.CTk)` é a única janela raiz
(nunca é destruída — as telas trocam como frames filhos). Cuida do
bootstrap visual (tema escuro, tamanho mínimo 1050x640, janela 1340x800
centralizada, ícone), de um patch pra um bug conhecido do CustomTkinter
5.2.2 + PyInstaller (`CTkButton.destroy()` levanta `AttributeError` em
certas condições), e do fluxo de login: se existe sessão salva
(`config.has_saved_session()`), mostra `ui.splash.SplashFrame` e tenta
restaurar em background; sem sessão salva, vai direto pro formulário
(`ui.login.LoginFrame`). `_prewarm_imports()` pré-importa `database`
(que já carrega o client do Supabase) e `matplotlib` em background
enquanto a tela de login está visível, pra esconder a latência desses
imports pesados.

**`config.py`**: credenciais do Supabase (URL + anon key) hardcoded no
módulo (`config.example.py` é o template sem valor real, pro
repositório). `get_client()` memoiza um único `supabase.Client` global.
`save_session`/`restore_session`/`has_saved_session`/`clear_session`
gerenciam o token salvo em `%APPDATA%/FinancasApp/.session`.

**`database.py`** (~1950 linhas) — camada de acesso a dados. Não há
SQLite local: tudo passa pelo `supabase-py`, com bastante lógica de
negócio em Python por cima (agregações, valores derivados). Padrão de
cache: dicionários no nível do módulo, indexados por `month_id` (ou
chaves compostas), um por domínio (`_tx_cache`, `_plan_cache`,
`_debts_cache`, `_benefits_cache`, etc.), cada um com sua própria função
`_invalidate*()` chamada depois de toda escrita; `clear_cache()` limpa
tudo de uma vez (logout, ou depois de mudar o dia de corte). A maior
parte do CRUD (meses, lançamentos, metas, cartões, investimentos,
dívidas, benefícios) é feita direto via `.table(...).select/insert/
update/delete()`, com a regra de negócio em Python — só uma parte vira
chamada de RPC (delegando pra mesma função SQL que o web usa, quando a
lógica precisa ficar idêntica nos dois): `get_cards_overview`,
`pay_card_bill`, `settle_due_card_invoices`, `get_card_invoices`,
`get_open_card_purchases`, `search_transactions`,
`create_card_purchase`, `delete_remaining_card_purchase_installments`,
`get_future_commitments`, e **todas** as escritas de Contas Fixas
(`ensure_fixed_bill_instances`, `create/update/delete_fixed_bill`,
`update_fixed_bill_instance_amount`, `pay_fixed_bill_instance`,
`undo_fixed_bill_payment`, `get_pending_fixed_bills_total`) e
`save_import_cutoff_day` (que chama a RPC `recompute_cutoff_months`).
Funções agrupadas por domínio: meses, lançamentos (inclui
`get_month_summary`/`get_saldo_acumulado`, a lógica mais pesada do
arquivo), metas, cartões de crédito, cartões de débito, investimentos,
planejamento mensal, dívidas, contas fixas, benefícios VR/VA,
exportação (`export_month_xlsx`), config do dashboard e dia de corte.

**`ui/` (23 arquivos, ~11.100 linhas)** — uma tela/feature por arquivo:

| Arquivo | Classe(s) principal(is) | Tela/feature |
|---|---|---|
| `app.py` | `FinanceApp` | Shell do app pós-login: monta sidebar + `MainContent`, seleção/criação/exclusão de mês, roda as checagens de renovação de benefício e quitação automática de fatura ao abrir. |
| `login.py` | `LoginFrame` | Tela de login/cadastro/recuperação de senha (dois painéis). |
| `splash.py` | `SplashFrame` | Tela de transição durante a restauração automática de sessão. |
| `main_content.py` | `MainContent` | Área de conteúdo: cabeçalho + abas (Dashboard/Lançamentos/Planejamento). |
| `sidebar.py` | `Sidebar` | Navegação lateral: lista/seleção de mês, botões de navegação. |
| `dashboard.py` | `Dashboard`, `EditDashboardDialog` | KPIs + gráficos (matplotlib) + Guru Financeiro; cards configuráveis pelo usuário. |
| `transactions.py` | `TransactionsTab` | Aba de Lançamentos: adicionar/editar/excluir, filtros, confirmação de previsão. |
| `credit_cards.py` | `CardPresetsBar`, `_PayBillDialog`, `_CardInvoiceHistoryDialog`, `_CardDialog`, `_NewCardPurchaseDialog` | Gestão de cartão de crédito: CRUD, pagar fatura, histórico de faturas, compra parcelada. |
| `debts.py` | `DebtsTab` + diálogos | Dívidas: cadastro com parcelas, pagar/desfazer, reagendar. |
| `goals.py` | `GoalsTab` + diálogos | Metas: simples, recorrente e cronograma personalizado. |
| `investments_hub.py` | `InvestmentsHub` | Investimentos: sub-abas Carteira/Perfil de Investidor/Alocação/Carteiras Fictícias (mesma estrutura de `commitments.py`). |
| `investments.py` | `InvestmentsTab` + diálogos | Sub-aba Carteira: criar, aportar/sacar, editar/excluir movimentação. |
| `investor_profile.py` | `InvestorProfileTab` | Sub-aba Perfil de Investidor: questionário, resultado, histórico. |
| `investment_allocation.py` | `InvestmentAllocationTab`, `_EditTargetsDialog` | Sub-aba Alocação: comparação carteira real × alvo, diagnóstico, editar metas. |
| `mock_portfolios.py` | `MockPortfoliosTab` + diálogos | Sub-aba Carteiras Fictícias: CRUD, 3 formas de criar, comparação lado a lado. |
| `portfolio_export_ui.py` | `export_portfolio`, `import_portfolio` | UI compartilhada de exportar/importar carteira em JSON (usada por Alocação e Carteiras Fictícias). |
| `disclaimer.py` | `make_disclaimer` | Aviso legal reutilizável nas telas de perfil/alocação/carteiras fictícias. |
| `planning.py` | `PlanningTab`, `_IncomeItemsDialog` | Planejamento mensal: sugestão de alocação por categoria, entradas de renda. |
| `import_statement.py` | `_Candidate`, `ImportTab` | Importação de extrato/fatura: seleção de arquivo, revisão/dedupe, confirmação. |
| `fixed_bills.py` | `FixedBillsTab` + diálogos | Contas fixas: checklist de vencimento, nunca lança gasto. |
| `benefits.py` | `BenefitsBar`, `_BenefitDialog` | Barra de benefícios VR/VA (dentro de Saídas Variáveis) + CRUD. |
| `commitments.py` | `CommitmentsTab` | Tela unificada Dívidas/Metas/Contas Fixas (abas). |
| `future_commitments.py` | `FutureCommitmentsTab` | Resumo dos Compromissos (somente leitura). |
| `calendar.py` | `CalendarTab`, `_DayEventsDialog` | Calendário financeiro: grade mensal sobre `get_calendar_events`, marcar como feito, adicionar previsto no dia. |
| `dialogs.py` | `_ErrorDialog`, `_InfoDialog`, `ConfirmDialog` | Diálogos modais reutilizáveis (erro/info/confirmação). |
| `report_dialog.py` | `ReportDialog` | Modal de geração do Relatório PDF por período. |
| `settings_dialog.py` | `SettingsDialog` | Configurações: dia de corte, atalho pro relatório PDF. |
| `theme.py` | (funções de módulo) | Tokens de design, fontes, aplicar/salvar/sincronizar tema com a nuvem (compartilhado com o web). |
| `theme_picker.py` | `ThemePickerDialog` | Modal de escolha de tema. |

**`utils/`**: `helpers.py` (constantes — `APP_VERSION`, categorias,
formas de pagamento, `format_currency`, `billing_month` — réplica da
função SQL homônima) e `plan_strategy.py` (`suggest_allocations`/
`estimate_income`: algoritmo de sugestão de orçamento por média
ponderada dos últimos 3 meses, com teto de 50% da renda pra
Investimentos, usado tanto pelo desktop quanto pelo web via porte
próprio).

**`parsers/`** (extrato bancário, exclusivo desktop): `base.py`
(`NormalizedRow`, `BankParser`, `guess_category`,
`looks_like_investment`, e os helpers genéricos de decodificação/valor
BR/forma de pagamento — `decode_bytes`, `strip_accents`,
`parse_brl_amount`, `clean_description`, `guess_payment_method_from_table`
— usados por todos os bancos), `registry.py` (`detect_parser`, tenta cada
parser em ordem), `inter/` com um parser por formato do Banco Inter
(`csv_extrato.py`, `ofx.py`, `pdf_extrato.py`, `credit_card_csv.py`) e
`bradesco/` com um parser por formato do Bradesco (`csv_extrato.py`,
`pdf_extrato.py` — cada `common.py` de banco só guarda a tabela de
palavras-chave de forma de pagamento, que muda de redação por banco).

**Outros arquivos**: `FinancasApp.spec` (build PyInstaller),
`requirements.txt`, `report.py` (gera o PDF do Relatório Financeiro
Completo com reportlab + matplotlib), `file_version_info.txt`
(metadados de versão do .exe), `assets/` (ícones).

**`supabase/functions/quick-tx/index.ts`** — a única Edge Function do
projeto (Deno/TypeScript, roda no Supabase, fora do desktop e do web).
Não faz parte de nenhum dos dois builds normais — deploy é manual pelo
painel do Supabase (ver seção 14). Tem sua própria implementação de
categorização por palavra-chave (`detectCategory`/`CATEGORY_KEYWORDS`),
com a mesma ideia de `parsers/base.py:guess_category`/
`web/src/lib/parsers/base.ts:guessCategory` mas copiada, não importada
— é um terceiro lugar a lembrar de atualizar se a lista de categorias
por palavra-chave mudar.

### 18.2 Web (React + TypeScript + Vite)

**Entrada e rotas — `src/main.tsx`/`src/App.tsx`**: `QueryClientProvider`
(TanStack Query) + `AuthProvider` no topo; roteamento com
`react-router-dom`. Rotas públicas (`/login`, `/cadastro`,
`/esqueci-senha`, `/reset-password`) redirecionam pra `/` se já
autenticado; todo o resto vive sob `ThemeProvider` → `MonthProvider` →
`TxFormProvider` → `Layout`, com redirect pra `/login` se não
autenticado. `/importar` é **lazy-loaded** (evita carregar o `pdfjs-dist`,
~440kB, pra quem nunca importa extrato) com um `ChunkErrorBoundary` que
recarrega a página sozinho se um chunk falhar (deploy novo no ar
enquanto a aba estava aberta). Rotas antigas (`/beneficios`, `/dividas`,
`/metas`, `/contas-fixas`) redirecionam pras rotas atuais.

| Rota | Página |
|---|---|
| `/` | `Dashboard` |
| `/lancamentos` | `Transactions` |
| `/cartoes` | `Cards` |
| `/planejamento` | `Planning` |
| `/compromissos` (`?tab=dividas\|metas\|contas-fixas`) | `Commitments` |
| `/investimentos` (`?tab=carteira\|perfil\|alocacao\|ficticias`) | `Investments` |
| `/compromissos-futuros` | `FutureCommitments` |
| `/calendario` | `Calendar` |
| `/importar` | `Import` (lazy) |
| `/mais` | `More` |
| `/configuracoes` | `Settings` |

**`src/pages/`**: um componente por tela (`Dashboard.tsx`,
`Transactions.tsx`, `Cards.tsx`, `Commitments.tsx` com `Debts.tsx`/
`Goals.tsx`/`FixedBills.tsx` como abas, `Planning.tsx`,
`Investments.tsx` com `InvestmentsList.tsx`/`InvestorProfile.tsx`/
`AllocationComparison.tsx`/`MockPortfolios.tsx` como abas (mesmo
mecanismo `?tab=` de `Commitments.tsx`), `FutureCommitments.tsx`,
`Calendar.tsx` (grade mensal sobre `get_calendar_events`),
`Import.tsx`, `More.tsx`, `Settings.tsx`, mais as telas de
autenticação `Login.tsx`/`SignUp.tsx`/`ForgotPassword.tsx`/
`ResetPassword.tsx`).

**`src/components/`** — principais: `Layout.tsx` (shell: sidebar/nav
inferior, seletor de mês, tema, botão flutuante de novo lançamento,
roda `useRenewalCheck()`/`useCardInvoicesSettle()` uma vez por sessão),
`TxForm.tsx` (modal de add/editar lançamento), `CardForm.tsx`/
`CardPurchaseForm.tsx`/`CardInvoiceHistory.tsx`/`CardRiskBanner.tsx`
(cartões), `BenefitForm.tsx`, `DebtForm.tsx`/`EditDebtForm.tsx`/
`DebtDialogs.tsx`, `GoalDialogs.tsx`/`RecurringGoalForm.tsx`,
`InvestmentDialogs.tsx`, `MockPortfolioDialogs.tsx` (criar/renomear/
excluir carteira fictícia + export/import), `Disclaimer.tsx`,
`IncomeDialog.tsx`, `AddMonthDialog.tsx`/
`EditMonthDialog.tsx`, `ThemeDialog.tsx`, `AddCardPicker.tsx`/
`EditableCard.tsx` (dashboard arrastável, `@dnd-kit`),
`Skeleton.tsx`, `ChunkErrorBoundary.tsx`, `Sidebar.tsx`.

**`src/lib/`** (camada compartilhada):
- `api.ts` (~1030 linhas, ~90 funções) — toda a comunicação com o
  Supabase (RPC + tabelas), organizada pelos mesmos domínios do banco
  (seção 17).
- `types.ts` (~310 linhas) — tipos TypeScript espelhando o schema.
- `tips.ts` — motor do Guru Financeiro (porte fiel de
  `ui/dashboard.py:_build_tips`, ver seção 10.1).
- `dashboardCards.tsx` (~870 linhas) — registro + implementação dos
  ~20 cards do Dashboard (gráficos via `recharts`).
- `format.ts`, `constants.ts` — formatação (moeda, datas) e listas
  estáticas (categorias, formas de pagamento).
- `month.tsx`, `auth.tsx`, `theme.tsx`, `txform.tsx` — contexts React
  pro mês selecionado, sessão, tema e o modal global de lançamento.
- `themes.ts` — paletas de cor (réplica de `ui/theme.py`).
- `supabase.ts` — client singleton, com adapter de storage
  customizado pra "Lembrar de mim" (localStorage vs sessionStorage).
- `debtStatus.ts`, `investmentBalance.ts`, `planStrategy.ts` — portes
  puros de lógica do desktop (status de parcela, saldo de investimento,
  sugestão de orçamento).
- `investorProfileQuiz.ts`, `assetClasses.ts`,
  `targetAllocationDefaults.ts`, `allocationStrategy.ts`,
  `portfolioIo.ts` — portes puros do perfil de investidor/alocação
  (ver 7.1): perguntas/pontuação do questionário, taxonomia de classe
  de ativo, valores-padrão de meta por perfil, comparação carteira ×
  alvo + diagnóstico, e validação/montagem do JSON de export/import.
- `exportXlsx.ts`, `reportCharts.ts`, `reportPdf.ts` — exportação
  .xlsx e geração do Relatório PDF (ver seção 12), carregados sob
  demanda.

**`src/lib/parsers/`** (extrato bancário, web): mesmo desenho do
desktop — `types.ts`/`base.ts`/`common.ts`/`pdfText.ts` (extração de
texto de PDF via `pdfjs-dist`, compartilhada entre bancos)/`registry.ts`
(`detectAndParse` — tenta `parse()` de cada sniff-match em ordem até
achar linhas, não só o primeiro sniff que bate, porque o sniff de PDF só
confere a extensão de forma síncrona) + `inter/creditCardCsv.ts`,
`inter/csvExtrato.ts`, `inter/ofx.ts`, `inter/pdfExtrato.ts` e
`bradesco/csvExtrato.ts`, `bradesco/pdfExtrato.ts`.

**PWA/config**: `vite.config.ts` (plugin React + Tailwind v4 +
`vite-plugin-pwa`, manifest com nome/ícones/cor do des.tino),
`vercel.json` (rewrite de SPA), `index.html` (meta tags PWA/iOS).

### 18.3 Convenção de sincronia entre plataformas

Onde uma regra de negócio precisa se comportar identicamente nas duas
versões (cálculo de saldo, ciclo de fatura, dicas do Guru Financeiro,
sugestão de orçamento, categorização automática na importação), o
projeto usa uma de duas estratégias: **centralizar em SQL** (a função
RPC é a única implementação, ambas as plataformas só chamam) sempre que
possível, ou **manter dois portes fiéis comentados um pro outro**
quando a lógica precisa rodar no cliente (ex.: `ui/dashboard.py:
_build_tips` ↔ `web/src/lib/tips.ts`; `utils/plan_strategy.py` ↔
`web/src/lib/planStrategy.ts`; `parsers/base.py` ↔
`web/src/lib/parsers/base.ts`; `database.py:get_daily_spending` ↔
`web/src/lib/api.ts:fetchDailySpending` — este último **não** é uma
RPC: cada plataforma busca todas as `transactions` e agrega os últimos
N dias no próprio cliente; `utils/investor_profile_quiz.py` ↔
`web/src/lib/investorProfileQuiz.ts`; `utils/allocation_strategy.py` ↔
`web/src/lib/allocationStrategy.ts`; `utils/asset_classes.py` ↔
`web/src/lib/assetClasses.ts`; `utils/target_allocation_defaults.py` ↔
`web/src/lib/targetAllocationDefaults.ts`; `utils/portfolio_io.py` ↔
`web/src/lib/portfolioIo.ts`; `utils/pending_match.py` ↔
`web/src/lib/pendingMatch.ts` — baixa automática na importação; o
Calendário/"Livre para gastar" em si é SQL centralizado,
`get_calendar_events`/`get_livre_para_gastar`). Mudar uma dessas regras exige lembrar de
replicar no par — não há teste automatizado que garanta a sincronia, é
convenção mantida manualmente.
