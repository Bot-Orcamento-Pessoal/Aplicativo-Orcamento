
// =====================================================
//  TELA INICIAL - 3 ABAS: ORÇAMENTO / AGENDA / NOTAS
// =====================================================

class TelaInicial extends StatefulWidget {
  final Function(bool) onTema;
  final bool noturno;
  const TelaInicial({super.key, required this.onTema, required this.noturno});
  @override
  State<TelaInicial> createState() => _TelaInicialState();
}

class _TelaInicialState extends State<TelaInicial> {
  int aba = 0;

  @override
  Widget build(BuildContext context) {
    final tecladoAberto = MediaQuery.of(context).viewInsets.bottom > 0;
    return Scaffold(
      // cada aba (que tem seu próprio Scaffold) cuida do teclado sozinha
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: aba,
        children: [
          TelaPrincipal(onTema: widget.onTema, noturno: widget.noturno), // ORÇAMENTO (seu código original)
          TelaAgenda(onTema: widget.onTema, noturno: widget.noturno),
          TelaNotas(onTema: widget.onTema, noturno: widget.noturno),
        ],
      ),
      bottomNavigationBar: tecladoAberto
          ? null
          : NavigationBar(
              selectedIndex: aba,
              onDestinationSelected: (i) => setState(() => aba = i),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet), label: 'Orçamento'),
                NavigationDestination(icon: Icon(Icons.calendar_month_outlined), selectedIcon: Icon(Icons.calendar_month), label: 'Agenda'),
                NavigationDestination(icon: Icon(Icons.sticky_note_2_outlined), selectedIcon: Icon(Icons.sticky_note_2), label: 'Notas'),
              ],
            ),
    );
  }
}

// =====================================================
//  AGENDA - MODELO
// =====================================================

String _dd(int n) => n.toString().padLeft(2, '0');
String _fmtHora(DateTime d) => '${_dd(d.hour)}:${_dd(d.minute)}';
String _fmtDataHora(DateTime d) => '${_dd(d.day)}/${_dd(d.month)}/${d.year} às ${_fmtHora(d)}';
String _plural(int n, String um, String varios) => '$n ${n == 1 ? um : varios}';
const List<String> _nomesDiaSemana = ['segunda-feira', 'terça-feira', 'quarta-feira', 'quinta-feira', 'sexta-feira', 'sábado', 'domingo'];

int _novoCodigo() => DateTime.now().microsecondsSinceEpoch % 100000000;

class Compromisso {
  int codigo; // usado para gerar os IDs das notificações
  String titulo;
  String inicio; // data e hora (ISO 8601)
  List<int> lembretes; // minutos antes (0 = na hora)
  String obs;

  Compromisso({
    required this.codigo,
    required this.titulo,
    required this.inicio,
    List<int>? lembretes,
    this.obs = '',
  }) : lembretes = lembretes ?? [0];

  DateTime get quando => DateTime.tryParse(inicio) ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'codigo': codigo,
        'titulo': titulo,
        'inicio': inicio,
        'lembretes': lembretes,
        'obs': obs,
      };

  factory Compromisso.fromJson(Map<String, dynamic> j) => Compromisso(
        codigo: int.tryParse((j['codigo'] ?? '').toString()) ?? _novoCodigo(),
        titulo: (j['titulo'] ?? '').toString(),
        inicio: (j['inicio'] ?? DateTime.now().toIso8601String()).toString(),
        lembretes: ((j['lembretes'] ?? [0]) as List).map((e) => int.tryParse(e.toString()) ?? 0).toList(),
        obs: (j['obs'] ?? '').toString(),
      );
}

// =====================================================
//  NOTIFICAÇÕES (lembretes agendados no celular)
// =====================================================

class Notificacoes {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool _pronto = false;
  static bool _pediuAlarmeExato = false;

  static const NotificationDetails _detalhes = NotificationDetails(
    android: AndroidNotificationDetails(
      'agenda',
      'Compromissos',
      channelDescription: 'Lembretes dos seus compromissos',
      importance: Importance.max,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
  );

  static Future<void> iniciar() async {
    try {
      tzdata.initializeTimeZones();
      const config = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(),
      );
      await _plugin.initialize(settings: config);
      _pronto = true;
    } catch (_) {
      _pronto = false;
    }
  }

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  // Pede permissão para notificar (Android 13+) e para alarmes exatos (Android 12+)
  static Future<void> pedirPermissoes() async {
    if (!_pronto) return;
    try {
      await _android?.requestNotificationsPermission();
      final exato = await _android?.canScheduleExactNotifications() ?? true;
      if (!exato && !_pediuAlarmeExato) {
        _pediuAlarmeExato = true;
        await _android?.requestExactAlarmsPermission();
      }
    } catch (_) {}
  }

  static String textoAntes(int m) {
    if (m % 10080 == 0) return _plural(m ~/ 10080, 'semana', 'semanas');
    if (m % 1440 == 0) return _plural(m ~/ 1440, 'dia', 'dias');
    if (m % 60 == 0) return _plural(m ~/ 60, 'hora', 'horas');
    return '$m min';
  }

