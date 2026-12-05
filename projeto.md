PROJETO - Aplicativo Orçamento (app 3 em 1)

Atualizado em 05/12/2026

O que é o app?

App Flutter chamado "Meu Orçamento" / orcamento_app para Android, agora 3 em 1: Orçamento, Agenda (com assistente) e Notas.
Usuário é iniciante, não programa, edita tudo pelo app do GitHub no celular e gera o APK pelo GitHub Actions.

Como o Claude deve trabalhar com este usuário

• Responder em português, curto e direto (o usuário pede "só o que mudar" ou "o arquivo completo" para gastar menos).
• Quando houver correção ou erro de build, mandar o arquivo completo para colar por cima do antigo. Colar pedaços à mão já gerou erros de sintaxe (lugar errado, falta de ;, widget dentro de outro).
• Quando o usuário pedir só "o que alterar", dizer em qual arquivo e dar uma linha para procurar e onde colar (acima/abaixo/trocar).
• Ser honesto: o Claude não compila o código aqui. Dizer isso e pedir o log do Actions se o build falhar.
• Não mudar funções quando o pedido é só visual.

Repositório

• Nome no GitHub: Aplicativo-Orcamento (organização Bot-Orcamento-Pessoal). Branch principal: main.
• Como gera o APK: GitHub Actions > Ações > EXECUTAR FLUXO (manual, não roda sozinho no push).
• Workflow: .github/workflows/build.yml usa Flutter stable-3.50.1, Java 17, flutter build apk --release, APK salvo como Artifact.
• Como atualizar o código: GitHub (app no celular) > lib/<arquivo>.dart > lápis > apagar tudo > colar o código novo > commit > rodar EXECUTAR FLUXO.
• Aviso que aparece no build e não é erro: "plugins que aplicam Kotlin Gradle Plugin: file_picker" (migração futura do Flutter; hoje só avisa).

Arquivos do projeto (pasta lib/) - 6 arquivos

O código está dividido com part / part of: só o main.dart tem os import; os outros começam com part of 'main.dart'; e enxergam tudo (inclusive nomes que começam com _). Isso evita renomear funções. Para pedir mudanças, anexar os 6 arquivos + este documento.

Arquivo
O que tem
main.dart
imports, parts, main(), avisos entre abas (orcamentoMudou, dadosRestaurados, toqueNotificacao), abaInicial, tema (_tema), MeuApp, TelaRaiz (abas de baixo)
orcamento.dart
modelos Lancamento e Fixa, auxiliares (_semAcento, valores, datas), contas a pagar (ContaFixa, _contasDasFixas), datas da fatura do cartão, Backup e menu "Backup e ajustes", TelaPrincipal (Orçamento)
agenda.dart
datas auxiliares, Compromisso, Notificacoes, TelaAgenda (calendário, assistente, formulário)
notas.dart
ItemLista, Nota, funções de lembrete de nota, TelaNotas, EditorNota
assistente.dart
assistente de texto do Orçamento ("almoço 35 cartão ontem"): _interpretar, _lancarNatural e a tela do assistente, como extension _AssistenteOrcamento on _TelaPrincipalState (a classe do Orçamento não pode ficar em 2 arquivos)
comprovante.dart
anexar/ver/trocar/remover comprovante; widget ComprovanteBotao

Visual

• Tema verde claro: cor principal #22C55E, fundo #F8F9F8, cards brancos arredondados com sombra leve, botão + verde flutuante, barra de baixo limpa (NavigationBar com 3 abas: Orçamento, Agenda, Notas). Tema escuro adaptado ao mesmo estilo (botão de lua na barra de cima).
• Card do saldo no Orçamento: gradiente verde clarinho, compacto, número grande (30) e linha com Entradas / Gastos / A pagar.
• Botões Entrada, Gasto e Parcelado pequenos, lado a lado (Wrap).
• Agenda: abre mostrando só a semana; puxar a faixa para baixo (ou tocar na barrinha) abre o mês inteiro; no mês, deslizar para cima (ou seta ⌃) volta para a semana.
• O app abre no modo Aplicativo do Orçamento (int modo = 1;); o seletor Assistente/Aplicativo continua na tela.

