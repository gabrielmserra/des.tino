# des.tino

Guia para trabalhar neste repositório. Escrito em 2026-12-29, atualizado na v4.7.8. Referência detalhada de telas, tabelas e RPCs:
`docs/FUNCIONALIDADES.md`.

> O repositório é público. Não coloque aqui (nem em nenhum arquivo versionado)
> segredos, e-mails ou valores financeiros reais.

## Objetivo

App de finanças pessoais em português. Junta lançamentos, cartões, VR/VA,
planejamento mensal, dívidas, metas, contas fixas e investimentos, e responde
"quanto posso gastar agora sem faltar para o que já está previsto?" (Calendário
e card "Livre para gastar").

Três formas de uso, sobre o mesmo banco Supabase:

| Cliente | Pasta | Tecnologia | Distribuição |
|---|---|---|---|
| Desktop Windows | raiz, `ui/` | Python 3.12, CustomTkinter, matplotlib | `destino.exe` no GitHub Releases |
| Site / PWA | `web/` | React 19, TypeScript, Vite, Tailwind 4, TanStack Query | Vercel, a cada push na `main` |
| Voz (iPhone) | `supabase/functions/quick-tx/` | Edge Function em Deno | GitHub Actions |

**Quem usa** (confirmado em 2026-12-29): só o dono usa ativamente, mas outras
pessoas já têm conta. Trate o app como multiusuário: isolamento entre contas é
requisito.

## Arquitetura

```
ui/*.py -> database.py --+
web/src -> lib/api.ts ---+--> Supabase (Postgres + Auth, RLS por usuário)
Atalho iOS -> quick-tx --+
```

- **Banco**: `docs/migrations/NNN_*.sql`, 001 a 058
  aplicadas em produção (confirmado em 2026-12-29). RLS isola os usuários. As
  RPCs são `SECURITY INVOKER`. As tabelas `months`, `transactions`,
  `credit_cards`, `investments`, `investment_movements` e `goals` são anteriores
  às migrações. Para criar um banco do zero, use `docs/schema/estrutura_056.sql`
  e depois as migrações a partir da 057.
- **Desktop**: `main.py` (janela, sessão) → `ui/app.py` (`FinanceApp`, navegação)
  → `ui/main_content.py` (abas do mês). `database.py` concentra o acesso a dados
  e tem caches em memória no nível do módulo.
- **Site**: `src/App.tsx` (rotas) → `src/pages/` → `src/lib/api.ts` (todo o
  acesso ao Supabase). Contexts em `src/lib/{auth,month,theme,txform}.tsx`.
- **quick-tx**: usa a chave de serviço, que ignora a RLS. Autentica por segredo
  próprio, por isso o deploy usa `--no-verify-jwt`. Atende um único usuário, fixo
  em `QUICK_TX_USER_ID`.

### Onde mora cada regra

O site usa RPC para quase toda regra. O desktop só chama RPC em parte dos casos
(cartões, contas fixas, calendário, projeções); no resto, `database.py`
reimplementa a regra do SQL. **Nada testa essa sincronia automaticamente.** Ao
mudar uma regra, mude todas as cópias:

| Regra | Cópias |
|---|---|
| Resumo do mês e saldo acumulado | `database.py` ↔ `get_month_summary`, `get_month_real_flow`, `get_saldo_acumulado` (SQL) |
| Mês de cobrança (dia de corte) | `utils/helpers.py` ↔ `web/src/lib/format.ts` ↔ `billing_month` (SQL) |
| Mês em que as telas abrem | `utils/helpers.py:default_month` ↔ `web/src/lib/format.ts:defaultMonth` |
| Categorias por palavra-chave | `parsers/base.py` ↔ `web/src/lib/parsers/base.ts` ↔ `quick-tx/index.ts` |
| Regras de categoria do usuário | `utils/import_rules.py` ↔ `web/src/lib/importRules.ts` |
| Parsers de extrato | `parsers/` ↔ `web/src/lib/parsers/` |
| Guru Financeiro | `ui/dashboard.py:_build_tips` ↔ `web/src/lib/tips.ts` |
| Sugestão de orçamento | `utils/plan_strategy.py` ↔ `web/src/lib/planStrategy.ts` |
| Baixa na importação | `utils/pending_match.py` ↔ `web/src/lib/pendingMatch.ts` |
| Detecção de duplicata | `ui/import_statement.py` ↔ `web/src/pages/Import.tsx` |
| Investidor, alocação e carteiras | `utils/{investor_profile_quiz,allocation_strategy,asset_classes,target_allocation_defaults,portfolio_io}.py` ↔ equivalentes em `web/src/lib/` |
| Cards do Dashboard (mesmos ids) | `ui/dashboard.py:CARD_CATALOG` ↔ `web/src/lib/dashboardCards.tsx` |
| Temas | `ui/theme.py` ↔ `web/src/lib/themes.ts` |