  static String rotulo(int m) => m == 0 ? 'na hora' : '${textoAntes(m)} antes';

  // Agenda todos os lembretes de um compromisso. Devolve quantos foram agendados.
  static Future<int> agendar(Compromisso c) async {
    if (!_pronto) return 0;
    await cancelar(c);
    final agora = DateTime.now();
    final inicio = c.quando;
    var exato = true;
    try {
      exato = await _android?.canScheduleExactNotifications() ?? true;
    } catch (_) {}
    final modo = exato ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle;
    var n = 0;
    for (var i = 0; i < c.lembretes.length && i < 10; i++) {
      final m = c.lembretes[i];
      final quando = inicio.subtract(Duration(minutes: m));
      if (!quando.isAfter(agora)) continue; // esse lembrete já passou
      try {
        await _plugin.zonedSchedule(
          id: c.codigo * 10 + i,
          title: m == 0 ? '⏰ ${c.titulo}' : '🔔 ${c.titulo}',
          body: m == 0
              ? 'É agora! (${_fmtHora(inicio)})'
              : 'Em ${textoAntes(m)} • ${_dd(inicio.day)}/${_dd(inicio.month)} às ${_fmtHora(inicio)}',
          scheduledDate: tz.TZDateTime.from(quando, tz.local),
          notificationDetails: _detalhes,
          androidScheduleMode: modo,
        );
        n++;
      } catch (_) {}
    }
    return n;
  }

  static Future<void> cancelar(Compromisso c) async {
    if (!_pronto) return;
    for (var i = 0; i < 10; i++) {
      try {
        await _plugin.cancel(id: c.codigo * 10 + i);
      } catch (_) {}
    }
  }
}

// =====================================================
//  INTERPRETADOR DO ASSISTENTE DE AGENDA
//  Ex: "Marcar reunião dia 25/12 às 11h, me lembre um dia antes e uma hora antes"
// =====================================================

const List<String> _mesesNorm = ['janeiro', 'fevereiro', 'marco', 'abril', 'maio', 'junho', 'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro'];
const Map<String, int> _diasSemanaNorm = {'segunda': 1, 'terca': 2, 'quarta': 3, 'quinta': 4, 'sexta': 5, 'sabado': 6, 'domingo': 7};
const Map<String, int> _numerosNorm = {'um': 1, 'uma': 1, 'dois': 2, 'duas': 2, 'tres': 3, 'quatro': 4, 'cinco': 5, 'seis': 6, 'sete': 7};
const Set<String> _palavrasSoltas = {
  'a', 'as', 'e', 'de', 'do', 'da', 'dos', 'das', 'o', 'os', 'para', 'pra', 'no', 'na', 'em', 'um', 'uma', 'me',
  'dia', 'que', 'vem', 'proxima', 'proximo', 'essa', 'esta', 'este', 'compromisso', 'lembrete', 'antes',
};

class _Interpretacao {
  final Compromisso? compromisso;
  final String? erro;
  _Interpretacao.ok(this.compromisso) : erro = null;
  _Interpretacao.falha(this.erro) : compromisso = null;
}

