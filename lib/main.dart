import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR', null);
  // Deixa em tela cheia - esconde barra do celular
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const MeuApp());
}

class MeuApp extends StatefulWidget {
  const MeuApp({super.key});
  @override
  State<MeuApp> createState() => _MeuAppState();
}
class _MeuAppState extends State<MeuApp> {
  bool _noturno = false;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'App Orçamento',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: Brightness.dark),
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      themeMode: _noturno ? ThemeMode.dark : ThemeMode.light,
      home: TelaInicial(
        onTema: (valor) {
          setState(() {
            _noturno = valor;
          });
        },
        noturno: _noturno,
      ),
    );
  }
}
String _semAcento(String s) {
  const comAcento = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
  const semAcento = 'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN';
  var resultado = s;
  for (var i = 0; i < comAcento.length; i++) {
    resultado = resultado.replaceAll(comAcento[i], semAcento[i]);
  }
  return resultado;
}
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
      await _plugin.initialize(config);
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
  c.codigo * 10 + i,
  m == 0 ? '⏰ ${c.titulo}' : '🔔 ${c.titulo}',
  m == 0
      ? 'É agora! (${_fmtHora(inicio)})'
      : 'Em ${textoAntes(m)} • ${_dd(inicio.day)}/${_dd(inicio.month)} às ${_fmtHora(inicio)}',
  tz.TZDateTime.from(quando, tz.local),
  _detalhes,
  androidScheduleMode: modo,
  uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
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
        await _plugin.cancel(c.codigo * 10 + i);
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
  // "um dia e uma hora antes" = 1 dia + 1 hora = 1500 min antes
