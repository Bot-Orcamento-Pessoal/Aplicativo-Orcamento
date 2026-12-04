part of 'main.dart';

// O Dart não deixa uma classe ficar em dois arquivos, então o assistente do Orçamento
// entra na tela do Orçamento (_TelaPrincipalState) como "extension": mesmas variáveis, mesmas funções.
// ignore_for_file: invalid_use_of_protected_member

// =====================================================
//  ASSISTENTE DO ORÇAMENTO (texto natural: "almoço 35 cartão ontem")
// =====================================================

extension _AssistenteOrcamento on _TelaPrincipalState {
  // ---------- ASSISTENTE (texto natural) ----------

  // Transforma uma frase em lançamento. Devolve null se não achar o valor.
  Lancamento? _interpretar(String texto) {
    var t = texto.toLowerCase().trim();
    if (t.isEmpty) return null;
    final agora = DateTime.now();
    DateTime data = agora;

    // 1) categoria por #tag (ex: #viagem)
    String categoria = 'Outros';
    bool achouCategoria = false;
    final mTag = RegExp(r'#(\S+)').firstMatch(t);
    if (mTag != null) {
      final tag = _semAcento(mTag.group(1)!);
      for (final c in categorias) {
        if (_semAcento(c.toLowerCase()).startsWith(tag)) {
          categoria = c;
          achouCategoria = true;
          break;
        }
      }
      t = t.replaceFirst(mTag.group(0)!, ' ');
    }

    // 2) data escrita (ex: 15/03 ou 15/03/2026)
    final mData = RegExp(r'(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?').firstMatch(t);
    if (mData != null) {
      final dia = int.parse(mData.group(1)!);
      final mes = int.parse(mData.group(2)!);
      var ano = agora.year;
      if (mData.group(3) != null) {
        ano = int.parse(mData.group(3)!);
        if (ano < 100) ano += 2000;
      }
      if (dia >= 1 && dia <= 31 && mes >= 1 && mes <= 12) {
        data = DateTime(ano, mes, dia, agora.hour, agora.minute, agora.second);
        t = t.replaceFirst(mData.group(0)!, ' ');
      }
    }

    // 3) hoje / ontem / anteontem
    if (t.contains('anteontem')) {
      data = agora.subtract(const Duration(days: 2));
      t = t.replaceAll('anteontem', ' ');
    } else if (t.contains('ontem')) {
      data = agora.subtract(const Duration(days: 1));
      t = t.replaceAll('ontem', ' ');
    }
    t = t.replaceAll('hoje', ' ');

    final ts = _semAcento(t);
    final palavras = ts.split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toSet();

    // 4) tipo e forma de pagamento
    String tipo = 'gasto';
    if (palavras.contains('entrada') || palavras.contains('recebi') || palavras.contains('salario') || palavras.contains('receita')) {
      tipo = 'entrada';
    }
    String pagamento = 'dinheiro';
    if (palavras.contains('cartao') || palavras.contains('credito') || palavras.contains('debito')) pagamento = 'cartão';
    if (palavras.contains('sodexo')) pagamento = 'sodexo';
    if (palavras.contains('pix')) pagamento = 'pix';

    // 5) categoria por palavra-chave
    if (!achouCategoria) {
      for (final e in mapaPalavras.entries) {
        if (palavras.contains(e.key)) {
          categoria = e.value;
          achouCategoria = true;
          break;
        }
      }
    }
    if (tipo == 'entrada' && !achouCategoria) categoria = 'Salário';

    // 6) valor (o último número da frase)
    final regNum = RegExp(r'\d+(?:[.,]\d+)*');
    final nums = regNum.allMatches(t).toList();
    if (nums.isEmpty) return null;
    final valor = _lerValor(nums.last.group(0)!);
    if (valor == null || valor <= 0) return null;

    // 7) descrição = o que sobrou
    const ignorar = <String>{
      'entrada', 'recebi', 'receita', 'gasto', 'gastei', 'paguei', 'saida', 'saída',
      'cartão', 'cartao', 'crédito', 'credito', 'débito', 'debito', 'sodexo', 'dinheiro',
      'pix', 'reais', 'real', 'r\$',
    };
    var desc = t
        .replaceAll(regNum, ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && !ignorar.contains(w))
        .join(' ')
        .trim();
    if (desc.isEmpty) desc = 'Lançamento';
    desc = desc[0].toUpperCase() + desc.substring(1);

    return Lancamento(
      descricao: desc,
      valor: valor,
      tipo: tipo,
      categoria: categoria,
      pagamento: pagamento,
      data: data.toIso8601String(),
    );
  }