_Interpretacao _interpretarAgenda(String texto, int codigo) {
  var orig = texto;
  var norm = _semAcento(texto.toLowerCase());
  if (norm.length != orig.length) orig = norm;

  // apaga um trecho já interpretado (troca por espaços, para não bagunçar as posições)
  void apagar(RegExpMatch m) {
    final branco = ' ' * (m.end - m.start);
    orig = orig.replaceRange(m.start, m.end, branco);
    norm = norm.replaceRange(m.start, m.end, branco);
  }

  // ---------- 1) LEMBRETES ("um dia antes", "2 horas antes", "meia hora antes"...) ----------
  final lembretes = <int>{0}; // sempre avisa na hora do compromisso
  for (final m in RegExp(r'\bmeia\s+hora\s+antes\b').allMatches(norm).toList()) {
    lembretes.add(30);
    apagar(m);
  }
  final reLemb = RegExp(r'\b(\d+|um|uma|dois|duas|tres|quatro|cinco|seis|sete)\s*(semanas?|dias?|horas?|hrs?|hs|h|minutos?|mins?)\s+antes\b');
  for (final m in reLemb.allMatches(norm).toList()) {
    final qtd = int.tryParse(m.group(1)!) ?? _numerosNorm[m.group(1)!] ?? 1;
    final u = m.group(2)!;
    final mult = u.startsWith('s') ? 10080 : (u.startsWith('d') ? 1440 : (u.startsWith('h') ? 60 : 1));
    if (qtd > 0 && qtd * mult <= 60 * 24 * 365) lembretes.add(qtd * mult);
    apagar(m);
  }
  for (final m in RegExp(r'\b(?:na\s+)?vespera\b').allMatches(norm).toList()) {
    lembretes.add(1440);
    apagar(m);
  }

  // ---------- 2) DATA ----------
  final agora = DateTime.now();
  final hoje = DateTime(agora.year, agora.month, agora.day);
  DateTime somaDias(int n) => DateTime(hoje.year, hoje.month, hoje.day + n);
  DateTime? data;
  RegExpMatch? m;

  // 25/12  25/12/2026  25-12
  m = RegExp(r'(?:\bdia\s+)?\b(\d{1,2})[/\-](\d{1,2})(?:[/\-](\d{2,4}))?\b').firstMatch(norm);
  if (m != null) {
    final d = int.parse(m.group(1)!);
    final mes = int.parse(m.group(2)!);
    int? ano = m.group(3) != null ? int.parse(m.group(3)!) : null;
    if (ano != null && ano < 100) ano += 2000;
    final c = DateTime(ano ?? hoje.year, mes, d);
    if (mes < 1 || mes > 12 || c.month != mes || c.day != d) {
      return _Interpretacao.falha('Essa data não existe. Confira o dia e o mês.');
    }
    data = (ano == null && c.isBefore(hoje)) ? DateTime(hoje.year + 1, mes, d) : c;
    apagar(m);
  }

  // 25 de dezembro  /  25 de dezembro de 2026
  if (data == null) {
    m = RegExp(r'(?:\bdia\s+)?\b(\d{1,2})\s+de\s+(' + _mesesNorm.join('|') + r')(?:\s+de\s+(\d{4}))?\b').firstMatch(norm);
    if (m != null) {
      final d = int.parse(m.group(1)!);
      final mes = _mesesNorm.indexOf(m.group(2)!) + 1;
      final ano = m.group(3) != null ? int.parse(m.group(3)!) : null;
      final c = DateTime(ano ?? hoje.year, mes, d);
      if (c.month != mes || c.day != d) {
        return _Interpretacao.falha('Essa data não existe. Confira o dia e o mês.');
      }
      data = (ano == null && c.isBefore(hoje)) ? DateTime(hoje.year + 1, mes, d) : c;
      apagar(m);
    }
  }

  // "dia 25" (próxima vez que o dia 25 chegar)
  if (data == null) {
    m = RegExp(r'\bdia\s+(\d{1,2})\b').firstMatch(norm);
    if (m != null) {
      final d = int.parse(m.group(1)!);
      var a = hoje.year;
      var ms = hoje.month;
      for (var k = 0; k < 14 && data == null; k++) {
        final c = DateTime(a, ms, d);
        if (c.month == ms && c.day == d && !c.isBefore(hoje)) data = c;
        ms++;
        if (ms > 12) {
          ms = 1;
          a++;
        }
      }
      if (data == null) return _Interpretacao.falha('Essa data não existe.');
      apagar(m);
    }
  }

  // depois de amanhã / amanhã / hoje
  if (data == null) {
    final padroes = <RegExp, int>{
      RegExp(r'\bdepois\s+de\s+amanha\b'): 2,
      RegExp(r'\bamanha\b'): 1,
      RegExp(r'\bhoje\b'): 0,
    };
    for (final e in padroes.entries) {
      final mm = e.key.firstMatch(norm);
      if (mm != null) {
        data = somaDias(e.value);
        apagar(mm);
        break;
      }
    }
  }

  // em 3 dias
  if (data == null) {
    m = RegExp(r'\b(?:em|daqui\s+a)\s+(\d+)\s+dias?\b').firstMatch(norm);
    if (m != null) {
      data = somaDias(int.parse(m.group(1)!));
      apagar(m);
    }
  }

  // segunda, terça, sexta-feira...
  if (data == null) {
    m = RegExp(r'\b(segunda|terca|quarta|quinta|sexta|sabado|domingo)(?:\s*-?\s*feira)?\b').firstMatch(norm);
    if (m != null) {
      final alvo = _diasSemanaNorm[m.group(1)!]!;
      var diff = (alvo - hoje.weekday) % 7;
      if (diff == 0) diff = 7;
      data = somaDias(diff);
      apagar(m);
    }
  }

  if (data == null) {
    return _Interpretacao.falha('Não entendi a data 🤔\nTente: reunião dia 25/12 às 11h');
  }

  // ---------- 3) HORÁRIO ----------
  int? hora;
  int minuto = 0;

  m = RegExp(r'(?:\bas\s+)?\b(\d{1,2}):(\d{2})\s*(?:horas?|hrs?|hs|h)?\b').firstMatch(norm);
  if (m != null) {
    hora = int.parse(m.group(1)!);
    minuto = int.parse(m.group(2)!);
    apagar(m);
  }
  if (hora == null) {
    m = RegExp(r'(?:\bas\s+)?\b(\d{1,2})\s*(?:horas?|hrs?|hs|h)\s*(\d{2})?\b').firstMatch(norm);
    if (m != null) {
      hora = int.parse(m.group(1)!);
      minuto = m.group(2) != null ? int.parse(m.group(2)!) : 0;
      apagar(m);
    }
  }
  if (hora == null) {
    m = RegExp(r'\bmeio[\s-]?dia\b').firstMatch(norm);
    if (m != null) {
      hora = 12;
      apagar(m);
    }
  }
  if (hora == null) {
    m = RegExp(r'\bmeia[\s-]?noite\b').firstMatch(norm);
    if (m != null) {
      hora = 0;
      apagar(m);
    }
  }
  if (hora == null) {
    m = RegExp(r'\bas\s+(\d{1,2})\b').firstMatch(norm);
    if (m != null) {
      hora = int.parse(m.group(1)!);
      apagar(m);
    }
  }
  if (hora == null) {
    return _Interpretacao.falha('Qual horário? 🕐\nTente: reunião dia 25/12 às 11h');
  }
  // "3 da tarde", "8 da noite"
  final per = RegExp(r'(?:\b(?:da|de|a)\s+)?\b(manha|tarde|noite|madrugada)\b').firstMatch(norm);
  if (per != null) {
    final p = per.group(1)!;
    if ((p == 'tarde' || p == 'noite') && hora >= 1 && hora <= 11) hora += 12;
    apagar(per);
  }
  if (hora > 23 || minuto > 59) return _Interpretacao.falha('Esse horário não existe.');

  final quando = DateTime(data.year, data.month, data.day, hora, minuto);
  if (!quando.isAfter(agora)) {
    return _Interpretacao.falha('Esse horário (${_fmtDataHora(quando)}) já passou. Confira a data.');
  }

  // ---------- 4) TÍTULO (o que sobrou) ----------
  var resto = orig.replaceAll(RegExp(r'[,;.!?]'), ' ');
  resto = resto.replaceAll(RegExp(r'\b(?:marcar|marque|agendar|agende|anotar|anote|adicionar|adicione|criar|crie)\b', caseSensitive: false), ' ');
  resto = resto.replaceAll(RegExp(r'\b(?:me\s+)?(?:lembre|lembrar|lembra|avise|avisar|avisa)\b', caseSensitive: false), ' ');
  final palavras = resto.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  bool solta(String t) => _palavrasSoltas.contains(_semAcento(t.toLowerCase()));
  while (palavras.isNotEmpty && solta(palavras.first)) {
    palavras.removeAt(0);
  }
  while (palavras.isNotEmpty && solta(palavras.last)) {
    palavras.removeLast();
  }
  var titulo = palavras.join(' ');
  if (titulo.isEmpty) titulo = 'Compromisso';
  titulo = titulo[0].toUpperCase() + titulo.substring(1);

  final lista = lembretes.toList()..sort((a, b) => b.compareTo(a));
  return _Interpretacao.ok(Compromisso(codigo: codigo, titulo: titulo, inicio: quando.toIso8601String(), lembretes: lista));
}