final reCombinado = RegExp(r'\b(\d+|um|uma|dois|duas|tres|quatro|cinco|seis|sete)\s*(semanas?|dias?|horas?|hrs?|hs|h|minutos?|mins?)\s+e\s+(\d+|um|uma|dois|duas|tres|quatro|cinco|seis|sete)\s*(semanas?|dias?|horas?|hrs?|hs|h|minutos?|mins?)\s+antes\b');
for (final m in reCombinado.allMatches(norm).toList()) {
  int conv(String? n, String? u) {
    final qtd = int.tryParse(n!) ?? _numerosNorm[n] ?? 1;
    final mult = u!.startsWith('s') ? 10080 : (u.startsWith('d') ? 1440 : (u.startsWith('h') ? 60 : 1));
    return qtd * mult;
  }
  final total = conv(m.group(1), m.group(2)) + conv(m.group(3), m.group(4));
  if (total > 0) lembretes.add(total);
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
  hora = 9; // se não falar hora, assume 9h
  minuto = 0;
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
class TelaPrincipal extends StatefulWidget {
  final Function(bool) onTema;
  final bool noturno;
  const TelaPrincipal({super.key, required this.onTema, required this.noturno});
  @override State<TelaPrincipal> createState() => _TelaPrincipalState();
}

class OrcLanc {
  String descricao; double valor; String tipo; String categoria; String pagamento; String data;
  bool pago; bool fixa; String obs;
  OrcLanc({required this.descricao, required this.valor, required this.tipo, required this.categoria, required this.pagamento, required this.data, this.pago = true, this.fixa = false, this.obs = ''});
  Map<String, dynamic> toJson() => {'descricao': descricao, 'valor': valor, 'tipo': tipo, 'categoria': categoria, 'pagamento': pagamento, 'data': data, 'pago': pago, 'fixa': fixa, 'obs': obs};
  factory OrcLanc.fromJson(Map<String, dynamic> j) => OrcLanc(
    descricao: (j['descricao'] ?? '').toString(),
    valor: double.tryParse((j['valor'] ?? 0).toString()) ?? 0,
    tipo: (j['tipo'] ?? 'gasto').toString(),
    categoria: (j['categoria'] ?? 'Outros').toString(),
    pagamento: (j['pagamento'] ?? 'dinheiro').toString(),
    data: (j['data'] ?? DateTime.now().toIso8601String()).toString(),
    pago: j['pago'] == null ? true : (j['pago'] == true || j['pago'] == 'true'),
    fixa: j['fixa'] == true || j['fixa'] == 'true',
    obs: (j['obs'] ?? '').toString(),
  );
}
class Fixa {
  String descricao; double valor; String tipo; String categoria; String pagamento;
  int diaVencimento; int? qtdMeses; DateTime primeiroMes; bool valorFixo;
  Fixa({required this.descricao, required this.valor, required this.tipo, required this.categoria, required this.pagamento, required this.diaVencimento, this.qtdMeses, required this.primeiroMes, this.valorFixo = true});
  Map<String, dynamic> toJson() => {'descricao': descricao, 'valor': valor, 'tipo': tipo, 'categoria': categoria, 'pagamento': pagamento, 'diaVencimento': diaVencimento, 'qtdMeses': qtdMeses, 'primeiroMes': primeiroMes.toIso8601String(), 'valorFixo': valorFixo};
  factory Fixa.fromJson(Map<String, dynamic> j) => Fixa(
    descricao: (j['descricao'] ?? '').toString(),
    valor: double.tryParse((j['valor'] ?? 0).toString()) ?? 0,
    tipo: (j['tipo'] ?? 'gasto').toString(),
    categoria: (j['categoria'] ?? 'Outros').toString(),
    pagamento: (j['pagamento'] ?? 'dinheiro').toString(),
    diaVencimento: int.tryParse((j['diaVencimento'] ?? 1).toString()) ?? 1,
    qtdMeses: j['qtdMeses'] == null ? null : int.tryParse(j['qtdMeses'].toString()),
    primeiroMes: DateTime.tryParse((j['primeiroMes'] ?? '').toString()) ?? DateTime.now(),
    valorFixo: j['valorFixo'] != false,
  );
}
class _TelaPrincipalState extends State<TelaPrincipal> {
  List<OrcLanc> todos = [];
  List<Fixa> fixas = [];
  DateTime mesAtual = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String busca = ''; String filtroTipo = 'todos';
  bool modoAssistente = false;
  int aba = 0;
  final textoCtrl = TextEditingController();
  final categorias = ['Mercado','Alimentação','Combustível','Transporte','Saúde','Lazer','Compras','Casa','Educação','Viagem','Outros','Salário'];
  final pagamentos = ['dinheiro','cartão','sodexo'];

  @override void initState() { super.initState(); _carregar(); }
Future<void> _carregar() async {
  final prefs = await SharedPreferences.getInstance();
  final s = prefs.getString('lancamentos');
  if (s != null && s.isNotEmpty) {
    try {
      final lista = jsonDecode(s) as List;
      setState(() => todos = lista.map((e) => OrcLanc.fromJson(Map<String, dynamic>.from(e))).toList());
    } catch (_) {}
  }
  // PASSO 3 - carrega as fixas
  final sf = prefs.getString('fixas');
  if (sf != null && sf.isNotEmpty) {
    try {
      final listaF = jsonDecode(sf) as List;
      fixas = listaF.map((e) => Fixa.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {}
  }
}
  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('lancamentos', jsonEncode(todos.map((e) => e.toJson()).toList()));
  }

  List<OrcLanc> filtradosMes(DateTime mes) => todos.where((e) {
    final d = DateTime.tryParse(e.data) ?? DateTime.now();
    return d.year == mes.year && d.month == mes.month;
  }).toList();

  List<OrcLanc> get filtrados {
    var l = filtradosMes(mesAtual);
    if (filtroTipo != 'todos') l = l.where((e) => e.tipo == filtroTipo).toList();
    if (busca.isNotEmpty) l = l.where((e) => e.descricao.toLowerCase().contains(busca.toLowerCase())).toList();
    l.sort((a, b) => b.data.compareTo(a.data));
    return l;
  }

  double soma(List<OrcLanc> l, String tipo) => l.where((e) => e.tipo == tipo).fold(0, (s, e) => s + e.valor);
  String fmtV(double v) => 'R\$ ${v.toStringAsFixed(2).replaceAll('.', ',')}';
  String fmtD(String iso) { final d = DateTime.tryParse(iso); if (d == null) return iso; return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}'; }
  String nomeMes(DateTime d) { const m = ['Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho','Agosto','Setembro','Outubro','Novembro','Dezembro']; return '${m[d.month - 1]} ${d.year}'; }

  void _lancarNatural(String texto) {
    if (texto.trim().isEmpty) return;
    var t = texto.toLowerCase().trim();
    String tipo = 'gasto';
    if (t.contains('entrada') || t.contains('recebi') || t.contains('salário') || t.contains('salario') || t.contains('auxílio') || t.contains('auxilio')) tipo = 'entrada';
    String pagamento = 'dinheiro';
    if (t.contains('cartão') || t.contains('cartao')) pagamento = 'cartão';
    if (t.contains('sodexo')) pagamento = 'sodexo';
    DateTime data = DateTime.now();
    if (t.contains('ontem')) data = data.subtract(const Duration(days: 1));
    final regNum = RegExp(r'(\d+[.,]?\d*)');
    final nums = regNum.allMatches(t).toList();
    if (nums.isEmpty) { ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não achei o valor. Ex: almoço 35'))); return; }
    final valor = double.tryParse(nums.last.group(0)!.replaceAll(',', '.')) ?? 0;
    String desc = t.replaceAll(regNum, '').replaceAll('ontem','').replaceAll('hoje','').replaceAll('entrada','').replaceAll('gasto','').replaceAll('cartão','').replaceAll('cartao','').replaceAll('sodexo','').replaceAll('dinheiro','').replaceAll('#','').trim();
    if (desc.isEmpty) desc = 'Lançamento';
    desc = desc[0].toUpperCase() + desc.substring(1);
    String categoria = 'Outros';
    final mapa = {'mercado':'Mercado','almoço':'Alimentação','almoco':'Alimentação','lanche':'Alimentação','pizza':'Alimentação','gasolina':'Combustível','uber':'Transporte','farmácia':'Saúde','cinema':'Lazer','viagem':'Viagem','salário':'Salário','salario':'Salário','auxílio':'Salário','auxilio':'Salário','aluguel':'Casa','luz':'Casa','água':'Casa'};
    for (final e in mapa.entries) { if (t.contains(e.key)) { categoria = e.value; break; } }
    setState(() => todos.add(OrcLanc(descricao: desc, valor: valor, tipo: tipo, categoria: categoria, pagamento: pagamento, data: data.toIso8601String(), pago: true)));
    _salvar(); textoCtrl.clear();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Salvo: $desc - ${fmtV(valor)}')));
  }

Future<void> _salvarFixas() async {
  final p = await SharedPreferences.getInstance();
  await p.setString('fixas', jsonEncode(fixas.map((e) => e.toJson()).toList()));
}

void _abrirFormFixa({Fixa? editar}) {
  final descCtrl = TextEditingController(text: editar?.descricao ?? '');
  final valorCtrl = TextEditingController(text: editar != null ? editar.valor.toStringAsFixed(2).replaceAll('.', ',') : '');
  final qtdCtrl = TextEditingController(text: editar?.qtdMeses?.toString() ?? '');
  String tipo = editar?.tipo ?? 'gasto';
  String categoria = editar?.categoria ?? 'Casa';
  String pagamento = editar?.pagamento ?? 'dinheiro';
  int dia = editar?.diaVencimento ?? 2;
  DateTime primeiroMes = editar?.primeiroMes ?? DateTime(DateTime.now().year, DateTime.now().month, 1);
  bool valorFixo = editar?.valorFixo ?? true;

  showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => StatefulBuilder(builder: (ctx, setM) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
    child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Nova fixa (todo mês)', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), const SizedBox(height: 16),
      SegmentedButton<String>(segments: const [ButtonSegment(value: 'gasto', label: Text('💸 Despesa')), ButtonSegment(value: 'entrada', label: Text('💰 Entrada'))], selected: {tipo}, onSelectionChanged: (s) => setM(() => tipo = s.first)), const SizedBox(height: 12),
      TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Descrição (ex: Aluguel)', border: OutlineInputBorder())), const SizedBox(height: 10),
      TextField(controller: valorCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor', border: OutlineInputBorder())), const SizedBox(height: 10),
      DropdownButtonFormField<String>(value: categorias.contains(categoria) ? categoria : 'Outros', decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()), items: categorias.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setM(() => categoria = v ?? 'Outros')), const SizedBox(height: 10),
      DropdownButtonFormField<String>(value: pagamento, decoration: const InputDecoration(labelText: 'Forma de pagamento', border: OutlineInputBorder()), items: pagamentos.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setM(() => pagamento = v ?? 'dinheiro')), const SizedBox(height: 10),
      DropdownButtonFormField<int>(value: dia, decoration: const InputDecoration(labelText: 'Dia do mês que vence', border: OutlineInputBorder()), items: List.generate(31, (i) => DropdownMenuItem(value: i + 1, child: Text('${i + 1}'))), onChanged: (v) => setM(() => dia = v ?? 1)), const SizedBox(height: 10),
      TextField(controller: qtdCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Por quantos meses? (vazio = sem fim)', border: OutlineInputBorder())), const SizedBox(height: 10),
      ListTile(title: Text('Primeiro mês: ${nomeMes(primeiroMes)}'), trailing: const Icon(Icons.calendar_today), onTap: () async { final p = await showDatePicker(context: ctx, initialDate: primeiroMes, firstDate: DateTime(2020), lastDate: DateTime(2030)); if (p != null) setM(() => primeiroMes = DateTime(p.year, p.month, 1)); }),
      SwitchListTile(title: const Text('Valor fixo todo mês'), subtitle: const Text('Sempre o mesmo valor (ex: aluguel, salário fixo).'), value: valorFixo, onChanged: (v) => setM(() => valorFixo = v)),
      const SizedBox(height: 8),
      ElevatedButton(onPressed: () {
        final valor = double.tryParse(valorCtrl.text.replaceAll('R\$','').replaceAll('.','').replaceAll(',','.').trim()) ?? 0;
        if (descCtrl.text.trim().isEmpty || valor <= 0) return;
        final qtd = qtdCtrl.text.trim().isEmpty ? null : int.tryParse(qtdCtrl.text.trim());
        final nova = Fixa(descricao: descCtrl.text.trim(), valor: valor, tipo: tipo, categoria: categoria, pagamento: pagamento, diaVencimento: dia, qtdMeses: qtd, primeiroMes: primeiroMes, valorFixo: valorFixo);
        // Remove lançamentos antigos dessa fixa se estiver editando
        if (editar != null) {
          fixas[fixas.indexOf(editar)] = nova;
          todos.removeWhere((e) => e.fixa && e.descricao == editar.descricao);
        } else {
          fixas.add(nova);
        }
        // Gera os lançamentos: se sem fim, gera 12 meses. Se com fim, gera a quantidade.
        final totalMeses = qtd ?? 12;
        for (var i = 0; i < totalMeses; i++) {
          final mes = DateTime(primeiroMes.year, primeiroMes.month + i, 1);
          final diaFinal = dia > 28 ? 28 : dia;
          todos.add(OrcLanc(descricao: nova.descricao, valor: nova.valor, tipo: nova.tipo, categoria: nova.categoria, pagamento: nova.pagamento, data: DateTime(mes.year, mes.month, diaFinal).toIso8601String(), pago: false, fixa: true, obs: valorFixo ? '' : 'confirmar valor'));
        }
        _salvar(); _salvarFixas();
        setState(() {});
        Navigator.pop(ctx);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Fixa criada: ${nova.descricao} todo dia $dia')));
      }, child: const Text('Salvar')), const SizedBox(height: 20),
    ])),
  )));
}
  void _abrirForm({OrcLanc? editar, String tipoPadrao = 'gasto'}) {
    final descCtrl = TextEditingController(text: editar?.descricao ?? '');
    final valorCtrl = TextEditingController(text: editar != null ? editar.valor.toStringAsFixed(2).replaceAll('.', ',') : '');
    final obsCtrl = TextEditingController(text: editar?.obs ?? '');
    String tipo = editar?.tipo ?? tipoPadrao; String categoria = editar?.categoria ?? 'Outros'; String pagamento = editar?.pagamento ?? 'dinheiro';
    bool pago = editar?.pago ?? true; bool fixa = editar?.fixa ?? false;
    DateTime data = editar != null ? (DateTime.tryParse(editar.data) ?? DateTime.now()) : DateTime.now();
    showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => StatefulBuilder(builder: (ctx, setM) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(editar == null ? 'Novo lançamento' : 'Editar', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 12),
        TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder())), const SizedBox(height: 10),
        TextField(controller: valorCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor', border: OutlineInputBorder(), prefixText: 'R\$ ')), const SizedBox(height: 10),
        SegmentedButton<String>(segments: const [ButtonSegment(value: 'entrada', label: Text('💰 Entrada')), ButtonSegment(value: 'gasto', label: Text('💸 Gasto'))], selected: {tipo}, onSelectionChanged: (s) => setM(() => tipo = s.first)), const SizedBox(height: 10),
        DropdownButtonFormField<String>(value: categorias.contains(categoria) ? categoria : 'Outros', decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()), items: categorias.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setM(() => categoria = v ?? 'Outros')), const SizedBox(height: 10),
        DropdownButtonFormField<String>(value: pagamento, decoration: const InputDecoration(labelText: 'Forma de pagamento', border: OutlineInputBorder()), items: pagamentos.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setM(() => pagamento = v ?? 'dinheiro')), const SizedBox(height: 10),
        TextField(controller: obsCtrl, decoration: const InputDecoration(labelText: 'Observação (ex: confirmar valor)', border: OutlineInputBorder())), const SizedBox(height: 10),
        CheckboxListTile(title: const Text('🔁 Conta fixa (todo mês)'), value: fixa, onChanged: (v) => setM(() => fixa = v ?? false)),
        CheckboxListTile(title: const Text('Já foi pago / recebido'), value: pago, onChanged: (v) => setM(() => pago = v ?? true)),
        ListTile(title: Text('Data: ${fmtD(data.toIso8601String())}'), trailing: const Icon(Icons.calendar_today), onTap: () async { final p = await showDatePicker(context: ctx, initialDate: data, firstDate: DateTime(2020), lastDate: DateTime(2030)); if (p != null) setM(() => data = p); }),
        ElevatedButton(onPressed: () {
          final valor = double.tryParse(valorCtrl.text.replaceAll('R\$','').replaceAll('.','').replaceAll(',','.').trim()) ?? 0;
          if (descCtrl.text.trim().isEmpty || valor <= 0) return;
          final novo = OrcLanc(descricao: descCtrl.text.trim(), valor: valor, tipo: tipo, categoria: categoria, pagamento: pagamento, data: data.toIso8601String(), pago: pago, fixa: fixa, obs: obsCtrl.text.trim());
          setState(() { if (editar != null) { todos[todos.indexOf(editar)] = novo; } else { todos.add(novo); } });
          _salvar(); Navigator.pop(ctx);
        }, child: const Text('Salvar')), const SizedBox(height: 20),
      ])),
    )));
  }

  Widget _item(OrcLanc e) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(e.descricao, style: const TextStyle(fontSize: 18)),
          Text('${e.fixa ? '🔁 ' : ''}${e.pagamento} • ${e.categoria}', style: const TextStyle(fontSize: 15)),
          Text(fmtD(e.data), style: const TextStyle(fontSize: 15)),
          if (!e.pago) const Text('⌛ a pagar  ⚠️', style: TextStyle(fontSize: 15)),
          if (e.obs.isNotEmpty) Text(e.obs, style: const TextStyle(fontSize: 15)),
        ])),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(fmtV(e.valor), style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: e.tipo == 'entrada' ? Colors.green : (e.pago ? Colors.red : Colors.orange))),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (!e.pago && e.tipo == 'gasto')
              FilledButton(onPressed: () { setState(() => e.pago = true); _salvar(); }, child: const Text('Pagar')),
            if (!e.pago && e.tipo == 'entrada')
              FilledButton(onPressed: () { setState(() => e.pago = true); _salvar(); }, child: const Text('Receber')),
            IconButton(icon: const Icon(Icons.delete, color: Colors.red), onPressed: () { setState(() => todos.remove(e)); _salvar(); }),
          ]),
        ]),
      ]),
    );
  }

  @override Widget build(BuildContext context) {
    final mesAnterior = DateTime(mesAtual.year, mesAtual.month - 1, 1);
    final antEntr = soma(filtradosMes(mesAnterior), 'entrada'); final antGas = soma(filtradosMes(mesAnterior), 'gasto');
    final atualEntr = soma(filtradosMes(mesAtual), 'entrada'); final atualGas = soma(filtradosMes(mesAtual), 'gasto');
    final atualAPagar = filtradosMes(mesAtual).where((e) => e.tipo == 'gasto' && !e.pago).fold(0.0, (s, e) => s + e.valor);
    final saldoMes = atualEntr - atualGas;
    final saldoTotal = soma(todos, 'entrada') - soma(todos, 'gasto');
    final porCategoria = <String, double>{}; for (final e in filtrados.where((x) => x.tipo == 'gasto')) { porCategoria[e.categoria] = (porCategoria[e.categoria] ?? 0) + e.valor; }
    final porPagamento = <String, double>{}; for (final e in filtrados.where((x) => x.tipo == 'gasto')) { porPagamento[e.pagamento] = (porPagamento[e.pagamento] ?? 0) + e.valor; }
    final maxCat = porCategoria.values.isEmpty ? 1 : porCategoria.values.reduce((a, b) => a > b ? a : b);

    return Scaffold(
      appBar: AppBar(title: const Text('Orçamento'), actions: [
        IconButton(icon: Icon(widget.noturno ? Icons.light_mode : Icons.dark_mode), onPressed: () => widget.onTema(!widget.noturno)),
      ]),
      body: Stack(children: [
        Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SegmentedButton<bool>(
              segments: const [ButtonSegment(value: true, label: Text('🤖 Assistente'), icon: Icon(Icons.smart_toy)), ButtonSegment(value: false, label: Text('Aplicativo'), icon: Icon(Icons.check))],
              selected: {modoAssistente},
              onSelectionChanged: (s) => setState(() => modoAssistente = s.first),
            ),
          ),
          if (modoAssistente)
            Container(margin: const EdgeInsets.symmetric(horizontal: 12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(16)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🤖 Assistente - Escreva como fala', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(controller: textoCtrl, decoration: InputDecoration(hintText: 'Ex: almoço 35 ontem cartão', border: const OutlineInputBorder(), filled: true, suffixIcon: IconButton(icon: const Icon(Icons.send), onPressed: () => _lancarNatural(textoCtrl.text))), onSubmitted: _lancarNatural),
            ])),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => mesAtual = DateTime(mesAtual.year, mesAtual.month - 1, 1))),
            Text(nomeMes(mesAtual), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => mesAtual = DateTime(mesAtual.year, mesAtual.month + 1, 1))),
          ])),
          const Text('Saldo do mês'),
          Text(fmtV(saldoMes), style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: saldoMes < 0 ? Colors.red : Colors.green)),
          Text('Saldo total: ${fmtV(saldoTotal)}'),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            Text('Entradas\n${fmtV(atualEntr)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.green)),
            Text('Gastos\n${fmtV(atualGas)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
            Text('A pagar\n${fmtV(atualAPagar)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.orange)),
          ]),
          const SizedBox(height: 10),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
            Expanded(child: ElevatedButton.icon(onPressed: () => _abrirForm(tipoPadrao: 'entrada'), icon: const Icon(Icons.add), label: const Text('Entrada'))),
            const SizedBox(width: 8),
            Expanded(child: ElevatedButton.icon(onPressed: () => _abrirForm(tipoPadrao: 'gasto'), icon: const Icon(Icons.remove), label: const Text('Gasto'))),
          ])),
          const SizedBox(height: 8),
          SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
            for (var i = 0; i < 4; i++)
              Padding(padding: const EdgeInsets.only(right: 18), child: GestureDetector(onTap: () => setState(() => aba = i), child: Text(['Lançamentos','Resumos','Comparar','Fixas'][i], style: TextStyle(fontSize: 16, fontWeight: aba == i ? FontWeight.bold : FontWeight.normal, color: aba == i ? Theme.of(context).colorScheme.primary : null)))),
          ])),
          Expanded(child: aba == 0 ? Column(children: [
            Padding(padding: const EdgeInsets.all(12), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar...', border: OutlineInputBorder()), onChanged: (v) => setState(() => busca = v))),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              FilterChip(label: const Text('Todos'), selected: filtroTipo == 'todos', onSelected: (_) => setState(() => filtroTipo = 'todos')),
              const SizedBox(width: 6),
              FilterChip(label: const Text('Entradas'), selected: filtroTipo == 'entrada', onSelected: (_) => setState(() => filtroTipo = 'entrada')),
              const SizedBox(width: 6),
              FilterChip(label: const Text('Gastos'), selected: filtroTipo == 'gasto', onSelected: (_) => setState(() => filtroTipo = 'gasto')),
            ]),
            Expanded(child: filtrados.isEmpty ? const Center(child: Text('Nenhum lançamento neste mês')) : ListView.builder(itemCount: filtrados.length, itemBuilder: (_, i) => GestureDetector(onTap: () => _abrirForm(editar: filtrados[i]), child: _item(filtrados[i])))),
          ]) : aba == 1 ? SingleChildScrollView(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('📊 Gastos por categoria', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            if (porCategoria.isEmpty) const Text('Sem gastos neste mês'),
            ...porCategoria.entries.map((e) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(e.key), Text(fmtV(e.value))]), const SizedBox(height: 4), LinearProgressIndicator(value: e.value / maxCat, minHeight: 14, borderRadius: BorderRadius.circular(8))]))),
            const SizedBox(height: 16),
            const Text('💳 Gastos por forma de pagamento', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ...porPagamento.entries.map((e) => ListTile(title: Text(e.key), trailing: Text(fmtV(e.value), style: const TextStyle(fontWeight: FontWeight.bold)))),
          ])) : aba == 2 ? SingleChildScrollView(padding: const EdgeInsets.all(12), child: Column(children: [
            Text('Comparando ${nomeMes(mesAnterior)} x ${nomeMes(mesAtual)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 12),
            Card(child: ListTile(title: const Text('Entradas'), subtitle: Text('${nomeMes(mesAnterior)}: ${fmtV(antEntr)}'), trailing: Text(fmtV(atualEntr), style: const TextStyle(fontWeight: FontWeight.bold)))),
            Card(child: ListTile(title: const Text('Gastos'), subtitle: Text('${nomeMes(mesAnterior)}: ${fmtV(antGas)}'), trailing: Text(fmtV(atualGas), style: const TextStyle(fontWeight: FontWeight.bold)))),
            const SizedBox(height: 12),
            Text(atualGas > antGas ? '⚠️ Você gastou ${fmtV(atualGas - antGas)} A MAIS que mês passado' : '✅ Você gastou ${fmtV(antGas - atualGas)} A MENOS que mês passado', textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
          ])) : Column(children: [
  Padding(
    padding: const EdgeInsets.all(12),
    child: SizedBox(width: double.infinity, child: ElevatedButton.icon(onPressed: () => _abrirFormFixa(), icon: const Icon(Icons.add), label: const Text('Nova fixa'))),
  ),
  Expanded(
    child: fixas.isEmpty
      ? const Center(child: Text('Nenhuma conta fixa.\nToque em Nova fixa para criar.'))
      : ListView.builder(
          itemCount: fixas.length,
          itemBuilder: (_, i) {
            final f = fixas[i];
            return ListTile(
              title: Text('${f.descricao} - todo dia ${f.diaVencimento}'),
              subtitle: Text('${f.categoria} - ${f.pagamento}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(fmtV(f.valor)),
                  IconButton(
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () {
                      setState(() { fixas.remove(f); todos.removeWhere((e) => e.fixa && e.descricao == f.descricao); });
                      _salvar(); _salvarFixas();
                    },
                  ),
                ],
              ),
              onTap: () => _abrirFormFixa(editar: f),
            );
          },
        ),
  ),
])),
]),
        Positioned(right: 16, bottom: 16, child: FloatingActionButton(onPressed: () => _abrirForm(), child: const Icon(Icons.add))),
      ]),
    );
  }
}
