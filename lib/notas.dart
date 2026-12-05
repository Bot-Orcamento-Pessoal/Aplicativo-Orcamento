part of 'main.dart';

String _txtLembrete(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  return d == null ? '' : '⏰ ${_ddmm(d)} às ${_hhmm(d)}';
}

int _idLembreteNota(Nota n) => 1500000000 + ((int.tryParse(n.id) ?? 0) % 100000000);

Future<void> _agendarLembreteNota(Nota n) async {
  final id = _idLembreteNota(n);
  await Notificacoes.cancelarIds([id]);
  final q = n.lembrete == null ? null : DateTime.tryParse(n.lembrete!);
  if (q == null) return;
  final titulo = n.titulo.trim().isEmpty ? (n.ehLista ? 'Sua lista' : 'Sua anotação') : n.titulo.trim();
  String corpo;
  if (n.ehLista) {
    final falta = n.itens.where((i) => !i.feito && i.texto.trim().isNotEmpty).length;
    corpo = falta == 0 ? 'Lista concluída 🎉' : '$falta item(ns) para fazer';
  } else {
    final tx = n.texto.trim().replaceAll('\n', ' ');
    corpo = tx.isEmpty ? 'Lembrete da anotação' : (tx.length > 80 ? '${tx.substring(0, 80)}...' : tx);
  }
  await Notificacoes.agendar(id: id, titulo: '📝 $titulo', corpo: corpo, quando: q, destino: 'n:${n.id}');
}

class ItemLista {
  String texto;
  bool feito;
  ItemLista({required this.texto, this.feito = false});

  Map<String, dynamic> toJson() => {'texto': texto, 'feito': feito};
  factory ItemLista.fromJson(Map<String, dynamic> j) => ItemLista(texto: (j['texto'] ?? '').toString(), feito: j['feito'] == true);
}

class Nota {
  String id;
  String titulo;
  String texto;
  bool ehLista;
  List<ItemLista> itens;
  bool fixada;
  String? lembrete; // data e hora do lembrete (opcional)
  String atualizada;

  Nota({
    required this.id,
    this.titulo = '',
    this.texto = '',
    this.ehLista = false,
    List<ItemLista>? itens,
    this.fixada = false,
    this.lembrete,
    String? atualizada,
  })  : itens = itens ?? [],
        atualizada = atualizada ?? DateTime.now().toIso8601String();

  bool get vazia => titulo.trim().isEmpty && texto.trim().isEmpty && itens.every((i) => i.texto.trim().isEmpty);

  Map<String, dynamic> toJson() => {
        'id': id,
        'titulo': titulo,
        'texto': texto,
        'ehLista': ehLista,
        'itens': itens.map((e) => e.toJson()).toList(),
        'fixada': fixada,
        'lembrete': lembrete,
        'atualizada': atualizada,
      };