// =====================================================
//  ABA AGENDA
// =====================================================

class TelaAgenda extends StatefulWidget {
  final Function(bool) onTema;
  final bool noturno;
  const TelaAgenda({super.key, required this.onTema, required this.noturno});
  @override
  State<TelaAgenda> createState() => _TelaAgendaState();
}

class _TelaAgendaState extends State<TelaAgenda> {
  List<Compromisso> compromissos = [];
  DateTime focado = DateTime.now();
  DateTime selecionado = DateTime.now();
  CalendarFormat formato = CalendarFormat.month;
  final textoCtrl = TextEditingController();
  String resposta = '🤖 Oi! Me diga o compromisso do seu jeito.\nEx: reunião dia 25/12 às 11h, me lembre 1 dia antes e 1 hora antes';

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    textoCtrl.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    final p = await SharedPreferences.getInstance();
    try {
      final s = p.getString('compromissos');
      if (s != null) {
        compromissos = (jsonDecode(s) as List).map((e) => Compromisso.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (_) {}
    if (mounted) setState(() {});
    // garante que os lembretes futuros continuam agendados
    final agora = DateTime.now();
    for (final c in compromissos) {
      if (c.quando.isAfter(agora)) Notificacoes.agendar(c);
    }
  }

  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('compromissos', jsonEncode(compromissos.map((e) => e.toJson()).toList()));
  }

  void _aviso(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  List<Compromisso> _doDia(DateTime d) {
    final l = compromissos.where((c) => isSameDay(c.quando, d)).toList();
    l.sort((a, b) => a.quando.compareTo(b.quando));
    return l;
  }

  // Salva (novo ou editado) e agenda as notificações. Devolve quantas foram agendadas.
  Future<int> _gravar(Compromisso c) async {
    final i = compromissos.indexWhere((x) => x.codigo == c.codigo);
    setState(() {
      if (i >= 0) {
        compromissos[i] = c;
      } else {
        compromissos.add(c);
      }
    });
    await _salvar();
    await Notificacoes.pedirPermissoes();
    return Notificacoes.agendar(c);
  }

  void _excluir(Compromisso c) {
    final i = compromissos.indexWhere((x) => x.codigo == c.codigo);
    if (i < 0) return;
    setState(() => compromissos.removeAt(i));
    _salvar();
    Notificacoes.cancelar(c);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('"${c.titulo}" excluído'),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () {
          setState(() => compromissos.add(c));
          _salvar();
          Notificacoes.agendar(c);
        },
      ),
    ));
  }

  // ---------- ASSISTENTE ----------

  String? _consultar(String texto) {
    final n = _semAcento(texto.toLowerCase());
    final pergunta = n.contains('o que tenho') || n.contains('quais compromissos') || n.contains('meus compromissos') || n.contains('minha agenda');
    if (!pergunta) return null;
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    late DateTime ini;
    late DateTime fim;
    String quando;
    if (n.contains('amanha')) {
      ini = DateTime(hoje.year, hoje.month, hoje.day + 1);
      fim = DateTime(hoje.year, hoje.month, hoje.day + 2);
      quando = 'amanhã';
    } else if (n.contains('hoje')) {
      ini = hoje;
      fim = DateTime(hoje.year, hoje.month, hoje.day + 1);
      quando = 'hoje';
    } else {
      ini = hoje;
      fim = DateTime(hoje.year, hoje.month, hoje.day + 7);
      quando = 'nos próximos 7 dias';
    }
    final l = compromissos.where((c) => !c.quando.isBefore(ini) && c.quando.isBefore(fim) && c.quando.isAfter(agora.subtract(const Duration(hours: 1)))).toList()
      ..sort((a, b) => a.quando.compareTo(b.quando));
    if (l.isEmpty) return '🤖 Nada marcado $quando 🎉';
    final linhas = l.map((c) => '• ${_dd(c.quando.day)}/${_dd(c.quando.month)} ${_fmtHora(c.quando)} - ${c.titulo}').join('\n');
    return '🤖 Você tem $quando:\n$linhas';
  }

  Future<void> _enviar(String texto) async {
    final t = texto.trim();
    if (t.isEmpty) return;
    textoCtrl.clear();
    FocusScope.of(context).unfocus();

    final consulta = _consultar(t);
    if (consulta != null) {
      setState(() => resposta = consulta);
      return;
    }

    final r = _interpretarAgenda(t, _novoCodigo());
    if (r.compromisso == null) {
      setState(() => resposta = '🤖 ${r.erro ?? 'Não entendi.'}');
      return;
    }
    final c = r.compromisso!;
    setState(() {
      selecionado = c.quando;
      focado = c.quando;
    });
    final qtd = await _gravar(c);
    final lembs = c.lembretes.map(Notificacoes.rotulo).join(', ');
    var msg = '🤖 Agendado! ✅\n📅 ${c.titulo}\n🕐 ${_fmtDataHora(c.quando)}\n🔔 Avisos: $lembs';
    final faltou = c.lembretes.length - qtd;
    if (faltou > 0) {
      msg += '\n⚠️ $faltou aviso(s) não foram agendados (o horário já passou ou o app está sem permissão de notificação).';
    }
    if (mounted) setState(() => resposta = msg);
  }

  // ---------- FORMULÁRIO (agendar clicando no dia) ----------

  void _abrirForm({Compromisso? editar}) {
    final tituloCtrl = TextEditingController(text: editar?.titulo ?? '');
    final obsCtrl = TextEditingController(text: editar?.obs ?? '');
    DateTime data = editar != null ? editar.quando : selecionado;
    TimeOfDay hora = editar != null ? TimeOfDay.fromDateTime(editar.quando) : const TimeOfDay(hour: 9, minute: 0);
    final lembs = <int>{...(editar?.lembretes ?? [0])};
    final opcoes = <int>{0, 5, 15, 30, 60, 120, 1440, 2880, 10080, ...lembs}.toList()..sort();
    String erro = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(editar == null ? 'Novo compromisso' : 'Editar compromisso', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(controller: tituloCtrl, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Título', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 18),
                        label: Text('${_dd(data.day)}/${_dd(data.month)}/${data.year}'),
                        onPressed: () async {
                          final d = await showDatePicker(context: ctx, initialDate: data, firstDate: DateTime(2020), lastDate: DateTime(2100));
                          if (d != null) setM(() => data = d);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.access_time, size: 18),
                        label: Text('${_dd(hora.hour)}:${_dd(hora.minute)}'),
                        onPressed: () async {
                          final h = await showTimePicker(context: ctx, initialTime: hora);
                          if (h != null) setM(() => hora = h);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text('🔔 Me avisar:', style: TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  children: opcoes
                      .map((m) => FilterChip(
                            label: Text(Notificacoes.rotulo(m)),
                            selected: lembs.contains(m),
                            onSelected: (v) => setM(() => v ? lembs.add(m) : lembs.remove(m)),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 10),
                TextField(controller: obsCtrl, maxLines: 2, decoration: const InputDecoration(labelText: 'Observação (opcional)', border: OutlineInputBorder())),
                if (erro.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(erro, style: const TextStyle(color: Colors.red))),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (editar != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: OutlinedButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _excluir(editar);
                          },
                          child: const Icon(Icons.delete, color: Colors.red),
                        ),
                      ),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () async {
                          final t = tituloCtrl.text.trim();
                          if (t.isEmpty) {
                            setM(() => erro = 'Dê um título ao compromisso');
                            return;
                          }
                          final quando = DateTime(data.year, data.month, data.day, hora.hour, hora.minute);
                          final lista = lembs.toList()..sort((a, b) => b.compareTo(a));
                          final c = Compromisso(
                            codigo: editar?.codigo ?? _novoCodigo(),
                            titulo: t,
                            inicio: quando.toIso8601String(),
                            lembretes: lista,
                            obs: obsCtrl.text.trim(),
                          );
                          Navigator.pop(ctx);
                          setState(() {
                            selecionado = quando;
                            focado = quando;
                          });
                          await _gravar(c);
                          if (mounted) _aviso('Compromisso salvo ✅');
                        },
                        child: const Text('Salvar'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------- TELA ----------

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final doDia = _doDia(selecionado);
    final agora = DateTime.now();

    // dia com compromisso fica com cor diferente
    Widget? marcarDia(BuildContext ctx, DateTime dia, DateTime foco) {
      if (_doDia(dia).isEmpty) return null;
      return Container(
        margin: const EdgeInsets.all(5),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: cs.tertiaryContainer, shape: BoxShape.circle),
        child: Text('${dia.day}', style: TextStyle(color: cs.onTertiaryContainer, fontWeight: FontWeight.bold)),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Minha Agenda'),
        actions: [
          IconButton(
            icon: const Icon(Icons.today),
            tooltip: 'Ir para hoje',
            onPressed: () => setState(() {
              selecionado = DateTime.now();
              focado = DateTime.now();
            }),
          ),
          IconButton(
            icon: Icon(widget.noturno ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => widget.onTema(!widget.noturno),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 8),
              children: [
                TableCalendar<Compromisso>(
                  locale: 'pt_BR',
                  firstDay: DateTime(2020, 1, 1),
                  lastDay: DateTime(2100, 12, 31),
                  focusedDay: focado,
                  calendarFormat: formato,
                  availableCalendarFormats: const {
                    CalendarFormat.month: 'Mês',
                    CalendarFormat.twoWeeks: '2 semanas',
                    CalendarFormat.week: 'Semana',
                  },
                  startingDayOfWeek: StartingDayOfWeek.sunday,
                  rowHeight: 44,
                  headerStyle: const HeaderStyle(titleCentered: true, formatButtonShowsNext: false),
                  calendarStyle: const CalendarStyle(outsideDaysVisible: false),
                  selectedDayPredicate: (d) => isSameDay(d, selecionado),
                  eventLoader: _doDia,
                  onDaySelected: (sel, foc) => setState(() {
                    selecionado = sel;
                    focado = foc;
                  }),
                  onDayLongPressed: (sel, foc) {
                    setState(() {
                      selecionado = sel;
                      focado = foc;
                    });
                    _abrirForm();
                  },
                  onFormatChanged: (f) => setState(() => formato = f),
                  onPageChanged: (f) => focado = f,
                  calendarBuilders: CalendarBuilders<Compromisso>(
                    defaultBuilder: marcarDia,
                    weekendBuilder: marcarDia,
                    todayBuilder: (ctx, dia, foco) {
                      if (_doDia(dia).isEmpty) return null;
                      return Container(
                        margin: const EdgeInsets.all(5),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: cs.tertiaryContainer, shape: BoxShape.circle, border: Border.all(color: cs.primary, width: 2)),
                        child: Text('${dia.day}', style: TextStyle(color: cs.onTertiaryContainer, fontWeight: FontWeight.bold)),
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_dd(selecionado.day)}/${_dd(selecionado.month)} • ${_nomesDiaSemana[selecionado.weekday - 1]}',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ),
                      TextButton.icon(onPressed: () => _abrirForm(), icon: const Icon(Icons.add), label: const Text('Agendar')),
                    ],
                  ),
                ),
                if (doDia.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: Text('Nada marcado neste dia.\nToque em "Agendar" ou use o assistente abaixo.', textAlign: TextAlign.center)),
                  ),
                ...doDia.map((c) {
                  final passou = c.quando.isBefore(agora);
                  final lembs = ([...c.lembretes]..sort((a, b) => b.compareTo(a))).map(Notificacoes.rotulo).join(', ');
                  return ListTile(
                    leading: Text(_fmtHora(c.quando), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: passou ? Colors.grey : cs.primary)),
                    title: Text(c.titulo, style: TextStyle(color: passou ? Colors.grey : null)),
                    subtitle: Text('🔔 $lembs${c.obs.isNotEmpty ? '\n${c.obs}' : ''}'),
                    isThreeLine: c.obs.isNotEmpty,
                    trailing: IconButton(
                      icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _excluir(c),
                    ),
                    onTap: () => _abrirForm(editar: c),
                  );
                }),
              ],
            ),
          ),

          // ---------- ASSISTENTE DE AGENDAMENTO ----------
          if (resposta.isNotEmpty)
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 130),
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              decoration: BoxDecoration(color: cs.secondaryContainer, borderRadius: BorderRadius.circular(16)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: SingleChildScrollView(child: Text(resposta, style: TextStyle(color: cs.onSecondaryContainer)))),
                  InkWell(
                    onTap: () => setState(() => resposta = ''),
                    child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.close, size: 18, color: cs.onSecondaryContainer)),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: textoCtrl,
                    decoration: const InputDecoration(hintText: 'Ex: dentista amanhã 15h, me lembre 1h antes', border: OutlineInputBorder(), prefixIcon: Icon(Icons.smart_toy)),
                    onSubmitted: _enviar,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(icon: const Icon(Icons.send), onPressed: () => _enviar(textoCtrl.text)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// =====================================================
//  NOTAS E LISTAS - MODELO
// =====================================================

class ItemLista {
  String texto;
  bool feito;
  ItemLista({required this.texto, this.feito = false});

  Map<String, dynamic> toJson() => {'texto': texto, 'feito': feito};
  factory ItemLista.fromJson(Map<String, dynamic> j) => ItemLista(texto: (j['texto'] ?? '').toString(), feito: j['feito'] == true);
}

class Nota {
  String id;
  String tipo; // 'nota' ou 'lista'
  String titulo;
  String texto;
  List<ItemLista> itens;
  bool fixada;
  String atualizada;

  Nota({
    required this.id,
    required this.tipo,
    this.titulo = '',
    this.texto = '',
    List<ItemLista>? itens,
    this.fixada = false,
    String? atualizada,
  })  : itens = itens ?? [],
        atualizada = atualizada ?? DateTime.now().toIso8601String();

  Map<String, dynamic> toJson() => {
        'id': id,
        'tipo': tipo,
        'titulo': titulo,
        'texto': texto,
        'itens': itens.map((e) => e.toJson()).toList(),
        'fixada': fixada,
        'atualizada': atualizada,
      };

  factory Nota.fromJson(Map<String, dynamic> j) => Nota(
        id: (j['id'] ?? DateTime.now().microsecondsSinceEpoch).toString(),
        tipo: (j['tipo'] ?? 'nota').toString(),
        titulo: (j['titulo'] ?? '').toString(),
        texto: (j['texto'] ?? '').toString(),
        itens: ((j['itens'] ?? []) as List).map((e) => ItemLista.fromJson(Map<String, dynamic>.from(e))).toList(),
        fixada: j['fixada'] == true,
        atualizada: (j['atualizada'] ?? DateTime.now().toIso8601String()).toString(),
      );
}

// =====================================================
//  ABA NOTAS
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

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final p = await SharedPreferences.getInstance();
    try {
      final s = p.getString('notas');
      if (s != null) {
        notas = (jsonDecode(s) as List).map((e) => Nota.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('notas', jsonEncode(notas.map((e) => e.toJson()).toList()));
  }

  List<Nota> get visiveis {
    final b = _semAcento(busca.toLowerCase().trim());
    final l = notas.where((n) {
      if (b.isEmpty) return true;
      final tudo = _semAcento('${n.titulo} ${n.texto} ${n.itens.map((i) => i.texto).join(' ')}'.toLowerCase());
      return tudo.contains(b);
    }).toList();
    l.sort((a, b) {
      if (a.fixada != b.fixada) return a.fixada ? -1 : 1;
      return b.atualizada.compareTo(a.atualizada);
    });
    return l;
  }

  void _abrirEditor(Nota n, {required bool nova}) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TelaEditarNota(
        nota: n,
        nova: nova,
        onSalvar: (x) {
          setState(() {
            if (!notas.contains(x)) notas.add(x);
          });
          _salvar();
        },
        onExcluir: (x) {
          setState(() => notas.remove(x));
          _salvar();
        },
      ),
    ));
  }

  void _escolherTipo() {
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.notes),
              title: const Text('Anotação'),
              subtitle: const Text('Texto livre'),
              onTap: () {
                Navigator.pop(ctx);
                _abrirEditor(Nota(id: _novoCodigo().toString(), tipo: 'nota'), nova: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.checklist),
              title: const Text('Lista'),
              subtitle: const Text('Itens com caixinha para marcar'),
              onTap: () {
                Navigator.pop(ctx);
                _abrirEditor(Nota(id: _novoCodigo().toString(), tipo: 'lista'), nova: true);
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
    _salvar();
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: const Text('Excluída'),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () {
          setState(() => notas.insert(i > notas.length ? notas.length : i, n));
          _salvar();
        },
      ),
    ));
  }

  Widget _cartao(Nota n) {
    final ehLista = n.tipo == 'lista';
    final feitos = n.itens.where((i) => i.feito).length;
    final d = DateTime.tryParse(n.atualizada) ?? DateTime.now();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _abrirEditor(n, nova: false),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(ehLista ? Icons.checklist : Icons.notes, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      n.titulo.isEmpty ? (ehLista ? 'Lista' : 'Anotação') : n.titulo,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (n.fixada) const Icon(Icons.push_pin, size: 16),
                  PopupMenuButton<String>(
                    onSelected: (v) {
                      if (v == 'fixar') {
                        setState(() => n.fixada = !n.fixada);
                        _salvar();
                      } else {
                        _excluir(n);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'fixar', child: Text(n.fixada ? 'Desafixar' : 'Fixar no topo')),
                      const PopupMenuItem(value: 'excluir', child: Text('Excluir')),
                    ],
                  ),
                ],
              ),
              if (ehLista) ...[
                ...n.itens.take(4).map((i) => Text(
                      '${i.feito ? '☑' : '☐'} ${i.texto}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(decoration: i.feito ? TextDecoration.lineThrough : null, color: i.feito ? Colors.grey : null),
                    )),
                if (n.itens.length > 4) Text('+ ${n.itens.length - 4} itens', style: const TextStyle(color: Colors.grey)),
                if (n.itens.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('$feitos de ${n.itens.length} feitos', style: const TextStyle(fontSize: 12, color: Colors.grey))),
              ] else if (n.texto.trim().isNotEmpty)
                Text(n.texto.trim(), maxLines: 4, overflow: TextOverflow.ellipsis),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${_dd(d.day)}/${_dd(d.month)}/${d.year}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lista = visiveis;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Anotações e Listas'),
        actions: [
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
              decoration: const InputDecoration(hintText: 'Buscar...', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
              onChanged: (v) => setState(() => busca = v),
            ),
          ),
          Expanded(
            child: lista.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        notas.isEmpty ? 'Nenhuma anotação ainda.\nToque no + para criar uma anotação ou uma lista.' : 'Nada encontrado.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 80),
                    itemCount: lista.length,
                    itemBuilder: (_, i) => _cartao(lista[i]),
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(onPressed: _escolherTipo, child: const Icon(Icons.add)),
    );
  }
}

