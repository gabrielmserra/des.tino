// Palavras-chave → categoria, aplicadas sobre a descrição em maiúsculas sem
// acento. Best-effort — o usuário sempre pode ajustar na tela de revisão.
// Valem pra TODOS os usuários: só termos genéricos e redes conhecidas.
// Estabelecimento específico de alguém vira regra dele (import_rules).
// Mantido em sincronia com parsers/base.py (desktop).
// Pix/TED pra pessoa física (só o nome, sem palavra-chave de estabelecimento)
// nunca vai ser categorizado automaticamente — não tem como saber o motivo
// só pela descrição, fica "Outros" mesmo e o usuário ajusta na revisão.
import { stripAccents } from './common'

const CATEGORY_KEYWORDS: [string[], string][] = [
  [['FOOD', 'IFOOD', 'RAPPI', 'UBER EATS', 'RESTAURANTE', 'LANCHONETE', 'LANCHON',
    'PADARIA', 'PANIFIC', 'CAFE', 'CAFFE', 'PANQUECA', 'CHURRASCARIA', 'PIZZARIA',
    'PIZZA', 'BURGER', 'BURGUER', 'ACOUGUE', 'MERCADO', 'SUPERMERCADO',
    'HORTIFRUTI', 'CULINARIA', 'GASTRONOMIA', 'DOCERIA', 'SORVETERIA',
    'CONVENIENCIA', 'EMPORIO', 'BISTRO', 'COZINHA', 'BOTECO', 'CERVEJARIA',
    'ADEGA',
    'MASSAS', 'ESPETINHOS', 'ESFIHA', 'ESFIRRA', 'TEMAKI',
    'SUSHI', 'YAKISOBA', 'CHURRASCO', 'GRELHADOS', 'QUITANDA', 'ROTISSERIE',
    'FOOD TRUCK', 'FOODTRUCK', 'ACAI', 'ACAITERIA', 'CROCERIA', 'PARRILLA',
    'CANTINA', 'TRATTORIA', 'TRATORIA', 'CUISINE', 'CUISINA', 'CUCINA',
    'PIZZA HUT', 'DOMINOS', 'MC DONALD', 'MCDONALD',
    'BURGER KING', 'BOBS', 'HABIBS', 'SUBWAY', 'GIRAFFAS', 'SPOLETO',
    'CHINA IN BOX', 'OUTBACK', 'MADERO', 'COCO BAMBU', 'KFC', 'POPEYES',
    'STARBUCKS', 'CACAU SHOW', 'KOPENHAGEN', 'GELATERIA', 'TAPIOCARIA',
    'CREPERIA', 'HAMBURGUERIA', 'PASTELARIA', 'PASTEL', 'COXINHA',
    'SALGADERIA', 'CARREFOUR', 'ATACADAO', 'ASSAI', 'EXTRA', 'PAO DE ACUCAR',
    'DIA SUPERMERCADO', 'ANGELONI', 'GIASSI', 'BISTEK', 'KOCH', 'CONDOR',
    'ZAFFARI', 'MUFFATO', 'FRIGORIFICO'], 'Alimentação'],
  [['UBER', '99APP', '99POP', 'POSTO', 'COMBUSTIVEL', 'GASOLINA', 'ETANOL',
    'AUTO POSTO', 'PETRO', 'ESTACIONAMENTO', 'PEDAGIO', 'METRO', 'ONIBUS', 'PARKING',
    'PASSAGEM', 'LOCADORA', 'OFICINA', 'AUTOPECAS', 'BORRACHARIA',
    'MECANICA', 'TRANSPORTE', 'CABIFY', 'INDRIVER', 'IN DRIVER',
    'ALUGUEL DE CARRO', 'LOCALIZA', 'MOVIDA', 'UNIDAS', 'IPVA',
    'DESPACHANTE', 'PNEU', 'LAVA JATO', 'LAVAJATO', 'BILHETE UNICO',
    'SPTRANS', 'CPTM', 'VIA MOBILIDADE', 'BRT', 'RECARGA VEICULAR',
    'TROCA DE OLEO', 'FUNILARIA'], 'Transporte'],
  [['FARMACIA', 'DROGARIA', 'HOSPITAL', 'CLINICA', 'LABORATORIO',
    'CONSULTA', 'PLANO DE SAUDE', 'UNIMED', 'AMIL', 'ODONTO', 'DENTISTA',
    'FISIOTERAPIA', 'PSICOLOG', 'ACADEMIA', 'SMARTFIT', 'PRONTO SOCORRO',
    'PRONTO ATENDIMENTO', 'UPA ', 'EXAME', 'RAIO X', 'TOMOGRAFIA',
    'ULTRASSOM', 'HEMOGRAMA', 'DASA', 'FLEURY', 'HAPVIDA', 'NOTREDAME',
    'SULAMERICA', 'PSIQUIATRA', 'NUTRICIONISTA', 'OFTALMO', 'OTORRINO',
    'PEDIATRA', 'GINECOLOG', 'VACINA', 'DROGASIL', 'PAGUE MENOS',
    'PACHECO', 'FARMACIA RAIA', 'DROGARIA ONOFRE', 'PANVEL', 'CROSSFIT',
    'PILATES', 'YOGA', 'FISIO'], 'Saúde'],
  [['NETFLIX', 'SPOTIFY', 'AMAZON PRIME', 'DISNEY', 'HBO', 'YOUTUBE',
    'ASSINATURA', 'MENSALIDADE', 'ICLOUD', 'GOOGLE ONE', 'DEEZER',
    'PRIME VIDEO', 'PARAMOUNT', 'GLOBOPLAY', 'APPLE MUSIC', 'APPLE TV',
    'GAME PASS', 'PLAYSTATION PLUS', 'STEAM', 'KINDLE UNLIMITED', 'ADOBE',
    'CANVA', 'CHATGPT', 'OPENAI', 'NOTION', 'DROPBOX', 'ONEDRIVE'], 'Assinaturas'],
  [['CINEMA', 'INGRESSO', 'TEATRO', 'SHOW', 'BALADA', 'JOGO', 'GAMING',
    'APOSTA', 'BET', 'BOLICHE', 'PARQUE', 'CLUBE', 'FESTA', 'EVENTO', 'SHOPPING', 'BAR ', 'BEER', 'KARTODROMO', 'ESCAPE ROOM', 'ZOOLOGICO',
    'MUSEU', 'EXPOSICAO', 'FESTIVAL', 'CASA NOTURNA', 'PUB ', 'KARAOKE',
    'SINUCA', 'BILHAR', 'FLIPERAMA', 'SYMPLA', 'EVENTIM'], 'Lazer'],
  [['ALUGUEL', 'CONDOMINIO', 'IPTU', 'LUZ', 'ENERGIA', 'COPEL', 'SABESP',
    'AGUA', 'INTERNET', 'TELEFONE', 'CLARO', 'VIVO', 'TIM ', 'OI ',
    'IMOBILIARIA', 'REFORMA', 'MATERIAL DE CONSTRUCAO', 'PORTARIA',
    'SEGURO RESIDENCIAL', 'ENCANADOR', 'ELETRICISTA', 'CHAVEIRO',
    'DEDETIZACAO', 'GAS ENCANADO', 'ULTRAGAZ', 'COPAGAZ', 'LIQUIGAS',
    'CEMIG', 'ENEL', 'CELESC', 'CASAN', 'CPFL'], 'Moradia'],
  [['FACULDADE', 'ESCOLA', 'CURSO', 'UDEMY', 'ALURA', 'COLEGIO',
    'UNIVERSIDADE', 'LIVRARIA', 'MATERIAL ESCOLAR', 'APOSTILA', 'SARAIVA',
    'KUMON', 'WIZARD', 'CCAA', 'CNA ', 'FISK', 'COURSERA', 'HOTMART'], 'Educação'],
  [['LOJA', 'MAGAZINE', 'VESTUARIO', 'CALCADOS', 'BOUTIQUE',
    'MODA', 'CONFECCOES', 'RENNER', 'RIACHUELO', 'ZARA', 'HERING',
    'MARISA', 'CENTAURO', 'NIKE', 'ADIDAS', 'DECATHLON', 'MELISSA',
    'AREZZO', 'TRACK FIELD', 'SAPATARIA'], 'Vestuário'],
  [['PET ', 'VETERINAR', 'PETSHOP', 'PET SHOP', 'RACAO', 'BANHO E TOSA',
    'ADESTRAMENTO', 'COBASI', 'PETZ', 'PETLOVE'], 'Pets'],
  [['SALAO', 'BARBEARIA', 'ESTETICA', 'MANICURE', 'CABELEIREIRO',
    'COSMETICO', 'PERFUMARIA', 'SPA ', 'DEPILACAO', 'BRONZEAMENTO',
    'PODOLOGIA', 'TATUAGEM', 'PIERCING', 'BOTICARIO', 'NATURA',
    'EUDORA', 'AVON', 'MASSAGEM'], 'Cuidados Pessoais'],
  [['HOTEL', 'POUSADA', 'HOSTEL', 'AIRBNB', 'CVC', 'AGENCIA DE VIAGEM',
    'PASSAGEM AEREA', 'AZUL', 'GOL LINHAS', 'LATAM', 'DECOLAR',
    '123 MILHAS', 'MAXMILHAS', 'BOOKING', 'TRIVAGO', 'EXPEDIA',
    'SEGURO VIAGEM'], 'Viagem'],
]