### Convenções

- **Tkinter**: rede em thread daemon; widgets só na thread principal, via
  `self.after(0, ...)`. Figuras do matplotlib nunca em paralelo.
- **Caches do desktop**: toda escrita em `database.py` precisa invalidar o cache
  do seu domínio, e todo cache novo entra em `clear_cache` (logout).
- **Trocar de tema** recria a UI inteira. Use `T.BG` etc. (`import ui.theme as T`),
  nunca `from ui.theme import BG`, que congela a cor.
- **SQL**: não edite migração antiga; crie a próxima. Se mudar os parâmetros ou o
  tipo de retorno de uma função, faça `drop function` da assinatura antiga antes.
  Antes de redefinir uma função, ache a definição mais recente (várias foram
  refeitas).
- **Tabela nova**: `user_id default auth.uid()` + RLS. O site não envia `user_id`.
- **PDF no site**: o `sniff` só vê a extensão; use `detectAndParse`, não
  `detectParser`.
- **Mês inicial**: use `default_month`/`defaultMonth`, nunca `months[0]`: podem
  existir meses futuros, criados por parcelas de cartão.
- No Dashboard, o termo é "card", não "widget".

## Decisões já tomadas

Não reverta sem falar com o usuário.

**Saldo**
- Compra no cartão nunca entra no saldo, paga ou não. O dinheiro só sai quando o
  pagamento da fatura aparece no extrato da conta corrente (v4.3.8).
- "Pagar" dívida, meta, conta fixa ou fatura é só checklist: não cria lançamento
  nem mexe no saldo.
- Gasto com VR/VA sai do saldo do benefício, não do caixa nem do plano.
- Aporte/resgate importado (`is_investment_movement`) conta no Saldo, mas não nos
  cards Entradas/Saídas (v4.4.7).
- O saldo acumulado parte da âncora `months.opening_balance` mais recente.

**Cartão**
- O ciclo segue `closing_day` e `payment_date`, nunca o `month_id` nem o dia de
  corte.
- Pagar a fatura vincula as compras a `card_invoices` via `invoice_id`; nada é
  apagado. Fatura vencida é quitada sozinha ao abrir o app.
- Cada compra existe uma vez só, no mês em que foi feita; criar um mês não copia
  nada (057). O que ainda não foi pago aparece no bloco "Fatura em aberto" de
  Lançamentos, só leitura e fora dos totais.
- Não há mais cadastro de cartão de débito; "Débito" é só forma de pagamento.

**Calendário e "Livre para gastar"**
- São visões sobre os dados existentes. O alerta de saldo negativo usa a mesma
  base de cálculo (migração 054), para os dois nunca se contradizerem.
- Saída vencida e não paga conta hoje.
- Renda variável entra pelo valor do Planejamento. Mês sem plano repete o último.
- Entrada prevista some se houver lançamento real a até 7 dias e 20% de diferença.
- "Último dia útil" considera só fins de semana.

**Importação**
- Baixa de pendência é sempre sugerida, nunca automática. Previsto que casa é
  confirmado, não duplicado.
- Duplicata = mesmo valor, mesmo dia exato e descrição parecida (≥ 0,6), comparada
  com `import_raw`, que não muda se o lançamento for renomeado.
- Regras de categoria do usuário (`import_rules`) valem só na importação e só para
  saídas. Vence a mais específica: com valor, depois texto mais longo.
  Grupo é só organização; o "Padrão" é de leitura e sai das palavras-chave do código.
- As palavras-chave do código valem para todas as contas: só termos genéricos e
  redes conhecidas. Estabelecimento específico vira regra do usuário. O quick-tx,
  que só atende o dono, não lê as regras e mantém os termos dele no código.
- O dia de corte só move lançamentos importados, nunca os manuais.

**Produto e técnica**
- O desktop não será migrado para usar só RPCs: risco de regressão sem ganho.
- O Guru Financeiro é baseado em regras. A versão com a API do Claude foi removida
  no dia seguinte.
- Carteiras fictícias nunca tocam dados reais. Textos de investimento são
  educativos, nunca recomendação.
- Título longo no celular expande ao toque. Rolagem horizontal foi tentada quatro
  vezes e falhou no Safari do iPhone.

## Como rodar

**Desktop** (Windows, Python 3.12):