  // Se o que você digitou é uma despesa fixa que ainda está "a pagar", dá baixa nela
  // (assim não lança em duplicidade). Ex: "paguei aluguel 1200"
  Lancamento? _fixaAPagarCom(Lancamento l) {
    if (l.tipo != 'gasto' || l.descricao == 'Lançamento') return null;
    final d = DateTime.tryParse(l.data) ?? DateTime.now();
    final alvo = _semAcento(l.descricao.toLowerCase());
    for (final e in todos) {
      if (e.pago || e.tipo != 'gasto') continue;
      final ed = DateTime.tryParse(e.data) ?? DateTime.now();
      if (ed.year != d.year || ed.month != d.month) continue;
      final nome = _semAcento(e.descricao.toLowerCase());
      if (nome.contains(alvo) || alvo.contains(nome)) return e;
    }
    return null;
  }

  void _rolarChat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (chatCtrl.hasClients) {
        chatCtrl.animateTo(
          chatCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _lancarNatural(String texto) {
    if (texto.trim().isEmpty) return;
    final l = _interpretar(texto);
    final existente = l != null ? _fixaAPagarCom(l) : null;
    setState(() {
      conversa.add('🧑 $texto');
      if (l == null) {
        conversa.add('🤖 Não achei o valor. Tenta: almoço 35');
      } else if (existente != null) {
        if (existente.pendente) existente.valorPrevisto = existente.valor;
        existente.valor = l.valor;
        existente.pago = true;
        existente.pendente = false;
        final f = _fixaPorId(existente.fixaId);
        if (f != null && !f.valorFixo) f.valor = l.valor;
        conversa.add('🤖 Pago! ✅ (despesa fixa)\n💸 ${existente.descricao} - ${fmtV(l.valor)} - ${existente.categoria}');
        final aviso = _msgLimite(existente.categoria, DateTime.tryParse(existente.data) ?? DateTime.now());
        if (aviso != null) conversa.add('🤖 $aviso');
      } else {
        todos.add(l);
        final icone = l.tipo == 'entrada' ? '💰' : '💸';
        conversa.add('🤖 Salvo! ✅\n$icone ${l.descricao} - ${fmtV(l.valor)} - ${l.categoria} - ${l.pagamento} - ${fmtD(l.data)}');
        if (l.tipo == 'gasto') {
          final aviso = _msgLimite(l.categoria, DateTime.tryParse(l.data) ?? DateTime.now());
          if (aviso != null) conversa.add('🤖 $aviso');
        }
      }
    });
    if (l != null) _salvar();
    textoCtrl.clear();
    _rolarChat();
  }

  // ---------- TELA DO ASSISTENTE (modo Assistente) ----------

  List<Widget> _telaAssistente(BuildContext context, bool tecladoAberto, DateTime mesReal, List<String> alertasReal) {
    return [
            if (!tecladoAberto)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(16)),
                child: _blocoSaldo(mesReal, titulo: 'Saldo de ${nomeMes(mesReal)}', compacto: true),
              ),
            if (!tecladoAberto && alertasReal.isNotEmpty) _cardAlertas(alertasReal),
            Expanded(
              child: ListView.builder(
                controller: chatCtrl,
                padding: const EdgeInsets.all(12),
                itemCount: conversa.length,
                itemBuilder: (_, i) {
                  final msg = conversa[i];
                  final souEu = msg.startsWith('🧑');
                  return Align(
                    alignment: souEu ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: souEu ? const Color(0xFF22C55E) : Colors.white, borderRadius: BorderRadius.circular(16), boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))]),
                      child: Text(msg, style: TextStyle(color: souEu ? Colors.white : Colors.black)),
                    ),
                  );
                },
              ),
            ),
            if (!tecladoAberto)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 6,
                  children: ['almoço 35 cartão', 'mercado 150 dinheiro', 'recebi salário 3000', 'uber 25 ontem cartão']
                      .map((s) => ActionChip(label: Text(s), onPressed: () => _lancarNatural(s)))
                      .toList(),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: textoCtrl,
                      decoration: const InputDecoration(hintText: 'Escreva como fala... Ex: almoço 35', border: OutlineInputBorder()),
                      onSubmitted: _lancarNatural,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(icon: const Icon(Icons.send), onPressed: () => _lancarNatural(textoCtrl.text)),
                ],
              ),
            ),
    ];
  }
}