Aba ORÇAMENTO

Categorias: Mercado, Alimentação, Combustível, Manutenção, Transporte, Saúde, Lazer, Compras, Casa, Educação, Viagem, Outros, Salário. Formas de pagamento: dinheiro, cartão, sodexo, pix. Tipos: entrada e gasto.

Modo Assistente (chat)

• Escreve como fala e ele lança: almoço 35 #viagem ontem cartão. Entende valor (aceita 35,50 e 35.50), #categoria, hoje/ontem/anteontem, data 15/03 ou 15/03/2026, cartão/sodexo/pix/dinheiro, recebi/entrada/salário.
• paguei aluguel 1200 dá baixa na despesa fixa "Aluguel" a pagar do mês (sem duplicar).
• Mostra o bloco de saldo do mês e os avisos de limite.

Modo Aplicativo (abas: Lançamentos, Resumos, Comparar, Fixas, Parcelados)

• Setas < > para mudar o mês; botão + flutuante abre o formulário de lançamento.
• Lançamentos: busca, filtro Todos/Entradas/Gastos, editar (tocar), excluir (lixeira, com "Desfazer"). Despesa a pagar mostra o botão Pagar.
• Resumos: gastos por categoria (barras), por forma de pagamento, botão Limites, avisos.
• Comparar: mês atual x mês anterior.
• Fixas: cadastro de despesas e entradas que se repetem todo mês.
• Parcelados: ver abaixo.

Despesas fixas e entradas fixas

• Cadastro: tipo, descrição, valor, categoria, pagamento, dia do mês, por quantos meses (vazio = sem fim), primeiro mês.
• "Valor fixo todo mês": ligado = sempre o mesmo valor; desligado = nasce com o último valor, marcado "⚠️ confirmar valor" (o valor confirmado vira a base do mês seguinte).
• Pausar ("Ativa" desligada) sem apagar. Excluir pede confirmação e mantém os lançamentos já feitos.
• Despesa fixa: o lançamento do mês nasce "a pagar" (🔁) e só desconta do saldo ao tocar em Pagar (se o valor varia, pergunta quanto foi pago).
• Depois de paga: aparece ✅ PAGO e o botão Desfazer pagamento (pede confirmação; volta para "a pagar" e restaura o valor estimado, se era variável).
• Entrada fixa: entra no saldo no dia marcado (criada quando o app é aberto).
• Aviso opcional no celular (só despesas): chave "🔔 Avisar no celular", escolher "no dia", 1, 2, 3 dias ou 1 semana antes, e o horário (padrão 09:00). Só avisa enquanto a conta não foi paga; cobre os próximos 6 meses; tocar no aviso abre o Orçamento.
• Lançamentos fixos são criados quando o app é aberto (do primeiro mês até o mês atual).

Compra parcelada no cartão

• Botão Parcelado (ou "Compra parcelada no cartão"): descrição, valor total, nº de parcelas (2 a 60), categoria, data da compra, dia em que a fatura fecha e dia em que vence (ficam salvos como padrão: 25 e 5).
• Regra: comprou depois do fechamento -> entra na fatura do mês seguinte; se o vencimento é depois do fechamento, vence no mesmo mês da fatura, senão no mês seguinte. Ex.: fecha 25, vence 5, compra em 05/12 -> 1ª parcela vence em 05/01.
• Cada parcela vira um lançamento de gasto "a pagar" no mês do vencimento, nome tipo Notebook (2/10), 💳, "parcela 2 de 10". Não desconta do saldo até pagar (a última parcela ajusta os centavos).
• Excluir uma parcela pergunta: só esta, todas ou cancelar.
• Aba Parcelados: total das parcelas do mês (pago / a pagar), parcelas do mês com valor, número da parcela, vencimento e botão Pagar/✅ PAGO, e a lista de todas as compras parceladas (valor da parcela, quantas pagas, quanto falta, próxima, barra de progresso).
• As parcelas também aparecem como contas no calendário da Agenda.