// =====================================================
//  EDITOR DE NOTA / LISTA (tela cheia, salva ao voltar)
// =====================================================

class _ItemEd {
  final TextEditingController ctrl;
  final FocusNode foco = FocusNode();
  bool feito;
  _ItemEd(String texto, this.feito) : ctrl = TextEditingController(text: texto);
  void dispose() {
    ctrl.dispose();
    foco.dispose();
  }
}

class TelaEditarNota extends StatefulWidget {
  final Nota nota;
  final bool nova;
  final void Function(Nota) onSalvar;
  final void Function(Nota) onExcluir;
  const TelaEditarNota({super.key, required this.nota, required this.nova, required this.onSalvar, required this.onExcluir});
  @override
  State<TelaEditarNota> createState() => _TelaEditarNotaState();
}

class _TelaEditarNotaState extends State<TelaEditarNota> {
  late final TextEditingController tituloCtrl;
  late final TextEditingController textoCtrl;
  late final List<_ItemEd> itens;
  bool excluida = false;

  bool get ehLista => widget.nota.tipo == 'lista';

  @override
  void initState() {
    super.initState();
    tituloCtrl = TextEditingController(text: widget.nota.titulo);
    textoCtrl = TextEditingController(text: widget.nota.texto);
    itens = widget.nota.itens.map((i) => _ItemEd(i.texto, i.feito)).toList();
    if (ehLista && itens.isEmpty) itens.add(_ItemEd('', false));
  }