```powershell
pip install -r requirements.txt
Copy-Item config.example.py config.py   # só se config.py não existir; preencha URL e anon key
python main.py
pyinstaller FinancasApp.spec --noconfirm   # gera dist/destino.exe
```

**Site** (a partir de `web/`):

```powershell
npm install
Copy-Item .env.example .env.local   # só se não existir; preencha as duas variáveis
npm run dev
npm run build    # checa os tipos (tsc) e gera o build
npm run lint
```

- `config.py` e `.env.local` ficam fora do git.
- **Não há testes automatizados nem banco de testes**: tudo é testado no banco de
  produção, que também tem dados de outras pessoas. Dados de teste devem ser
  identificáveis ("TESTE") e apagados no fim. SQL que altera ou apaga dados: mostre
  antes e confirme com o usuário.
- Migrações: coladas à mão no SQL Editor do Supabase, em ordem.
- quick-tx: ver `docs/integrations/quick-tx-ios.md`.

## Entrega

1. Se houver SQL, a migração precisa rodar **antes** do push: o push na `main`
   publica o site na hora.
2. Atualize `docs/FUNCIONALIDADES.md` com tudo o que mudou.
3. Em release do desktop, suba a versão em `utils/helpers.py` (`APP_VERSION`) e em
   `file_version_info.txt` (quatro campos). Patch +1, e o 10 vira o dígito de
   cima: 4.7.9 → 4.8.0, 4.9.9 → 5.0.0.
4. Commit e push na `main`; depois tag `vX.Y.Z`, que dispara `release.yml`
   (compila, assina se houver certificado e publica). As releases saem
   **sem assinatura** (conferido na v4.7.6).
5. Termine com um resumo do que se aplica: commit, tag, push, build no Actions e
   local, SQL, quick-tx e dados de teste esquecidos.

Mudança em `supabase/functions/quick-tx/` é publicada por `deploy-quick-tx.yml`.
`keep-alive.yml` consulta o banco todo dia para o plano grátis não pausar.

O repositório fica no OneDrive: o git precisa de
`git config windows.appendAtomically false`. O remoto usa SSH.

## O que falta fazer

Não há backlog no repositório, e os commits citam um que não está aqui. A lista
abaixo vem da leitura do código.

**Prováveis bugs** (vistos na leitura, não reproduzidos)
- [ ] Com dia de corte > 1, um salário importado após o corte vai para o mês
      seguinte. `get_livre_para_gastar` soma só até o mês do calendário, mas já
      remove a entrada prevista: o valor some da conta até o mês virar. Não afeta
      o dono, que usa corte 1 (confirmado em 2026-12-29); afeta outras contas com
      corte maior.
- [ ] "Hoje" em UTC: o site usa `toISOString()` em 4 pontos (ex.: data padrão do
      `TxForm`) e o SQL usa `current_date` sem fixar fuso. Após as 21h em Brasília,
      pode virar o dia seguinte.
- [ ] `ui/app.py:_rebuild_ui` não recria Importar, Resumo dos Compromissos e
      Calendário, que ficam com o tema antigo.
- [ ] Confirmar no Calendário um previsto pago com VR/VA não debita o benefício
      (desktop e site).
- [ ] No Calendário do desktop, confirmar um previsto invalida o cache do mês da
      data exibida, que pode não ser o mês do lançamento.

**Lacunas conhecidas**
- [ ] Feriados na regra de "último dia útil".
- [ ] Bradesco: OFX e fatura do cartão, por falta de amostra real.
- [ ] Testes automatizados, a começar pelas regras duplicadas.
- [ ] Backup periódico. O primeiro foi feito à mão em 2026-12-29, fora do
      repositório (estrutura e dados do schema `public`, sem os logins de `auth`).
      O arquivo de dados nunca pode ser versionado.
- [ ] Banco de testes separado do de produção.
- [ ] Assinatura do `destino.exe`: `release.yml` já suporta, via secrets
      `CODE_SIGNING_CERT` e `CODE_SIGNING_PASSWORD`.
- [ ] Versões fixas em `requirements.txt`.

**Limpeza**
- [ ] `FUNCIONALIDADES.md` desatualizado: diz na seção
      18.1 que o deploy do quick-tx é manual e na 2 que o site cria o mês sozinho ao
      navegar.
- [ ] `web/README.md` ainda é o modelo do Vite.
- [ ] Código sem uso em `database.py`: `*_card_transaction*` e `_bill_cache`.
- [ ] `docs/specs/` traz os pedidos originais; várias regras mudaram depois. Use
      como histórico, não como referência.
