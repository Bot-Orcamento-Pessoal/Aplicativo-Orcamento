part of 'main.dart';

// botão "Adiar 10 min" tocado com o app fechado
@pragma('vm:entry-point')
void notificacaoSegundoPlano(NotificationResponse r) {
  if (r.actionId == 'adiar') Notificacoes.adiar(r);
}

// =====================================================
//  AUXILIARES DE DATA (agenda)
// =====================================================

const List<String> _nomesMeses = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];
const List<String> _diasCurtos = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];
const List<String> _diasLongos = ['Segunda-feira', 'Terça-feira', 'Quarta-feira', 'Quinta-feira', 'Sexta-feira', 'Sábado', 'Domingo'];

String _two(int n) => n.toString().padLeft(2, '0');
String _dd(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';
String _ddmm(DateTime d) => '${_two(d.day)}/${_two(d.month)}';
String _hhmm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
String _chaveDia(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
bool _mesmoDia(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
String _nomeMesAno(DateTime d) => '${_nomesMeses[d.month - 1]} ${d.year}';
String _diaSemanaCurto(DateTime d) => _diasCurtos[d.weekday - 1];

// Ex: 1440 -> "1 dia antes", 60 -> "1 hora antes", 0 -> "na hora"
String _textoAntes(int m) {
  if (m == 0) return 'na hora';
  String un(int n, String s, String p) => '$n ${n == 1 ? s : p}';
  if (m % 10080 == 0) return '${un(m ~/ 10080, 'semana', 'semanas')} antes';
  if (m % 1440 == 0) return '${un(m ~/ 1440, 'dia', 'dias')} antes';
  if (m % 60 == 0) return '${un(m ~/ 60, 'hora', 'horas')} antes';
  return '$m min antes';
}

// =====================================================
//  MODELOS: AGENDA E NOTAS
// =====================================================

class Compromisso {
  String id;
  int nid; // número usado para identificar as notificações deste compromisso
  String titulo;
  String detalhes;
  String inicio; // data e hora (ISO)
  bool temHora; // false = compromisso de dia inteiro (usa 09:00 como base)
  List<int> lembretes; // minutos antes (0 = na hora)
  bool ehLembrete; // true = é um lembrete ("me lembre de..."), não um compromisso

  Compromisso({
    required this.id,
    required this.nid,
    required this.titulo,
    this.detalhes = '',
    required this.inicio,
    this.temHora = true,
    List<int>? lembretes,
    this.ehLembrete = false,
  }) : lembretes = lembretes ?? [0];

  DateTime get quando => DateTime.tryParse(inicio) ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'nid': nid,
        'titulo': titulo,
        'detalhes': detalhes,
        'inicio': inicio,
        'temHora': temHora,
        'lembretes': lembretes,
        'ehLembrete': ehLembrete,
      };

  factory Compromisso.fromJson(Map<String, dynamic> j) => Compromisso(
        id: (j['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
        nid: int.tryParse((j['nid'] ?? 0).toString()) ?? 0,
        titulo: (j['titulo'] ?? '').toString(),
        detalhes: (j['detalhes'] ?? '').toString(),
        inicio: (j['inicio'] ?? DateTime.now().toIso8601String()).toString(),
        temHora: j['temHora'] != false,
        lembretes: (j['lembretes'] is List) ? (j['lembretes'] as List).map((e) => int.tryParse(e.toString()) ?? 0).toList() : <int>[0],
        ehLembrete: j['ehLembrete'] == true,
      );
}

// =====================================================
//  NOTIFICAÇÕES (lembretes no celular, mesmo com o app fechado)
// =====================================================

class Notificacoes {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  static bool pronto = false;

  static Future<void> iniciar() async {
    try {
      tzdata.initializeTimeZones();
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      await _plugin.initialize(
        settings: const InitializationSettings(android: android),
        onDidReceiveNotificationResponse: _aoReceberResposta,
        onDidReceiveBackgroundNotificationResponse: notificacaoSegundoPlano,
      );
      pronto = true;
    } catch (_) {
      pronto = false;
    }
  }

  // Toque na notificação (app aberto ou abrindo)
  static void _aoReceberResposta(NotificationResponse r) {
    if (r.actionId == 'adiar') {
      adiar(r);
      return;
    }
    try {
      final j = jsonDecode(r.payload ?? '{}') as Map;
      final destino = (j['p'] ?? '').toString();
      if (destino.isNotEmpty) toqueNotificacao.value = '$destino#${DateTime.now().microsecondsSinceEpoch}';
    } catch (_) {}
  }

  // Botão "Adiar 10 min": repete o aviso daqui a 10 minutos
  static Future<void> adiar(NotificationResponse r) async {
    try {
      final j = jsonDecode(r.payload ?? '{}') as Map;
      final b = (j['b'] ?? '').toString();
      pronto = true;
      await agendar(
        id: 1900000000 + ((r.id ?? 0) % 100000000),
        titulo: (j['t'] ?? 'Lembrete').toString(),
        corpo: b.startsWith('⏰') ? b : '⏰ $b',
        quando: DateTime.now().add(const Duration(minutes: 10)),
        destino: (j['p'] ?? '').toString(),
      );
    } catch (_) {}
  }

  // Se o app foi aberto tocando numa notificação, diz para onde ir
  static Future<String?> destinoDeAbertura() async {
    try {
      final det = await _plugin.getNotificationAppLaunchDetails();
      if (det != null && det.didNotificationLaunchApp) {
        final j = jsonDecode(det.notificationResponse?.payload ?? '{}') as Map;
        return (j['p'] ?? '').toString();
      }
    } catch (_) {}
    return null;
  }

  // Pede permissão para mostrar notificações (Android 13 ou mais novo)
  static Future<bool> pedirPermissao() async {
    if (!pronto) return false;
    try {
      final a = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final ok = await a?.requestNotificationsPermission();
      return ok ?? true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> agendar({
    required int id,
    required String titulo,
    required String corpo,
    required DateTime quando,
    String destino = '', // para onde ir ao tocar (ex: 'c:2026-12-25')
    bool acoes = true, // mostra o botão "Adiar 10 min"
    bool expandir = false, // texto longo (várias linhas)
  }) async {
    if (!pronto) return;
    if (!quando.isAfter(DateTime.now())) return;
    // mesmo instante de tempo, escrito em UTC (assim não precisa descobrir o fuso do aparelho)
    final data = tz.TZDateTime.from(quando, tz.UTC);
    final detalhes = NotificationDetails(
      android: AndroidNotificationDetails(
        'agenda_lembretes',
        'Lembretes da agenda',
        channelDescription: 'Avisos dos seus compromissos',
        importance: Importance.max,
        priority: Priority.high,
        styleInformation: expandir ? BigTextStyleInformation(corpo) : null,
        actions: acoes ? const <AndroidNotificationAction>[AndroidNotificationAction('adiar', 'Adiar 10 min')] : null,
      ),
    );
    final payload = jsonEncode({'t': titulo, 'b': corpo, 'p': destino});
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: titulo,
        body: corpo,
        scheduledDate: data,
        notificationDetails: detalhes,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        payload: payload,
      );
    } catch (_) {
      // se o aparelho não permitir horário exato, agenda do jeito aproximado
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: titulo,
          body: corpo,
          scheduledDate: data,
          notificationDetails: detalhes,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: payload,
        );
      } catch (_) {}
    }
  }

  static Future<void> cancelarDe(int nid) async {
    if (!pronto) return;
    for (var i = 0; i < 10; i++) {
      try {
        await _plugin.cancel(id: nid * 10 + i);
      } catch (_) {}
    }
  }

  static Future<void> cancelarIds(Iterable<int> ids) async {
    if (!pronto) return;
    for (final id in ids) {
      try {
        await _plugin.cancel(id: id);
      } catch (_) {}
    }
  }

  static Future<void> cancelarTudo() async {
    if (!pronto) return;
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }
}

// =====================================================
//  ABA AGENDA (calendário + assistente de agendamento)
// =====================================================

class _PedidoAgenda {
  final String? erro;
  final String titulo;
  final DateTime quando;
  final bool temHora;
  final List<int> lembretes;
  final bool informouLembrete;
  final bool anoAssumido;
  final bool ehLembrete;
  _PedidoAgenda({
    this.erro,
    this.titulo = '',
    DateTime? quando,
    this.temHora = true,
    this.lembretes = const [0],
    this.informouLembrete = false,
    this.anoAssumido = false,
    this.ehLembrete = false,
  }) : quando = quando ?? DateTime.now();
}

class TelaAgenda extends StatefulWidget {
  final Function(bool) onTema;
  final bool noturno;
  final VoidCallback? onAbrirOrcamento;
  const TelaAgenda({super.key, required this.onTema, required this.noturno, this.onAbrirOrcamento});
  @override
  State<TelaAgenda> createState() => _TelaAgendaState();
}

class _TelaAgendaState extends State<TelaAgenda> {
  List<Compromisso> itens = [];
  List<ContaFixa> contas = []; // despesas fixas (vêm do Orçamento)
  bool mesAberto = false; // false = só a semana; true = mês inteiro
  bool resumoAtivo = false;
  int resumoHora = 420; // 07:00
  bool _resumoOcupado = false;
  bool _resumoPendente = false;
  int proxNid = 1;
  DateTime mesVisivel = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime diaSel = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);
  final textoCtrl = TextEditingController();
  String resposta =
      '🤖 Oi! Escreva o compromisso como você fala.\n\nEx: Marcar reunião dia 25/12 às 11h, me lembre um dia antes e uma hora antes\n\nTambém dá para perguntar "o que tenho amanhã?" ou tocar num dia do calendário.';

  static const Map<String, int> _numPalavras = {
    'um': 1, 'uma': 1, 'dois': 2, 'duas': 2, 'tres': 3, 'quatro': 4, 'cinco': 5,
    'seis': 6, 'sete': 7, 'oito': 8, 'nove': 9, 'dez': 10,
  };
  static const Map<String, int> _mesesPorNome = {
    'janeiro': 1, 'fevereiro': 2, 'marco': 3, 'abril': 4, 'maio': 5, 'junho': 6,
    'julho': 7, 'agosto': 8, 'setembro': 9, 'outubro': 10, 'novembro': 11, 'dezembro': 12,
  };
  static const Map<String, int> _semanaPorNome = {
    'segunda': 1, 'terca': 2, 'quarta': 3, 'quinta': 4, 'sexta': 5, 'sabado': 6, 'domingo': 7,
  };

  @override
  void initState() {
    super.initState();
    orcamentoMudou.addListener(_recarregarContas);
    toqueNotificacao.addListener(_aoToqueAgenda);
    dadosRestaurados.addListener(_carregar);
    _carregar();
  }

  @override
  void dispose() {
    orcamentoMudou.removeListener(_recarregarContas);
    toqueNotificacao.removeListener(_aoToqueAgenda);
    dadosRestaurados.removeListener(_carregar);
    textoCtrl.dispose();
    super.dispose();
  }

  // ---------- SALVAR / CARREGAR ----------

  Future<void> _carregar() async {
    final p = await SharedPreferences.getInstance();
    itens = <Compromisso>[];
    try {
      final s = p.getString('agenda');
      if (s != null) {
        itens = (jsonDecode(s) as List).map((e) => Compromisso.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (_) {}
    proxNid = p.getInt('agenda_prox_id') ?? 1;
    resumoAtivo = p.getBool('resumo_ativo') ?? false;
    resumoHora = p.getInt('resumo_hora') ?? 420;
    for (final c in itens) {
      if (c.nid >= proxNid) proxNid = c.nid + 1;
    }
    for (final c in itens) {
      if (c.nid <= 0) {
        c.nid = proxNid;
        proxNid++;
      }
    }
    if (mounted) setState(() {});
    await _salvar();
    await _recarregarContas();
    await Notificacoes.pedirPermissao();
    await _reagendarTudo();
  }

  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('agenda', jsonEncode(itens.map((e) => e.toJson()).toList()));
    await p.setInt('agenda_prox_id', proxNid);
    _agendarResumos();
  }

  // ---------- CONTAS A PAGAR (vêm da aba Orçamento) ----------

  Future<void> _recarregarContas() async {
    final p = await SharedPreferences.getInstance();
    var ls = <Lancamento>[];
    var fs = <Fixa>[];
    try {
      final s = p.getString('lancamentos');
      if (s != null) ls = (jsonDecode(s) as List).map((e) => Lancamento.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {}
    try {
      final s = p.getString('fixas');
      if (s != null) fs = (jsonDecode(s) as List).map((e) => Fixa.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {}
    if (!mounted) return;
    setState(() => contas = _contasDasFixas(fs, ls, mesesAFrente: 12));
    _agendarResumos();
  }

  Widget _tileConta(ContaFixa c, {bool mostrarData = false}) {
    final h = DateTime.now();
    final hojeD = DateTime(h.year, h.month, h.day);
    String status;
    Color cor;
    if (c.pago) {
      status = 'PAGO';
      cor = Colors.green;
    } else if (c.venc.isBefore(hojeD)) {
      status = 'atrasada';
      cor = Colors.red;
    } else if (c.venc == hojeD) {
      status = 'vence hoje';
      cor = Colors.orange.shade800;
    } else {
      status = 'a pagar';
      cor = Colors.orange.shade800;
    }
    final dataTxt = mostrarData ? '${_diaSemanaCurto(c.venc)}, ${_ddmm(c.venc)} • ' : '';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(c.pago ? Icons.check_circle : Icons.receipt_long, color: cor),
        title: Text(c.descricao),
        subtitle: Text('$dataTxt${_fmtReais(c.valor)}${c.estimado ? ' (estimado)' : ''}'),
        trailing: Text(status, style: TextStyle(color: cor, fontWeight: FontWeight.bold)),
        onTap: () {
          if (mostrarData) {
            setState(() {
              mesVisivel = DateTime(c.venc.year, c.venc.month, 1);
              diaSel = c.venc;
            });
          } else {
            _aviso('Para pagar ou desfazer, use a aba Orçamento (modo Aplicativo > Lançamentos)');
            widget.onAbrirOrcamento?.call();
          }
        },
      ),
    );
  }

  Widget _legenda() {
    Widget item(Color c, String t) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Text(t, style: const TextStyle(fontSize: 11)),
          ],
        );
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 12,
        children: [
          item(Colors.orange.shade400, 'compromisso'),
          item(Colors.red.shade300, 'conta a pagar'),
          item(Colors.green.shade300, 'conta paga'),
        ],
      ),
    );
  }

  // ---------- TOQUE NA NOTIFICAÇÃO ----------

  void _aoToqueAgenda() {
    if (!mounted) return;
    final d = toqueNotificacao.value.split('#').first;
    if (!d.startsWith('c:')) return;
    final dt = DateTime.tryParse(d.substring(2));
    if (dt == null) return;
    setState(() {
      mesVisivel = DateTime(dt.year, dt.month, 1);
      diaSel = DateTime(dt.year, dt.month, dt.day);
    });
  }

  // ---------- RESUMO DA MANHÃ ----------

  Future<void> _agendarResumos() async {
    if (_resumoOcupado) {
      _resumoPendente = true;
      return;
    }
    _resumoOcupado = true;
    try {
      do {
        _resumoPendente = false;
        await Notificacoes.cancelarIds([for (var i = 0; i < 14; i++) 1800000000 + i]);
        if (!resumoAtivo) continue;
        final agora = DateTime.now();
        for (var i = 0; i < 14; i++) {
          final dia = DateTime(agora.year, agora.month, agora.day + i);
          final quando = DateTime(dia.year, dia.month, dia.day, resumoHora ~/ 60, resumoHora % 60);
          if (!quando.isAfter(agora)) continue;
          final comps = itens.where((c) => _mesmoDia(c.quando, dia)).toList();
          comps.sort((a, b) => a.inicio.compareTo(b.inicio));
          final cts = contas.where((c) => !c.pago && _mesmoDia(c.venc, dia)).toList();
          final total = comps.length + cts.length;
          if (total == 0) continue;
          final linhas = <String>[
            for (final c in comps) '${c.temHora ? _hhmm(c.quando) : 'Dia todo'} ${c.titulo}',
            for (final c in cts) '💸 ${c.descricao} vence hoje (${_fmtReais(c.valor)})',
          ];
          await Notificacoes.agendar(
            id: 1800000000 + i,
            titulo: '☀️ Bom dia! Hoje você tem $total item(ns)',
            corpo: linhas.join('\n'),
            quando: quando,
            destino: 'c:${_chaveDia(dia)}',
            expandir: true,
            acoes: false,
          );
        }
      } while (_resumoPendente);
    } finally {
      _resumoOcupado = false;
    }
  }

  void _abrirResumo() {
    bool ativo = resumoAtivo;
    int hora = resumoHora;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => AlertDialog(
          title: const Text('☀️ Resumo da manhã'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Avisar todo dia de manhã'),
                subtitle: const Text('Compromissos e contas que vencem no dia (só nos dias que tiverem algo).'),
                value: ativo,
                onChanged: (v) {
                  setM(() => ativo = v);
                  if (v) Notificacoes.pedirPermissao();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Horário: ${_two(hora ~/ 60)}:${_two(hora % 60)}'),
                trailing: const Icon(Icons.access_time),
                onTap: () async {
                  final p = await showTimePicker(context: ctx, initialTime: TimeOfDay(hour: hora ~/ 60, minute: hora % 60));
                  if (p != null) setM(() => hora = p.hour * 60 + p.minute);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            TextButton(
              onPressed: () async {
                final p = await SharedPreferences.getInstance();
                await p.setBool('resumo_ativo', ativo);
                await p.setInt('resumo_hora', hora);
                if (mounted) {
                  setState(() {
                    resumoAtivo = ativo;
                    resumoHora = hora;
                  });
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _agendarResumos();
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- REMARCAR / CANCELAR PELO ASSISTENTE ----------

  // Acha os compromissos futuros citados na frase (pelo nome e, se tiver, pela data)
  List<Compromisso> _acharAlvos(String esquerda) {
    var ts = _semAcento(esquerda.toLowerCase());
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    DateTime? dia;
    final mDma = RegExp(r'(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?').firstMatch(ts);
    if (mDma != null) {
      var a = hoje.year;
      if (mDma.group(3) != null) {
        a = int.parse(mDma.group(3)!);
        if (a < 100) a += 2000;
      }
      dia = DateTime(a, int.parse(mDma.group(2)!), int.parse(mDma.group(1)!));
      ts = ts.replaceRange(mDma.start, mDma.end, ' ');
    } else if (RegExp(r'\bamanha\b').hasMatch(ts)) {
      dia = DateTime(hoje.year, hoje.month, hoje.day + 1);
      ts = ts.replaceAll('amanha', ' ');
    } else if (RegExp(r'\bhoje\b').hasMatch(ts)) {
      dia = hoje;
      ts = ts.replaceAll('hoje', ' ');
    }
    const ignorar = <String>{
      'cancelar', 'cancele', 'desmarcar', 'desmarque', 'apagar', 'apague', 'excluir', 'exclua', 'remover', 'remova',
      'remarcar', 'remarque', 'reagendar', 'reagende', 'mudar', 'mude', 'trocar', 'troque', 'adiar', 'adie',
      'transferir', 'transfira', 'compromisso', 'evento', 'marcado', 'marcada', 'agendado', 'agendada',
      'dia', 'das', 'dos', 'nas', 'nos', 'que',
    };
    final tokens = ts.split(RegExp(r'[^a-z0-9]+')).where((w) => w.length >= 3 && !ignorar.contains(w)).toList();
    final diaFiltro = dia;
    final lista = itens.where((c) {
      if (c.quando.isBefore(hoje)) return false;
      if (diaFiltro != null && !_mesmoDia(c.quando, diaFiltro)) return false;
      final nome = _semAcento(c.titulo.toLowerCase());
      return tokens.every((t) => nome.contains(t));
    }).toList();
    lista.sort((a, b) => a.inicio.compareTo(b.inicio));
    return lista;
  }

  String _cancelarOuRemarcar(String texto, bool cancelar) {
    var esquerda = texto;
    var direita = '';
    if (!cancelar) {
      final m = RegExp(r'\s(?:para|pra|pro)\s').firstMatch(_semAcento(texto.toLowerCase()));
      if (m == null) return '🤖 Diga assim: remarcar reunião para dia 28 às 15h';
      esquerda = texto.substring(0, m.start);
      direita = texto.substring(m.end);
    }
    final alvos = _acharAlvos(esquerda);
    if (alvos.isEmpty) return '🤖 Não achei esse compromisso. Toque no dia no calendário para ver os que existem.';
    if (alvos.length > 1) {
      final b = StringBuffer('🤖 Achei ${alvos.length} compromissos parecidos. Diga a data também:');
      for (final c in alvos.take(5)) {
        b.write('\n• ${c.titulo} — ${_ddmm(c.quando)}${c.temHora ? ' ${_hhmm(c.quando)}' : ''}');
      }
      b.write('\nEx: ${cancelar ? 'cancelar' : 'remarcar'} ${alvos.first.titulo.toLowerCase()} dia ${_ddmm(alvos.first.quando)}${cancelar ? '' : ' para ...'}');
      return b.toString();
    }
    final c = alvos.first;
    if (cancelar) {
      _excluir(c);
      return '🗑️ Cancelado: ${c.titulo} (${_dd(c.quando)})';
    }
    final p = _interpretar(direita, dataPadrao: DateTime(c.quando.year, c.quando.month, c.quando.day));
    if (p.erro != null) return p.erro!;
    final q = p.quando;
    final manterHora = !p.temHora && c.temHora;
    final novo = manterHora ? DateTime(q.year, q.month, q.day, c.quando.hour, c.quando.minute) : q;
    setState(() {
      c.inicio = novo.toIso8601String();
      c.temHora = p.temHora || c.temHora;
      if (p.informouLembrete) c.lembretes = p.lembretes;
      mesVisivel = DateTime(novo.year, novo.month, 1);
      diaSel = DateTime(novo.year, novo.month, novo.day);
    });
    _salvar();
    _agendarNotifs(c);
    return '🔁 Remarcado!\n📌 ${c.titulo}\n🗓️ ${_diaSemanaCurto(novo)}, ${_dd(novo)}${c.temHora ? ' às ${_hhmm(novo)}' : ' (dia todo)'}';
  }


  // ---------- NOTIFICAÇÕES ----------

  String _corpoLembrete(Compromisso c, int m) {
    final q = c.quando;
    if (m == 0 && c.ehLembrete) return c.temHora ? 'Lembrete: agora (${_hhmm(q)})' : 'Lembrete: hoje!';
    if (m == 0) return c.temHora ? 'Começa agora (${_hhmm(q)})' : 'É hoje!';
    return '${_textoAntes(m)} — ${_ddmm(q)}${c.temHora ? ' às ${_hhmm(q)}' : ''}';
  }

  Future<void> _agendarNotifs(Compromisso c, {bool limpar = true}) async {
    if (limpar) await Notificacoes.cancelarDe(c.nid);
    final base = c.quando;
    final lista = [...c.lembretes];
    lista.sort((a, b) => b.compareTo(a));
    for (var i = 0; i < lista.length && i < 10; i++) {
      final m = lista[i];
      await Notificacoes.agendar(
        id: c.nid * 10 + i,
        titulo: c.ehLembrete ? '⏰ ${c.titulo}' : '📅 ${c.titulo}',
        corpo: _corpoLembrete(c, m),
        destino: 'c:${_chaveDia(c.quando)}',
        quando: base.subtract(Duration(minutes: m)),
      );
    }
  }

  Future<void> _reagendarTudo() async {
    for (final c in itens) {
      await _agendarNotifs(c);
    }
  }

  Future<void> _testarNotificacao() async {
    if (!Notificacoes.pronto) {
      _aviso('As notificações não iniciaram neste aparelho');
      return;
    }
    final ok = await Notificacoes.pedirPermissao();
    if (!ok) {
      _aviso('Permita as notificações nas configurações do aparelho (Apps > este app > Notificações)');
      return;
    }
    await Notificacoes.agendar(
      id: 999999999,
      titulo: '🔔 Teste',
      corpo: 'Se você está vendo isso, as notificações funcionam!',
      quando: DateTime.now().add(const Duration(seconds: 10)),
    );
    _aviso('Teste agendado: feche o app e aguarde cerca de 10 segundos');
  }

  void _aviso(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------- ASSISTENTE: ENTENDER A FRASE ----------

  _PedidoAgenda _interpretar(String texto, {DateTime? dataPadrao}) {
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final ts = _semAcento(texto.toLowerCase());
    final base = ts.length == texto.length ? texto : ts;
    var w = ts;
    final cortes = <List<int>>[];
    void riscar(int ini, int fim) {
      cortes.add([ini, fim]);
      w = w.replaceRange(ini, fim, ' ' * (fim - ini));
    }

    // 1) lembretes: "um dia antes e uma hora antes", "30 min antes", "meia hora antes"
    final lembretes = <int>{};
    var informou = false;
    final cadeia = RegExp(r'\b((?:(?:\d+|um|uma|dois|duas|tres|quatro|cinco|seis|sete|oito|nove|dez|meia)\s*(?:semanas?|dias?|horas?|hrs?|h|minutos?|mins?)\s*(?:e\s+|,\s*)?)+)antes');
    final par = RegExp(r'(\d+|um|uma|dois|duas|tres|quatro|cinco|seis|sete|oito|nove|dez|meia)\s*(semanas?|dias?|horas?|hrs?|h|minutos?|mins?)');
    for (final m in cadeia.allMatches(ts).toList()) {
      informou = true;
      for (final p in par.allMatches(m.group(1)!)) {
        final q = p.group(1)!;
        final u = p.group(2)!;
        final n = int.tryParse(q) ?? _numPalavras[q] ?? 0;
        int minutos;
        if (q == 'meia') {
          minutos = 30;
        } else if (u.startsWith('sem')) {
          minutos = n * 10080;
        } else if (u.startsWith('d')) {
          minutos = n * 1440;
        } else if (u.startsWith('h')) {
          minutos = n * 60;
        } else {
          minutos = n;
        }
        if (minutos > 0) lembretes.add(minutos);
      }
      riscar(m.start, m.end);
    }
    final semLemb = RegExp(r'\bsem\s+(?:lembretes?|avisos?|notificacao|notificacoes)\b').firstMatch(w);
    if (semLemb != null) {
      informou = true;
      riscar(semLemb.start, semLemb.end);
    }
    final pref = RegExp(r'\b(?:me\s+)?(?:lembre|lembra|lembrar|lembrete|lembretes|avise|avisa|avisar|notifique|notifica)\b');
    for (final m in pref.allMatches(w).toList()) {
      riscar(m.start, m.end);
    }
    // "me lembre de ligar pro chefe amanhã 15h" = lembrete: avisa só na hora
    final ehLembrete = RegExp(r'\b(?:me\s+)?(?:lembre|lembra|lembrar|avise|avisa|avisar)\s+(?:de|do|da|que|para|pra)\b').hasMatch(ts) || RegExp(r'^\s*lembrete\b').hasMatch(ts);
    if (!informou && !ehLembrete) {
      lembretes.addAll([1440, 60]);
    }
    lembretes.add(0);
    final lembs = lembretes.toList();
    lembs.sort();

    // 2) data
    DateTime? data;
    int? alvoSemana;
    var proximo = false;
    var anoAssumido = false;
    String? erro;

    final mDma = RegExp(r'(?:\bdia\s+)?\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?').firstMatch(w);
    final mMes = RegExp(r'(?:\bdia\s+)?\b(\d{1,2})\s+de\s+(janeiro|fevereiro|marco|abril|maio|junho|julho|agosto|setembro|outubro|novembro|dezembro)(?:\s+de\s+(\d{4}))?').firstMatch(w);
    final mDaqui = RegExp(r'\bdaqui\s+a\s+(\d+|um|uma|dois|duas|tres|quatro|cinco|seis|sete)\s+(dias?|semanas?)\b').firstMatch(w);
    final mDepois = RegExp(r'\bdepois\s+de\s+amanha\b').firstMatch(w);
    final mAmanha = RegExp(r'\bamanha\b').firstMatch(w);
    final mHoje = RegExp(r'\bhoje\b').firstMatch(w);
    final mSemana = RegExp(r'(?:\b(?:proxima|proximo)\s+)?\b(domingo|segunda|terca|quarta|quinta|sexta|sabado)(?:-feira|\s+feira)?(?:\s+que\s+vem)?\b').firstMatch(w);
    final mDia = RegExp(r'\bdia\s+(\d{1,2})\b').firstMatch(w);

    if (mDma != null) {
      final dia = int.parse(mDma.group(1)!);
      final mes = int.parse(mDma.group(2)!);
      int? ano;
      if (mDma.group(3) != null) {
        ano = int.parse(mDma.group(3)!);
        if (ano < 100) ano += 2000;
      }
      riscar(mDma.start, mDma.end);
      if (mes < 1 || mes > 12 || dia < 1 || dia > 31) {
        erro = 'Essa data não existe. Tente assim: dia 25/12 às 11h';
      } else {
        var a = ano ?? hoje.year;
        var d = DateTime(a, mes, dia);
        if (d.month != mes) {
          erro = 'Essa data não existe. Tente assim: dia 25/12 às 11h';
        } else {
          if (ano == null && d.isBefore(hoje)) {
            a += 1;
            d = DateTime(a, mes, dia);
            anoAssumido = true;
            if (d.month != mes) erro = 'Essa data não existe no ano que vem.';
          }
          data = d;
        }
      }
    } else if (mMes != null) {
      final dia = int.parse(mMes.group(1)!);
      final mes = _mesesPorNome[mMes.group(2)!]!;
      final ano = mMes.group(3) != null ? int.parse(mMes.group(3)!) : null;
      riscar(mMes.start, mMes.end);
      var a = ano ?? hoje.year;
      var d = DateTime(a, mes, dia);
      if (dia < 1 || dia > 31 || d.month != mes) {
        erro = 'Essa data não existe. Tente assim: dia 25 de dezembro';
      } else {
        if (ano == null && d.isBefore(hoje)) {
          a += 1;
          d = DateTime(a, mes, dia);
          anoAssumido = true;
        }
        data = d;
      }
    } else if (mDaqui != null) {
      final q = mDaqui.group(1)!;
      final n = int.tryParse(q) ?? _numPalavras[q] ?? 1;
      final mult = mDaqui.group(2)!.startsWith('s') ? 7 : 1;
      riscar(mDaqui.start, mDaqui.end);
      data = DateTime(hoje.year, hoje.month, hoje.day + n * mult);
    } else if (mDepois != null) {
      riscar(mDepois.start, mDepois.end);
      data = DateTime(hoje.year, hoje.month, hoje.day + 2);
    } else if (mAmanha != null) {
      riscar(mAmanha.start, mAmanha.end);
      data = DateTime(hoje.year, hoje.month, hoje.day + 1);
    } else if (mHoje != null) {
      riscar(mHoje.start, mHoje.end);
      data = hoje;
    } else if (mSemana != null) {
      alvoSemana = _semanaPorNome[mSemana.group(1)!];
      final g = mSemana.group(0)!;
      proximo = g.contains('proxim') || g.contains('que vem');
      riscar(mSemana.start, mSemana.end);
    } else if (mDia != null) {
      final n = int.parse(mDia.group(1)!);
      riscar(mDia.start, mDia.end);
      var mesC = hoje.month;
      var anoC = hoje.year;
      if (n < hoje.day) {
        mesC++;
        if (mesC > 12) {
          mesC = 1;
          anoC++;
        }
      }
      final d = DateTime(anoC, mesC, n);
      if (n < 1 || n > 31 || d.month != mesC) {
        erro = 'Esse dia não existe nesse mês. Tente com a data completa: 25/12';
      } else {
        data = d;
      }
    }

    // 3) hora
    int? hh;
    var mm = 0;
    final reHM = RegExp(r'(?:\bas\s+)?\b(\d{1,2})(?::|h)(\d{2})?(?!\d)');
    final reHoras = RegExp(r'(?:\bas\s+)?\b(\d{1,2})\s*(?:horas?|hrs?)\b');
    final reAs = RegExp(r'\bas\s+(\d{1,2})\b');
    final reMeioDia = RegExp(r'\bmeio[\s-]?dia\b');
    final reMeiaNoite = RegExp(r'\bmeia[\s-]?noite\b');
    final m1 = reHM.firstMatch(w);
    if (m1 != null) {
      final h = int.parse(m1.group(1)!);
      final mi = m1.group(2) != null ? int.parse(m1.group(2)!) : 0;
      if (h <= 23 && mi <= 59) {
        hh = h;
        mm = mi;
        riscar(m1.start, m1.end);
      }
    }
    if (hh == null) {
      final m2 = reHoras.firstMatch(w);
      if (m2 != null) {
        final h = int.parse(m2.group(1)!);
        if (h <= 23) {
          hh = h;
          riscar(m2.start, m2.end);
        }
      }
    }
    if (hh == null) {
      final m3 = reAs.firstMatch(w);
      if (m3 != null) {
        final h = int.parse(m3.group(1)!);
        if (h <= 23) {
          hh = h;
          riscar(m3.start, m3.end);
        }
      }
    }
    if (hh == null) {
      final m4 = reMeioDia.firstMatch(w);
      if (m4 != null) {
        hh = 12;
        riscar(m4.start, m4.end);
      }
    }
    if (hh == null) {
      final m5 = reMeiaNoite.firstMatch(w);
      if (m5 != null) {
        hh = 0;
        riscar(m5.start, m5.end);
      }
    }
    var horaFinal = hh ?? 9;
    if (hh != null) {
      final per = RegExp(r'\b(?:da\s+|de\s+|a\s+)?(manha|tarde|noite|madrugada)\b').firstMatch(w);
      if (per != null) {
        final p = per.group(1)!;
        if ((p == 'tarde' || p == 'noite') && horaFinal < 12) horaFinal += 12;
        riscar(per.start, per.end);
      }
    }
    final temHora = hh != null;

    // dia da semana: acha a próxima data
    if (data == null && alvoSemana != null) {
      var ahead = (alvoSemana - hoje.weekday + 7) % 7;
      if (ahead == 0) {
        final hojeValido = !proximo && temHora && DateTime(hoje.year, hoje.month, hoje.day, horaFinal, mm).isAfter(agora);
        if (!hojeValido) ahead = 7;
      }
      data = DateTime(hoje.year, hoje.month, hoje.day + ahead);
    }

    if (data == null && dataPadrao != null) data = dataPadrao;
    if (erro != null) return _PedidoAgenda(erro: '🤖 $erro');
    if (data == null) {
      return _PedidoAgenda(erro: '🤖 Não achei a data. Tente assim:\nMarcar reunião dia 25/12 às 11h, me lembre um dia antes');
    }

    // 4) título = o que sobrou da frase
    cortes.sort((a, b) => a[0].compareTo(b[0]));
    final sb = StringBuffer();
    var ult = 0;
    for (final c in cortes) {
      if (c[0] > ult) sb.write(base.substring(ult, c[0]));
      sb.write(' ');
      if (c[1] > ult) ult = c[1];
    }
    if (ult < base.length) sb.write(base.substring(ult));
    final palavras = sb.toString().split(RegExp(r'[\s,;.!?:]+')).where((x) => x.isNotEmpty).toList();
    const iniciais = <String>{
      'marcar', 'marque', 'marca', 'agendar', 'agende', 'agenda', 'criar', 'crie', 'cria', 'adicionar', 'adicione',
      'coloca', 'colocar', 'coloque', 'anotar', 'anote', 'tenho', 'preciso', 'quero', 'vou', 'uma', 'um', 'na', 'no',
      'para', 'pra', 'de', 'em', 'que', 'eu', 'me', 'o', 'a',
    };
    const finais = <String>{
      'dia', 'as', 'às', 'a', 'à', 'para', 'pra', 'no', 'na', 'em', 'de', 'do', 'da', 'e', 'me', 'que', 'vem',
      'proxima', 'próxima', 'proximo', 'próximo', 'ate', 'até', 'por', 'favor',
    };
    while (palavras.isNotEmpty && iniciais.contains(palavras.first.toLowerCase())) {
      palavras.removeAt(0);
    }
    while (palavras.isNotEmpty && finais.contains(palavras.last.toLowerCase())) {
      palavras.removeLast();
    }
    var titulo = palavras.join(' ');
    if (titulo.isEmpty) titulo = 'Compromisso';
    titulo = titulo[0].toUpperCase() + titulo.substring(1);

    final quando = DateTime(data.year, data.month, data.day, horaFinal, mm);
    return _PedidoAgenda(
      titulo: titulo,
      quando: quando,
      temHora: temHora,
      lembretes: lembs,
      informouLembrete: informou,
      anoAssumido: anoAssumido,
      ehLembrete: ehLembrete,
    );
  }

  // Perguntas como "o que tenho amanhã?"
  String? _responderConsulta(String texto) {
    final ts = _semAcento(texto.toLowerCase());
    final eh = ts.contains('o que tenho') ||
        ts.contains('o que tem') ||
        ts.contains('minha agenda') ||
        ts.contains('meus compromissos') ||
        ts.contains('quais compromissos') ||
        ts.contains('tenho algo') ||
        ts.contains('tem algo') ||
        ts.contains('proximos compromissos');
    if (!eh) return null;
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    DateTime ini = hoje;
    DateTime fim = DateTime(hoje.year, hoje.month, hoje.day + 7);
    String rotulo = 'Próximos 7 dias';
    var umDia = false;
    final mData = RegExp(r'(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?').firstMatch(ts);
    if (ts.contains('amanha')) {
      ini = DateTime(hoje.year, hoje.month, hoje.day + 1);
      fim = DateTime(hoje.year, hoje.month, hoje.day + 2);
      rotulo = 'Amanhã (${_ddmm(ini)})';
      umDia = true;
    } else if (ts.contains('hoje')) {
      fim = DateTime(hoje.year, hoje.month, hoje.day + 1);
      rotulo = 'Hoje (${_ddmm(ini)})';
      umDia = true;
    } else if (mData != null) {
      final dia = int.parse(mData.group(1)!);
      final mes = int.parse(mData.group(2)!);
      var ano = hoje.year;
      if (mData.group(3) != null) {
        ano = int.parse(mData.group(3)!);
        if (ano < 100) ano += 2000;
      }
      ini = DateTime(ano, mes, dia);
      fim = DateTime(ano, mes, dia + 1);
      rotulo = _dd(ini);
      umDia = true;
    }
    final lista = itens.where((c) => !c.quando.isBefore(ini) && c.quando.isBefore(fim)).toList();
    lista.sort((a, b) => a.inicio.compareTo(b.inicio));
    if (lista.isEmpty) return '🤖 $rotulo: nada marcado. 🎉';
    final b = StringBuffer('📅 $rotulo:');
    for (final c in lista) {
      final q = c.quando;
      final hora = c.temHora ? _hhmm(q) : 'dia todo';
      b.write('\n• ${umDia ? '' : '${_ddmm(q)} '}$hora — ${c.titulo}');
    }
    return b.toString();
  }

  String _msgAgendado(Compromisso c, _PedidoAgenda p) {
    final q = c.quando;
    final agora = DateTime.now();
    final b = StringBuffer('${c.ehLembrete ? '⏰ Lembrete criado!' : '✅ Agendado!'}\n📌 ${c.titulo}\n🗓️ ${_diaSemanaCurto(q)}, ${_dd(q)}${c.temHora ? ' às ${_hhmm(q)}' : ' (dia todo)'}');
    final lembs = [...c.lembretes];
    lembs.sort((a, b) => b.compareTo(a));
    final ok = lembs.where((m) => q.subtract(Duration(minutes: m)).isAfter(agora)).toList();
    final passou = lembs.where((m) => !q.subtract(Duration(minutes: m)).isAfter(agora)).toList();
    if (ok.isNotEmpty) b.write('\n🔔 Aviso: ${ok.map(_textoAntes).join(' • ')}');
    if (p.informouLembrete && passou.isNotEmpty) {
      b.write('\n⏭️ Não dá mais para avisar: ${passou.map(_textoAntes).join(', ')} (já passou)');
    }
    if (ok.isEmpty) b.write('\n⚠️ Esse horário já passou, então não haverá lembretes.');
    if (p.anoAssumido) b.write('\n📆 Como essa data já passou neste ano, considerei ${q.year}.');
    return b.toString();
  }

  void _enviar(String texto) {
    final t = texto.trim();
    if (t.isEmpty) return;
    textoCtrl.clear();
    FocusScope.of(context).unfocus();
    final ts = _semAcento(t.toLowerCase());

    final consulta = _responderConsulta(t);
    if (consulta != null) {
      setState(() => resposta = consulta);
      return;
    }
    if (RegExp(r'^\s*(cancelar|cancele|desmarcar|desmarque|apagar|apague|excluir|exclua|remover|remova)\b').hasMatch(ts)) {
      final r = _cancelarOuRemarcar(t, true);
      setState(() => resposta = r);
      return;
    }
    if (RegExp(r'^\s*(remarcar|remarque|reagendar|reagende|mudar|mude|trocar|troque|adiar|adie|transferir|transfira)\b').hasMatch(ts)) {
      final r = _cancelarOuRemarcar(t, false);
      setState(() => resposta = r);
      return;
    }

    final p = _interpretar(t);
    if (p.erro != null) {
      setState(() => resposta = p.erro!);
      return;
    }
    final c = Compromisso(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      nid: proxNid,
      titulo: p.titulo,
      inicio: p.quando.toIso8601String(),
      temHora: p.temHora,
      lembretes: p.lembretes,
      ehLembrete: p.ehLembrete,
    );
    proxNid++;
    setState(() {
      itens.add(c);
      mesVisivel = DateTime(p.quando.year, p.quando.month, 1);
      diaSel = DateTime(p.quando.year, p.quando.month, p.quando.day);
      resposta = _msgAgendado(c, p);
    });
    _salvar();
    _agendarNotifs(c);
  }

  // ---------- AÇÕES ----------

  void _mudarMes(int delta) {
    setState(() => mesVisivel = DateTime(mesVisivel.year, mesVisivel.month + delta, 1));
  }

  void _irParaHoje() {
    final h = DateTime.now();
    setState(() {
      mesVisivel = DateTime(h.year, h.month, 1);
      diaSel = DateTime(h.year, h.month, h.day);
    });
  }

  void _tocarDia(DateTime dia) {
    if (_mesmoDia(dia, diaSel)) {
      _abrirForm(dia: dia);
    } else {
      setState(() => diaSel = dia);
    }
  }

  void _excluir(Compromisso c) {
    final i = itens.indexOf(c);
    if (i < 0) return;
    setState(() => itens.removeAt(i));
    _salvar();
    Notificacoes.cancelarDe(c.nid);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('"${c.titulo}" excluído'),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () {
          setState(() => itens.insert(i > itens.length ? itens.length : i, c));
          _salvar();
          _agendarNotifs(c);
        },
      ),
    ));
  }

  // ---------- FORMULÁRIO (agendar tocando no dia) ----------

  void _abrirForm({Compromisso? editar, DateTime? dia}) {
    final tituloCtrl = TextEditingController(text: editar?.titulo ?? '');
    final detCtrl = TextEditingController(text: editar?.detalhes ?? '');
    DateTime data = editar != null ? editar.quando : (dia ?? diaSel);
    data = DateTime(data.year, data.month, data.day);
    bool temHora = editar?.temHora ?? true;
    bool ehLembrete = editar?.ehLembrete ?? false;
    TimeOfDay hora = editar != null ? TimeOfDay(hour: editar.quando.hour, minute: editar.quando.minute) : const TimeOfDay(hour: 9, minute: 0);
    final lembs = <int>{...(editar?.lembretes ?? [1440, 60, 0])};
    const opcoes = [0, 5, 15, 30, 60, 120, 1440, 2880, 10080];
    String erro = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final todas = <int>{...opcoes, ...lembs}.toList();
          todas.sort();
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(editar == null ? 'Novo compromisso' : 'Editar compromisso', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: tituloCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'O que é? (ex: Reunião)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: detCtrl,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Detalhes ou local (opcional)', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 6),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Data: ${_dd(data)}'),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: () async {
                      final p = await showDatePicker(context: ctx, initialDate: data, firstDate: DateTime(2020), lastDate: DateTime(2040));
                      if (p != null) setM(() => data = p);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Definir horário'),
                    value: temHora,
                    onChanged: (v) => setM(() => temHora = v),
                  ),
                  if (temHora)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Hora: ${_two(hora.hour)}:${_two(hora.minute)}'),
                      trailing: const Icon(Icons.access_time),
                      onTap: () async {
                        final p = await showTimePicker(context: ctx, initialTime: hora);
                        if (p != null) setM(() => hora = p);
                      },
                    ),
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('É um lembrete'),
                    subtitle: const Text('Ex: ligar para alguém. Avisa só na hora.'),
                    value: ehLembrete,
                    onChanged: (v) => setM(() {
                      ehLembrete = v;
                      if (v && editar == null) {
                        lembs.clear();
                        lembs.add(0);
                      }
                    }),
                  ),
                  const Text('🔔 Avisar:', style: TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 0,
                    children: todas
                        .map((m) => FilterChip(
                              label: Text(m == 0 ? 'Na hora' : _textoAntes(m)),
                              selected: lembs.contains(m),
                              onSelected: (v) => setM(() {
                                if (v) {
                                  lembs.add(m);
                                } else {
                                  lembs.remove(m);
                                }
                              }),
                            ))
                        .toList(),
                  ),
                  if (erro.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(erro, style: const TextStyle(color: Colors.red))),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () {
                      final titulo = tituloCtrl.text.trim();
                      if (titulo.isEmpty) {
                        setM(() => erro = 'Digite o nome do compromisso');
                        return;
                      }
                      final quando = DateTime(data.year, data.month, data.day, temHora ? hora.hour : 9, temHora ? hora.minute : 0);
                      final alvo = editar ?? Compromisso(id: DateTime.now().millisecondsSinceEpoch.toString(), nid: proxNid, titulo: titulo, inicio: quando.toIso8601String());
                      if (editar == null) proxNid++;
                      alvo.titulo = titulo;
                      alvo.detalhes = detCtrl.text.trim();
                      alvo.inicio = quando.toIso8601String();
                      alvo.temHora = temHora;
                      alvo.ehLembrete = ehLembrete;
                      final novos = lembs.toList();
                      novos.sort();
                      alvo.lembretes = novos;
                      setState(() {
                        if (editar == null) itens.add(alvo);
                        mesVisivel = DateTime(quando.year, quando.month, 1);
                        diaSel = DateTime(quando.year, quando.month, quando.day);
                      });
                      _salvar();
                      _agendarNotifs(alvo);
                      Navigator.pop(ctx);
                    },
                    child: const Text('Salvar'),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ---------- CALENDÁRIO ----------

    void _mudarSemana(int d) {
    setState(() {
      diaSel = DateTime(diaSel.year, diaSel.month, diaSel.day + 7 * d);
      mesVisivel = DateTime(diaSel.year, diaSel.month, 1);
    });
  }

  void _abrirMes() {
    setState(() {
      mesVisivel = DateTime(diaSel.year, diaSel.month, 1);
      mesAberto = true;
    });
  }

  // Faixa só com a semana do dia selecionado. Puxe para baixo (ou toque na barrinha) para abrir o mês inteiro.
  Widget _semana(Map<String, List<Compromisso>> porDia, Map<String, List<ContaFixa>> contasPorDia) {
    final cs = Theme.of(context).colorScheme;
    final escuro = Theme.of(context).brightness == Brightness.dark;
    final hoje = DateTime.now();
    final inicio = DateTime(diaSel.year, diaSel.month, diaSel.day - (diaSel.weekday % 7));
    final dias = [for (var i = 0; i < 7; i++) DateTime(inicio.year, inicio.month, inicio.day + i)];
    final rotulo = '${_mesmoDia(diaSel, hoje) ? 'Hoje · ' : ''}${_diasLongos[diaSel.weekday - 1]}, ${diaSel.day} de ${_nomesMeses[diaSel.month - 1].toLowerCase()}';
    final celulas = <Widget>[];
    for (final dia in dias) {
      final chaveD = _chaveDia(dia);
      final temEv = porDia.containsKey(chaveD);
      final listaContas = contasPorDia[chaveD] ?? <ContaFixa>[];
      final temPend = listaContas.any((c) => !c.pago);
      final temPaga = listaContas.isNotEmpty && !temPend;
      final sel = _mesmoDia(dia, diaSel);
      final ehHoje = _mesmoDia(dia, hoje);
      Color? fundo;
      Color corTxt = cs.onSurface;
      if (sel) {
        fundo = cs.primary;
        corTxt = cs.onPrimary;
      } else if (temEv) {
        fundo = Colors.orange.shade400;
        corTxt = Colors.black;
      } else if (temPend) {
        fundo = Colors.red.shade300;
        corTxt = Colors.black;
      } else if (temPaga) {
        fundo = Colors.green.shade300;
        corTxt = Colors.black;
      }
      celulas.add(Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: () => _tocarDia(dia),
          child: Center(
            child: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fundo,
                shape: BoxShape.circle,
                border: ehHoje ? Border.all(color: cs.primary, width: 2) : null,
              ),
              child: Text('${dia.day}', style: TextStyle(color: corTxt, fontWeight: (temEv || listaContas.isNotEmpty || sel || ehHoje) ? FontWeight.bold : FontWeight.normal)),
            ),
          ),
        ),
      ));
    }
    return GestureDetector(
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 200) _abrirMes();
      },
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -300) {
          _mudarSemana(1);
        } else if (v > 300) {
          _mudarSemana(-1);
        }
      },
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
        decoration: BoxDecoration(
          color: escuro ? const Color(0xFF1B2A21) : const Color(0xFFE8F5E9),
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => _mudarSemana(-1)),
                Expanded(
                  child: InkWell(
                    onTap: _irParaHoje,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_nomeMesAno(diaSel), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => _mudarSemana(1)),
              ],
            ),
            Row(
              children: ['D', 'S', 'T', 'Q', 'Q', 'S', 'S']
                  .map((l) => Expanded(child: Center(child: Text(l, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)))))
                  .toList(),
            ),
            const SizedBox(height: 4),
            Row(children: celulas),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(rotulo, style: TextStyle(color: escuro ? const Color(0xFF4ADE80) : const Color(0xFF16A34A), fontWeight: FontWeight.bold)),
              ),
            ),
            InkWell(
              onTap: _abrirMes,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 40),
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: escuro ? const Color(0xFF4B5563) : const Color(0xFFD1D5DB), borderRadius: BorderRadius.circular(2)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  Widget _calendario(Map<String, List<Compromisso>> porDia, Map<String, List<ContaFixa>> contasPorDia) {
    final cs = Theme.of(context).colorScheme;
    final escuro = Theme.of(context).brightness == Brightness.dark;
    final hoje = DateTime.now();
    final primeiro = DateTime(mesVisivel.year, mesVisivel.month, 1);
    final offset = primeiro.weekday % 7; // domingo = 0
    final totalDias = DateTime(mesVisivel.year, mesVisivel.month + 1, 0).day;
    final semanas = ((offset + totalDias) / 7).ceil();
    final linhas = <Widget>[];
    for (var s = 0; s < semanas; s++) {
      final celulas = <Widget>[];
      for (var d = 0; d < 7; d++) {
        final n = s * 7 + d - offset + 1;
        if (n < 1 || n > totalDias) {
          celulas.add(const Expanded(child: SizedBox(height: 44)));
          continue;
        }
        final dia = DateTime(mesVisivel.year, mesVisivel.month, n);
        final chaveD = _chaveDia(dia);
        final temEv = porDia.containsKey(chaveD);
        final listaContas = contasPorDia[chaveD] ?? <ContaFixa>[];
        final temPend = listaContas.any((c) => !c.pago);
        final temPaga = listaContas.isNotEmpty && !temPend;
        final sel = _mesmoDia(dia, diaSel);
        final ehHoje = _mesmoDia(dia, hoje);
        Color? fundo;
        Color corTxt = cs.onSurface;
        if (sel) {
          fundo = cs.primary;
          corTxt = cs.onPrimary;
        } else if (temEv) {
          fundo = Colors.orange.shade400;
          corTxt = Colors.black;
        } else if (temPend) {
          fundo = Colors.red.shade300;
          corTxt = Colors.black;
        } else if (temPaga) {
          fundo = Colors.green.shade300;
          corTxt = Colors.black;
        }
        celulas.add(Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => _tocarDia(dia),
            child: SizedBox(
              height: 44,
              child: Center(
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fundo,
                    shape: BoxShape.circle,
                    border: ehHoje ? Border.all(color: cs.primary, width: 2) : null,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('$n', style: TextStyle(color: corTxt, fontWeight: (temEv || listaContas.isNotEmpty || sel || ehHoje) ? FontWeight.bold : FontWeight.normal)),
                      if (temEv || listaContas.isNotEmpty)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.only(top: 1),
                          decoration: BoxDecoration(color: (temEv && temPend) ? Colors.red.shade900 : corTxt, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ));
      }
      linhas.add(Row(children: celulas));
    }

    final cal = GestureDetector(
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -200) setState(() => mesAberto = false);
      },
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v < -300) {
          _mudarMes(1);
        } else if (v > 300) {
          _mudarMes(-1);
        }
      },
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => _mudarMes(-1)),
                Expanded(
                  child: InkWell(
                    onTap: _irParaHoje,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_nomeMesAno(mesVisivel), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
                IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => _mudarMes(1)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: ['D', 'S', 'T', 'Q', 'Q', 'S', 'S']
                  .map((l) => Expanded(child: Center(child: Text(l, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)))))
                  .toList(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(children: linhas),
          ),
          _legenda(),
          IconButton(icon: const Icon(Icons.keyboard_arrow_up), tooltip: 'Mostrar só a semana', visualDensity: VisualDensity.compact, onPressed: () => setState(() => mesAberto = false)),          
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
      decoration: BoxDecoration(
        color: escuro ? const Color(0xFF1B2A21) : const Color(0xFFE8F5E9),
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, 6))],
      ),
      child: cal,
    );
  }

  Widget _tile(Compromisso c, {bool mostrarData = false}) {
    final q = c.quando;
    final lembs = [...c.lembretes];
    lembs.sort((a, b) => b.compareTo(a));
    final linhaLemb = lembs.isEmpty ? '' : '🔔 ${lembs.map(_textoAntes).join(' • ')}';
    final partes = <String>[
      if (mostrarData) '${_diaSemanaCurto(q)}, ${_ddmm(q)}',
      if (c.detalhes.isNotEmpty) c.detalhes,
      if (linhaLemb.isNotEmpty) linhaLemb,
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: SizedBox(
          width: 52,
          child: Center(
            child: Text(
              c.temHora ? _hhmm(q) : 'Dia\ntodo',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
          ),
        ),
        title: Text(c.ehLembrete ? '⏰ ${c.titulo}' : c.titulo),
        subtitle: partes.isEmpty ? null : Text(partes.join('\n'), style: const TextStyle(fontSize: 12)),
        isThreeLine: partes.length > 1,
        trailing: IconButton(
          icon: const Icon(Icons.delete, size: 20, color: Colors.red),
          onPressed: () => _excluir(c),
        ),
        onTap: () {
          if (mostrarData) {
            setState(() {
              mesVisivel = DateTime(q.year, q.month, 1);
              diaSel = DateTime(q.year, q.month, q.day);
            });
          } else {
            _abrirForm(editar: c);
          }
        },
      ),
    );
  }

  Widget _cardResposta() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(14)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(resposta, style: TextStyle(color: cs.onPrimaryContainer))),
          IconButton(
            icon: Icon(Icons.close, size: 18, color: cs.onPrimaryContainer),
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => resposta = ''),
          ),
        ],
      ),
    );
  }

  // =====================================================
  //  TELA
  // =====================================================

  @override
  Widget build(BuildContext context) {
    final tecladoAberto = MediaQuery.of(context).viewInsets.bottom > 0;
    final agora = DateTime.now();
    final porDia = <String, List<Compromisso>>{};
    for (final c in itens) {
      porDia.putIfAbsent(_chaveDia(c.quando), () => <Compromisso>[]).add(c);
    }
    for (final l in porDia.values) {
      l.sort((a, b) => a.inicio.compareTo(b.inicio));
    }
    final doDia = porDia[_chaveDia(diaSel)] ?? <Compromisso>[];
    final proximos = itens.where((c) => c.quando.isAfter(agora) && !_mesmoDia(c.quando, diaSel)).toList();
    proximos.sort((a, b) => a.inicio.compareTo(b.inicio));
    final contasPorDia = <String, List<ContaFixa>>{};
    for (final c in contas) {
      contasPorDia.putIfAbsent(_chaveDia(c.venc), () => <ContaFixa>[]).add(c);
    }
    final contasDoDia = contasPorDia[_chaveDia(diaSel)] ?? <ContaFixa>[];
    final proxContas = contas.where((c) => !c.pago && !_mesmoDia(c.venc, diaSel)).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Agenda'),
        actions: [
          IconButton(
            icon: Icon(widget.noturno ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => widget.onTema(!widget.noturno),
          ),
          IconButton(icon: const Icon(Icons.backup), tooltip: 'Backup', onPressed: () => abrirBackup(context)),
          IconButton(icon: Icon(resumoAtivo ? Icons.wb_sunny : Icons.wb_sunny_outlined), tooltip: 'Resumo da manhã', onPressed: _abrirResumo),
          IconButton(icon: const Icon(Icons.notifications_active_outlined), tooltip: 'Testar notificação', onPressed: _testarNotificacao),
        ],
      ),
      body: Column(
        children: [
          if (!tecladoAberto) (mesAberto ? _calendario(porDia, contasPorDia) : _semana(porDia, contasPorDia)),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              children: [
                if (resposta.isNotEmpty) _cardResposta(),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_diasLongos[diaSel.weekday - 1]}, ${_ddmm(diaSel)}${(doDia.length + contasDoDia.length) == 0 ? '' : ' • ${doDia.length + contasDoDia.length} item(ns)'}',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                    ),
                    TextButton.icon(onPressed: () => _abrirForm(dia: diaSel), icon: const Icon(Icons.add, size: 18), label: const Text('Agendar')),
                  ],
                ),
                if (doDia.isEmpty && contasDoDia.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Nada marcado neste dia.'),
                  ),
                ...doDia.map((c) => _tile(c)),
                ...contasDoDia.map((c) => _tileConta(c)),
                if (proximos.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 6),
                    child: Text('Próximos compromissos', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                  ...proximos.take(5).map((c) => _tile(c, mostrarData: true)),
                ],
                if (proxContas.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 6),
                    child: Text('Próximas contas a pagar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                  ...proxContas.take(5).map((c) => _tileConta(c, mostrarData: true)),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: textoCtrl,
                    textInputAction: TextInputAction.send,
                    decoration: const InputDecoration(
                      hintText: 'Agendar... ex: dentista amanhã 15h',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.smart_toy_outlined),
                    ),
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
      floatingActionButton: tecladoAberto
          ? null
          : Padding(
              padding: const EdgeInsets.only(bottom: 72),
              child: FloatingActionButton(onPressed: () => _abrirForm(dia: diaSel), child: const Icon(Icons.add)),
            ),
    );
  }
}