  factory Nota.fromJson(Map<String, dynamic> j) => Nota(
        id: (j['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
        titulo: (j['titulo'] ?? '').toString(),
        texto: (j['texto'] ?? '').toString(),
        ehLista: j['ehLista'] == true,
        itens: (j['itens'] is List) ? (j['itens'] as List).map((e) => ItemLista.fromJson(Map<String, dynamic>.from(e))).toList() : <ItemLista>[],
        fixada: j['fixada'] == true,
        lembrete: j['lembrete']?.toString(),
        atualizada: (j['atualizada'] ?? DateTime.now().toIso8601String()).toString(),
      );
}

// =====================================================
//  ABA NOTAS (anotações e listas)
// =====================================================

class TelaNotas extends StatefulWidget {
  final Function(bool) onTema;
  final bool noturno;
  const TelaNotas({super.key, required this.onTema, required this.noturno});
  @override
  State<TelaNotas> createState() => _TelaNotasState();
}

class _TelaNotasState extends State<TelaNotas> {
  List<Nota> notas = [];
  String busca = '';
  String filtro = 'todas'; // todas, notas, listas
  Timer? _deb;

  @override
  void initState() {
    super.initState();
    dadosRestaurados.addListener(_carregar);
    _carregar();
  }

  @override
  void dispose() {
    dadosRestaurados.removeListener(_carregar);
    toqueNotificacao.removeListener(_aoToqueNotas);
    if (_deb?.isActive ?? false) {
      _deb!.cancel();
      _salvar();
    }
    super.dispose();
  }

  Future<void> _carregar() async {
    toqueNotificacao.removeListener(_aoToqueNotas);
    toqueNotificacao.addListener(_aoToqueNotas);
    final p = await SharedPreferences.getInstance();
    notas = <Nota>[];
    try {
      final s = p.getString('notas');
      if (s != null) {
        notas = (jsonDecode(s) as List).map((e) => Nota.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (_) {}
    if (mounted) setState(() {});
    for (final n in notas) {
      if (n.lembrete != null) await _agendarLembreteNota(n);
    }
  }

  // tocar na notificação de uma nota abre a nota
  void _aoToqueNotas() {
    final d = toqueNotificacao.value.split('#').first;
    if (!d.startsWith('n:')) return;
    final id = d.substring(2);
    for (final n in notas) {
      if (n.id == id) {
        _abrir(n);
        return;
      }
    }
  }

  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('notas', jsonEncode(notas.map((e) => e.toJson()).toList()));
  }

  void _agendarSalvar() {
    _deb?.cancel();
    _deb = Timer(const Duration(milliseconds: 500), _salvar);
  }

  List<Nota> get visiveis {
    final l = notas.where((n) {
      if (filtro == 'notas' && n.ehLista) return false;
      if (filtro == 'listas' && !n.ehLista) return false;
      if (busca.isNotEmpty) {
        final b = busca.toLowerCase();
        return n.titulo.toLowerCase().contains(b) || n.texto.toLowerCase().contains(b) || n.itens.any((i) => i.texto.toLowerCase().contains(b));
      }
      return true;
    }).toList();
    l.sort((a, b) {
      if (a.fixada != b.fixada) return a.fixada ? -1 : 1;
      return b.atualizada.compareTo(a.atualizada);
    });
    return l;
  }

  Future<void> _abrir(Nota n) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => EditorNota(
        nota: n,
        onMudou: () {
          n.atualizada = DateTime.now().toIso8601String();
          _agendarSalvar();
        },
      ),
    ));
    if (!mounted) return;
    n.itens.removeWhere((i) => i.texto.trim().isEmpty);
    setState(() {
      if (n.vazia) {
        notas.remove(n);
        n.lembrete = null;
      }
      _agendarLembreteNota(n);
    });
    _salvar();
  }

  Future<void> _nova(bool lista) async {
    final n = Nota(id: DateTime.now().millisecondsSinceEpoch.toString(), ehLista: lista);
    setState(() => notas.add(n));
    await _abrir(n);
  }

  void _escolherTipo() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.sticky_note_2_outlined),
              title: const Text('Nova anotação'),
              subtitle: const Text('Texto livre'),
              onTap: () {
                Navigator.pop(ctx);
                _nova(false);
              },
            ),
            ListTile(
              leading: const Icon(Icons.checklist),
              title: const Text('Nova lista'),
              subtitle: const Text('Itens para marcar (compras, tarefas...)'),
              onTap: () {
                Navigator.pop(ctx);
                _nova(true);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _excluir(Nota n) {
    final i = notas.indexOf(n);
    if (i < 0) return;
    setState(() => notas.removeAt(i));
    Notificacoes.cancelarIds([_idLembreteNota(n)]);
    _salvar();
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('"${n.titulo.trim().isEmpty ? (n.ehLista ? 'Lista' : 'Anotação') : n.titulo.trim()}" excluída'),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () {
          setState(() => notas.insert(i > notas.length ? notas.length : i, n));
          _agendarLembreteNota(n);
          _salvar();
        },
      ),
    ));
  }

  Widget _cartao(Nota n) {
    final cs = Theme.of(context).colorScheme;
    final feitos = n.itens.where((i) => i.feito).length;
    final nome = n.titulo.trim().isEmpty ? (n.ehLista ? 'Lista sem título' : 'Sem título') : n.titulo.trim();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _abrir(n),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 6, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(n.ehLista ? Icons.checklist : Icons.sticky_note_2_outlined, size: 20, color: cs.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(nome, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                  IconButton(
                    icon: Icon(n.fixada ? Icons.push_pin : Icons.push_pin_outlined, size: 20),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Fixar no topo',
                    onPressed: () {
                      setState(() => n.fixada = !n.fixada);
                      _salvar();
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _excluir(n),
                  ),
                ],
              ),
              if (n.lembrete != null) Text(_txtLembrete(n.lembrete), style: TextStyle(fontSize: 12, color: cs.primary)),
              if (!n.ehLista && n.texto.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(n.texto.trim(), maxLines: 4, overflow: TextOverflow.ellipsis),
                ),
              if (n.ehLista) ...[
                ...n.itens.take(5).map((i) => InkWell(
                      onTap: () {
                        setState(() => i.feito = !i.feito);
                        _salvar();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Icon(i.feito ? Icons.check_box : Icons.check_box_outline_blank, size: 20, color: i.feito ? cs.primary : null),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                i.texto,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(decoration: i.feito ? TextDecoration.lineThrough : null, color: i.feito ? Colors.grey : null),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )),
                if (n.itens.length > 5) Text('+ ${n.itens.length - 5} item(ns)', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                if (n.itens.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('$feitos de ${n.itens.length} concluídos', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tecladoAberto = MediaQuery.of(context).viewInsets.bottom > 0;
    final lista = visiveis;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notas'),
        actions: [
          IconButton(icon: const Icon(Icons.backup), tooltip: 'Backup', onPressed: () => abrirBackup(context)),
          IconButton(
            icon: Icon(widget.noturno ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => widget.onTema(!widget.noturno),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar...', border: OutlineInputBorder()),
              onChanged: (v) => setState(() => busca = v),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FilterChip(label: const Text('Todas'), selected: filtro == 'todas', onSelected: (_) => setState(() => filtro = 'todas')),
              const SizedBox(width: 6),
              FilterChip(label: const Text('Anotações'), selected: filtro == 'notas', onSelected: (_) => setState(() => filtro = 'notas')),
              const SizedBox(width: 6),
              FilterChip(label: const Text('Listas'), selected: filtro == 'listas', onSelected: (_) => setState(() => filtro = 'listas')),
            ],
          ),
          Expanded(
            child: lista.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        notas.isEmpty ? 'Nada por aqui ainda.\nToque no "+" para criar uma anotação ou uma lista.' : 'Nada encontrado.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 90),
                    itemCount: lista.length,
                    itemBuilder: (_, i) => _cartao(lista[i]),
                  ),
          ),
        ],
      ),
      floatingActionButton: tecladoAberto ? null : FloatingActionButton(onPressed: _escolherTipo, child: const Icon(Icons.add)),
    );
  }
}

// =====================================================
//  EDITOR DE ANOTAÇÃO / LISTA
// =====================================================

class EditorNota extends StatefulWidget {
  final Nota nota;
  final VoidCallback onMudou;
  const EditorNota({super.key, required this.nota, required this.onMudou});
  @override
  State<EditorNota> createState() => _EditorNotaState();
}

class _EditorNotaState extends State<EditorNota> {
  late final TextEditingController tituloCtrl;
  late final TextEditingController textoCtrl;
  final novoCtrl = TextEditingController();
  final novoFoco = FocusNode();
  final Map<ItemLista, TextEditingController> ctrls = {};

  @override
  void initState() {
    super.initState();
    tituloCtrl = TextEditingController(text: widget.nota.titulo);
    textoCtrl = TextEditingController(text: widget.nota.texto);
  }

  @override
  void dispose() {
    tituloCtrl.dispose();
    textoCtrl.dispose();
    novoCtrl.dispose();
    novoFoco.dispose();
    for (final c in ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _ctrlDe(ItemLista i) => ctrls.putIfAbsent(i, () => TextEditingController(text: i.texto));

  Future<void> _escolherLembrete() async {
    final n = widget.nota;
    final atual = n.lembrete == null ? null : DateTime.tryParse(n.lembrete!);
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final dia = await showDatePicker(
      context: context,
      initialDate: (atual != null && !atual.isBefore(hoje)) ? atual : hoje,
      firstDate: hoje,
      lastDate: DateTime(2040),
    );
    if (dia == null || !mounted) return;
    final hora = await showTimePicker(context: context, initialTime: TimeOfDay(hour: atual?.hour ?? 9, minute: atual?.minute ?? 0));
    if (hora == null || !mounted) return;
    setState(() => n.lembrete = DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute).toIso8601String());
    widget.onMudou();
    await Notificacoes.pedirPermissao();
    await _agendarLembreteNota(n);
  }

  void _tirarLembrete() {
    setState(() => widget.nota.lembrete = null);
    widget.onMudou();
    _agendarLembreteNota(widget.nota);
  }

  void _addItem(String v) {
    final t = v.trim();
    if (t.isEmpty) return;
    setState(() => widget.nota.itens.add(ItemLista(texto: t)));
    novoCtrl.clear();
    widget.onMudou();
  }

  void _removerItem(ItemLista i) {
    setState(() => widget.nota.itens.remove(i));
    ctrls.remove(i)?.dispose();
    widget.onMudou();
  }

  void _limparConcluidos() {
    final feitos = widget.nota.itens.where((i) => i.feito).toList();
    if (feitos.isEmpty) return;
    setState(() {
      for (final i in feitos) {
        widget.nota.itens.remove(i);
        ctrls.remove(i)?.dispose();
      }
    });
    widget.onMudou();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.nota;
    final vazia = n.vazia;
    final Widget chipLembrete = widget.nota.lembrete == null
        ? const SizedBox.shrink()
        : Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              avatar: const Icon(Icons.alarm, size: 18),
              label: Text(_txtLembrete(widget.nota.lembrete).replaceFirst('⏰ ', '')),
              onPressed: _escolherLembrete,
              onDeleted: _tirarLembrete,
            ),
          );

    final campoTitulo = TextField(
      controller: tituloCtrl,
      autofocus: vazia,
      textCapitalization: TextCapitalization.sentences,
      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      decoration: const InputDecoration(hintText: 'Título', border: InputBorder.none),
      onChanged: (v) {
        n.titulo = v;
        widget.onMudou();
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(n.ehLista ? 'Lista' : 'Anotação'),
        actions: [
          IconButton(icon: Icon(n.lembrete == null ? Icons.alarm_add : Icons.alarm_on), tooltip: 'Lembrete', onPressed: _escolherLembrete),
          if (n.ehLista) IconButton(icon: const Icon(Icons.cleaning_services), tooltip: 'Limpar concluídos', onPressed: _limparConcluidos),
        ],
      ),
      body: n.ehLista
          ? ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                campoTitulo,
                chipLembrete,
                ...n.itens.map((i) => Row(
                      key: ObjectKey(i),
                      children: [
                        Checkbox(
                          value: i.feito,
                          onChanged: (v) {
                            setState(() => i.feito = v ?? false);
                            widget.onMudou();
                          },
                        ),
                        Expanded(
                          child: TextField(
                            controller: _ctrlDe(i),
                            style: TextStyle(decoration: i.feito ? TextDecoration.lineThrough : null, color: i.feito ? Colors.grey : null),
                            decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                            onChanged: (v) {
                              i.texto = v;
                              widget.onMudou();
                            },
                          ),
                        ),
                        IconButton(icon: const Icon(Icons.close, size: 20), onPressed: () => _removerItem(i)),
                      ],
                    )),
                Row(
                  children: [
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Icon(Icons.add)),
                    Expanded(
                      child: TextField(
                        controller: novoCtrl,
                        focusNode: novoFoco,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(hintText: 'Adicionar item', border: InputBorder.none),
                        textInputAction: TextInputAction.next,
                        onEditingComplete: () {
                          _addItem(novoCtrl.text);
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) novoFoco.requestFocus();
                          });
                        },
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.check),
                      tooltip: 'Adicionar',
                      onPressed: () => _addItem(novoCtrl.text),
                    ),
                  ],
                ),
              ],
            )
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                children: [
                  campoTitulo,
                  chipLembrete,
                  Expanded(
                    child: TextField(
                      controller: textoCtrl,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(hintText: 'Escreva aqui...', border: InputBorder.none),
                      onChanged: (v) {
                        n.texto = v;
                        widget.onMudou();
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}