Comprovante de pagamento

• Ao pagar uma despesa fixa/parcela, o aviso de baixo tem "Anexar comprovante" (8 s). Na despesa paga há o botão Anexar comprovante / Ver comprovante (foto, print ou PDF).
• Ao ver: imagem na tela, botões Abrir, Trocar, Remover. PDF abre com open_filex.
• Os arquivos ficam na pasta do app (comprovantes/), o nome fica no campo comprovante do lançamento. Desfazer pagamento apaga o comprovante.
• O backup NÃO leva os arquivos dos comprovantes, só o nome.

Limites por categoria

• Resumos > Limites: valor mensal por categoria. Aviso em 80% e acima de 100% (barra laranja e depois vermelha).

Lembrete de vencimento

• Ao abrir o app, se há despesa a pagar que vence hoje ou está atrasada, aparece uma janela com a lista e o botão "Ver e pagar". Também aparece no topo do Assistente e em Resumos.

Importar CSV (ícone de arquivo na barra de cima)

• Formato descricao,valor,tipo,categoria,data (, ou ;, com ou sem cabeçalho) ou linhas em forma de frase (almoço 35 cartão). Não duplica ao importar de novo.
• Atenção: esse ícone lê QUALQUER arquivo como CSV. Se um backup (.json) for aberto por ele, cria lançamentos lixo (ex.: "fixa_prox_nid": , de R$ 3,00). Backup deve ser restaurado pelo ícone da nuvem. (Ideia pendente: fazer o importador recusar arquivos de backup.)

Aba AGENDA

• Calendário: faixa da semana (padrão) ou mês inteiro. Cores dos dias: laranja = compromisso; vermelho = conta a pagar; verde = conta paga; selecionado = verde forte; hoje = com borda. Legenda no mês.
• Abaixo: compromissos e contas do dia selecionado, "Próximos compromissos" e "Próximas contas a pagar". Botão + verde (e "Agendar") abre o formulário no dia selecionado; tocar de novo no dia selecionado também abre.
• Formulário: título, detalhes, data, hora (ou dia todo), "É um lembrete", e avisos (na hora, 5/15/30 min, 1/2 h, 1/2 dias, 1 semana).
• Assistente de agendamento (caixa embaixo):
  ◦ Marcar reunião dia 25/12 às 11h, me lembre um dia antes e uma hora antes -> cria o compromisso com avisos 1 dia antes, 1 h antes e na hora.
  ◦ Sem pedir lembrete, os avisos padrão são 1 dia antes + 1 hora antes + na hora.
  ◦ Entende: dd/mm, dd/mm/aaaa, dia 25, 25 de dezembro, hoje, amanhã, depois de amanhã, dias da semana (sexta, próxima segunda), daqui a 3 dias; horas 11h, 11:30, às 3 da tarde, meio-dia; lembretes um dia antes, 30 min antes, meia hora antes, sem lembrete.
  ◦ Lembrete: me lembre de ligar pro meu chefe amanhã às 15h -> cria um lembrete (⏰) que avisa só na hora.
  ◦ Perguntas: o que tenho amanhã?, minha agenda, compromissos 25/12.
  ◦ Remarcar: remarcar reunião para dia 28 às 15h (mantém a hora se só mudar o dia). Cancelar: cancelar reunião (com "Desfazer"). Se houver mais de um parecido, pede a data.
• Notificações (com o app fechado): botão Adiar 10 min nas notificações; tocar abre a Agenda no dia certo; sino 🔔 na barra faz uma notificação de teste em ~10 s.
• Resumo da manhã (ícone de sol): todo dia no horário escolhido (padrão 07:00), nos próximos 14 dias, só nos dias que têm algo (compromissos + contas que vencem).