const INVESTMENT_KEYWORDS = [
  'TESOURO DIRETO', 'APLICACAO', 'APLICAÇÃO', 'RESGATE',
  'CDB', 'LCI', 'LCA', 'FUNDO DE INVESTIMENTO', 'SELIC',
]

// Siglas curtas demais pra virar substring simples (colidiriam com qualquer
// palavra que contenha essas letras juntas) — só contam quando aparecem como
// palavra isolada. "IFD" é abreviação comum de iFood em lançamentos de cartão.
const ISOLATED_KEYWORDS: [RegExp, string][] = [
  [/\bIFD\b/, 'Alimentação'],
]

/** [categoria, termos] do app, pra mostrar no grupo "Padrão" das regras. */
export function defaultKeywords(): [string, string[]][] {
  return CATEGORY_KEYWORDS.map(([keywords, category]) => [
    category,
    [
      ...ISOLATED_KEYWORDS.filter(([, c]) => c === category).map(([p]) => p.source.replaceAll('\\b', '')),
      ...keywords.map((k) => k.trim()),
    ],
  ])
}

export function guessCategory(description: string): string {
  const upper = stripAccents(description).toUpperCase()
  for (const [pattern, category] of ISOLATED_KEYWORDS) {
    if (pattern.test(upper)) return category
  }
  for (const [keywords, category] of CATEGORY_KEYWORDS) {
    if (keywords.some((k) => upper.includes(k))) return category
  }
  return 'Outros'
}

export function looksLikeInvestment(historico: string): boolean {
  const upper = stripAccents(historico).toUpperCase()
  return INVESTMENT_KEYWORDS.some((k) => upper.includes(stripAccents(k)))
}