  @override
  void dispose() {
    tituloCtrl.dispose();
    textoCtrl.dispose();
    for (final i in itens) {
      i.dispose();
    }
    super.dispose();
  }

  void _gravar() {
    if (excluida) return;
    final n = widget.nota;
    final novosItens = itens.where((i) => i.ctrl.text.trim().isNotEmpty).map((i) => ItemLista(texto: i.ctrl.text.trim(), feito: i.feito)).toList();
    final titulo = tituloCtrl.text.trim();
    final texto = textoCtrl.text;
    final vazia = titulo.isEmpty && texto.trim().isEmpty && novosItens.isEmpty;
    if (vazia) return; // não salva nota em branco
    n.titulo = titulo;
    n.texto = ehLista ? '' : texto;
    n.itens = ehLista ? novosItens : [];
    n.atualizada = DateTime.now().toIso8601String();
    widget.onSalvar(n);
  }

  void _novoItem() {
    final it = _ItemEd('', false);
    setState(() => itens.add(it));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) it.foco.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) _gravar();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(ehLista ? 'Lista' : 'Anotação'),
          actions: [
            if (!widget.nova)
              IconButton(
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Excluir',
                onPressed: () {
                  excluida = true;
                  widget.onExcluir(widget.nota);
                  Navigator.pop(context);
                },
              ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: tituloCtrl,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                decoration: const InputDecoration(hintText: 'Título', border: InputBorder.none),
              ),
              Expanded(
                child: ehLista
                    ? ListView(
                        children: [
                          ...itens.map((it) => Row(
                                key: ObjectKey(it),
                                children: [
                                  Checkbox(value: it.feito, onChanged: (v) => setState(() => it.feito = v ?? false)),
                                  Expanded(
                                    child: TextField(
                                      controller: it.ctrl,
                                      focusNode: it.foco,
                                      textCapitalization: TextCapitalization.sentences,
                                      textInputAction: TextInputAction.next,
                                      onSubmitted: (_) => _novoItem(),
                                      style: TextStyle(decoration: it.feito ? TextDecoration.lineThrough : null, color: it.feito ? Colors.grey : null),
                                      decoration: const InputDecoration(hintText: 'Item', border: InputBorder.none),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    onPressed: () => setState(() {
                                      itens.remove(it);
                                      it.dispose();
                                    }),
                                  ),
                                ],
                              )),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(onPressed: _novoItem, icon: const Icon(Icons.add), label: const Text('Adicionar item')),
                          ),
                          const SizedBox(height: 40),
                        ],
                      )
                    : TextField(
                        controller: textoCtrl,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(hintText: 'Escreva aqui...', border: InputBorder.none),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