Aba NOTAS

• Anotações (texto) e listas (itens para marcar). Busca, filtro Todas/Anotações/Listas, fixar no topo, excluir com "Desfazer". Nota vazia é descartada ao sair.
• Lembrete dentro da nota/lista (ícone de alarme no editor): data e hora; notificação "📝 título"; tocar abre a nota.

Backup e ajustes (ícone de nuvem nas barras de cima)

• Salvar backup em arquivo (backup_organizador_AAAAMMDD.json), copiar como texto, restaurar de arquivo, restaurar colando o texto. Restaurar substitui tudo (pede confirmação). Se não conseguir salvar o arquivo, copia como texto.
• Tela inicial do app: escolher qual aba abre primeiro (Orçamento, Agenda ou Notas). Fica salvo e vai no backup.

Regras importantes (como os números são calculados)

• Saldo, Entradas, Gastos, Resumos, Limites e Comparar só contam o que está pago/recebido. Despesa a pagar (fixa ou parcela) aparece só em "A pagar".
• Lançamentos antigos, de antes do recurso de "pago", contam como pagos.
• Valores aparecem como R$ 1.234,56.
• Dados ficam só no celular. Sem backup feito, desinstalar o app ou trocar de aparelho perde tudo.

Dependências (pubspec.yaml)

name: orcamento_app
description: "Meu app de orçamento, agenda e notas"
publish_to: 'none'
version: 1.0.0+1

environment:
  sdk: '>=3.3.0 <4.0.0'

dependencies:
  flutter:
    sdk: flutter
  cupertino_icons: ^1.0.8
  shared_preferences: ^2.5.3
  file_picker: ^10.3.0
  flutter_local_notifications: ^22.3.3
  timezone: ^0.11.0
  path_provider: ^2.1.5
  open_filex: ^4.7.0

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_lints: ^5.0.0

flutter:
  uses-material-design: true
• flutter_local_notifications ^22.x exige Flutter 3.38+ (o workflow usa 3.50.1) e usa parâmetros nomeados (initialize(settings: ...), zonedSchedule(id: ..., ...)). Não trocar para a versão 23+ sem rever o código.

Configuração do Android para as notificações (já feita pelo usuário)

Passos em PASSOS_ANDROID.md: compileSdk 36, multiDex, coreLibraryDesugaring (+ desugar_jdk_libs:2.1.4) em android/app/build.gradle(.kts), permissões RECEIVE_BOOT_COMPLETED, USE_EXACT_ALARM, SCHEDULE_EXACT_ALARM (maxSdk 32) e os 2 receiver do plugin no AndroidManifest.xml.

• Em Xiaomi/Samsung/Huawei é preciso liberar o app da economia de bateria, senão o Android pode atrasar os avisos.
• Os horários são agendados em UTC (tz.TZDateTime.from(horário, tz.UTC)) para não precisar descobrir o fuso do aparelho.

Dados salvos no celular (shared_preferences)

• lancamentos: descricao, valor, tipo, categoria, pagamento, data, pendente, fixaId, pago, valorPrevisto, parcelaNum, parcelaTotal, compraId, comprovante.
• fixas: tipo, descricao, valor, categoria, pagamento, dia, valorFixo, ativa, inicio, meses, gerados, nid, avisar, avisoDias, avisoHora.
• limites: categoria -> valor mensal. noturno: tema escuro.
• agenda: compromissos (id, nid, titulo, detalhes, inicio, temHora, lembretes, ehLembrete). agenda_prox_id.
• notas: notas e listas (id, titulo, texto, ehLista, itens, fixada, atualizada, lembrete).
• fixa_prox_nid, cartao_fecha, cartao_vence, aba_inicial, resumo_ativo, resumo_hora, ultimo_backup.
• O backup (Backup em orcamento.dart) inclui: lancamentos, fixas, limites, agenda, notas, noturno, agenda_prox_id, fixa_prox_nid, cartao_fecha, cartao_vence, aba_inicial. Não inclui resumo_* nem os arquivos de comprovantes.

Detalhes técnicos úteis (para o Claude)

• Nomes com _ são privados por biblioteca (todos os 6 arquivos formam uma só, por causa do part). Não criar import nos arquivos part of.
• Evitar APIs depreciadas: withOpacity (usar Color(0x..)), MaterialStateProperty (usar WidgetStateProperty), Radio com groupValue.
• IDs de notificação: compromissos nid*10 + i; despesas fixas 1100000000 + nid*1000 + mês*10 + i; notas 1500000000 + id % 1e8; resumo da manhã 1800000000 + dia; adiar 1900000000 + ...; teste 999999999.
• Destino ao tocar na notificação (payload): c:AAAA-MM-DD (Agenda), f (Orçamento), n:<id da nota> (Notas). ValueNotifier toqueNotificacao avisa as telas.
• orcamentoMudou avisa a Agenda quando o Orçamento salva (para atualizar as contas no calendário); dadosRestaurados faz todas as telas recarregarem depois de restaurar um backup.
• Tela Orçamento: _TelaPrincipalState (muito grande). O assistente fica em assistente.dart como extension, com // ignore_for_file: invalid_use_of_protected_member.

Histórico do que foi feito

1. App base com lançamentos, categorias, filtro por mês e importar CSV.
2. Erro de build do Actions (file_picker x compileSdk): corrigido com file_picker ^10.3.0.
3. Revisão de bugs (35.50 virava 3550, data virava valor, "anteontem", CSV, chat sem rolar, excluir sem desfazer, tema escuro).
4. Despesas fixas, limites com alerta, pix.
5. Botão Pagar, saldo no Assistente, entradas fixas, lembrete de vencimento.
6. Virou app 3 em 1: abas Orçamento / Agenda / Notas; assistente de agendamento; notificações locais com app fechado; build rodou.
7. Backup/restauração; contas fixas no calendário; aviso opcional nas fixas; ✅ PAGO + desfazer pagamento.
8. Assistente: remarcar/cancelar, lembrete por frase, botão Adiar 10 min, resumo da manhã, lembrete em nota/lista.
9. Compra parcelada no cartão (e aba Parcelados).
10. Divisão do main.dart em arquivos (com part).
11. Novo visual verde; agenda com semana/mês; botões e card do saldo menores; botão + flutuante sem faixa cinza.
12. Comprovante de pagamento (+ widget ComprovanteBotao) e escolha da tela inicial.

Pendências e pontos de atenção

• Nada foi compilado pelo Claude. O código é conferido por leitura (parênteses, trechos que encaixam), mas pode haver erro de build. Se der erro, colar o log do Actions no chat.
• Confirmar no celular: botão "Adiar 10 min" com o app fechado (pode precisar abrir o app, dependendo do Android); abrir PDF de comprovante (depende da configuração do Android); resumo da manhã; aviso das despesas fixas; notificações depois de reiniciar o celular.
• Importador de CSV aceita arquivo de backup e cria lançamentos lixo (ver acima). Ideia: recusar .json de backup.
• Backup não leva os comprovantes (arquivos). Trocar de celular perde as imagens.
• Recorrência de compromissos (ex.: "academia toda terça") ainda não existe.
• Ideias ainda não feitas: sincronizar na nuvem (ex.: Supabase), senha/biometria para abrir o app, widget na tela inicial do celular, saudação "Olá!" e ícones coloridos por categoria (como no modelo de referência).
• Despesas/entradas fixas só são criadas quando o app é aberto.
• Se o usuário editar algum arquivo à mão no GitHub, pedir os arquivos atuais antes de mexer, porque podem estar diferentes das últimas versões enviadas.
