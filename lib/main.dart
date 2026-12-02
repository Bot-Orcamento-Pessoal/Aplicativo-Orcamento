import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:home_widget/home_widget.dart';

void main() => runApp(const MeuApp());

// =====================================================
//  FUNÇÕES AUXILIARES (acentos, valores e datas)
// =====================================================

const Map<String, String> _acentos = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c',
};

// Tira os acentos de um texto em minúsculas
String _semAcento(String s) {
  _acentos.forEach((k, v) {
    s = s.replaceAll(k, v);
  });
  return s;
}

// Lê um valor em reais. Aceita 35,50  35.50  1.500,00  1500  R$ 35,50
double? _lerValor(String texto) {
  var s = texto.replaceAll('R\$', '').replaceAll(' ', '').trim();
  if (s.isEmpty) return null;
  final temVirgula = s.contains(',');
  final temPonto = s.contains('.');
  if (temVirgula && temPonto) {
    if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
      s = s.replaceAll('.', '').replaceAll(',', '.');
    } else {
      s = s.replaceAll(',', '');
    }
  } else if (temVirgula) {
    s = s.replaceAll(',', '.');
  } else if (temPonto) {
    final partes = s.split('.');
    if (partes.length > 2) {
      s = s.replaceAll('.', '');
    } else if (partes[1].length == 3 && partes[0].isNotEmpty && partes[0] != '0') {
      s = partes.join();
    }
  }
  return double.tryParse(s);
}

// Lê uma data: 2026-03-15  15/03/2026  15/03/26  15/03  15-03-2026
DateTime? _lerData(String texto) {
  final s = texto.trim().replaceAll('"', '');
  if (s.isEmpty) return null;
  final iso = DateTime.tryParse(s);
  if (iso != null) return iso;
  final m = RegExp(r'^(\d{1,2})[/\-.](\d{1,2})(?:[/\-.](\d{2,4}))?$').firstMatch(s);
  if (m == null) return null;
  final dia = int.parse(m.group(1)!);
  final mes = int.parse(m.group(2)!);
  var ano = DateTime.now().year;
  if (m.group(3) != null) {
    ano = int.parse(m.group(3)!);
    if (ano < 100) ano += 2000;
  }
  if (mes < 1 || mes > 12 || dia < 1 || dia > 31) return null;
  return DateTime(ano, mes, dia);
}

String _chaveMes(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}';

// =====================================================
//  MODELOS
// =====================================================

class Lancamento {
  String descricao;
  double valor;
  String tipo; // 'gasto' ou 'entrada'
  String categoria;
  String pagamento;
  String data;
  String? fixaId; // se veio de uma despesa/entrada fixa
  bool pendente; // true = valor estimado, falta confirmar
  bool pago; // false = despesa ainda a pagar (não desconta do saldo)

  Lancamento({
    required this.descricao,
    required this.valor,
    required this.tipo,
    required this.categoria,
    required this.pagamento,
    required this.data,
    this.fixaId,
    this.pendente = false,
    this.pago = true,
  });

  Map<String, dynamic> toJson() => {
        'descricao': descricao,
        'valor': valor,
        'tipo': tipo,
        'categoria': categoria,
        'pagamento': pagamento,
        'data': data,
        'fixaId': fixaId,
        'pendente': pendente,
        'pago': pago,
      };

  factory Lancamento.fromJson(Map<String, dynamic> j) => Lancamento(
        descricao: (j['descricao'] ?? '').toString(),
        valor: double.tryParse((j['valor'] ?? 0).toString()) ?? 0,
        tipo: (j['tipo'] ?? 'gasto').toString(),
        categoria: (j['categoria'] ?? 'Outros').toString(),
        pagamento: (j['pagamento'] ?? 'dinheiro').toString(),
        data: (j['data'] ?? DateTime.now().toIso8601String()).toString(),
        fixaId: j['fixaId']?.toString(),
        pendente: j['pendente'] == true,
        pago: j['pago'] != false,
      );
}

// Despesa fixa ou entrada fixa (que se repete todo mês)
class Fixa {
  String id;
  String tipo; // 'gasto' ou 'entrada'
  String descricao;
  double valor;
  String categoria;
  String pagamento;
  int dia; // dia do mês (vencimento ou recebimento)
  bool valorFixo; // true = mesmo valor todo mês / false = muda todo mês
  bool ativa;
  String inicio; // primeiro mês (aaaa-mm)
  int meses; // por quantos meses (0 = sem fim)
  List<String> gerados; // meses que já foram lançados

  Fixa({
    required this.id,
    required this.tipo,
    required this.descricao,
    required this.valor,
    required this.categoria,
    required this.pagamento,
    required this.dia,
    required this.valorFixo,
    required this.ativa,
    required this.inicio,
    this.meses = 0,
    List<String>? gerados,
  }) : gerados = gerados ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'tipo': tipo,
        'descricao': descricao,
        'valor': valor,
        'categoria': categoria,
        'pagamento': pagamento,
        'dia': dia,
        'valorFixo': valorFixo,
        'ativa': ativa,
        'inicio': inicio,
        'meses': meses,
        'gerados': gerados,
      };

  factory Fixa.fromJson(Map<String, dynamic> j) => Fixa(
        id: (j['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
        tipo: (j['tipo'] ?? 'gasto').toString(),
        descricao: (j['descricao'] ?? '').toString(),
        valor: double.tryParse((j['valor'] ?? 0).toString()) ?? 0,
        categoria: (j['categoria'] ?? 'Outros').toString(),
        pagamento: (j['pagamento'] ?? 'dinheiro').toString(),
        dia: int.tryParse((j['dia'] ?? 1).toString()) ?? 1,
        valorFixo: j['valorFixo'] != false,
        ativa: j['ativa'] != false,
        inicio: (j['inicio'] ?? _chaveMes(DateTime.now())).toString(),
        meses: int.tryParse((j['meses'] ?? 0).toString()) ?? 0,
        gerados: (j['gerados'] is List) ? (j['gerados'] as List).map((e) => e.toString()).toList() : <String>[],
      );
}

// =====================================================
//  APP (tema claro/escuro salvo no celular)
// =====================================================

class MeuApp extends StatefulWidget {
  const MeuApp({super.key});
  @override
  State<MeuApp> createState() => _MeuAppState();
}

class _MeuAppState extends State<MeuApp> {
  bool noturno = false;

  @override
  void initState() {
    super.initState();
    _carregarTema();
  }

  Future<void> _carregarTema() async {
    final p = await SharedPreferences.getInstance();
    final v = p.getBool('noturno') ?? false;
    if (mounted) setState(() => noturno = v);
  }

  Future<void> _mudarTema(bool v) async {
    setState(() => noturno = v);
    final p = await SharedPreferences.getInstance();
    await p.setBool('noturno', v);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Meu Orçamento',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple, brightness: Brightness.light),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple, brightness: Brightness.dark),
      ),
      themeMode: noturno ? ThemeMode.dark : ThemeMode.light,
      home: TelaPrincipal(onTema: _mudarTema, noturno: noturno),
    );
  }
}

// =====================================================
//  TELA PRINCIPAL
// =====================================================

class TelaPrincipal extends StatefulWidget {
  final Function(bool) onTema;
  final bool noturno;
  const TelaPrincipal({super.key, required this.onTema, required this.noturno});
  @override
  State<TelaPrincipal> createState() => _TelaPrincipalState();
}

class _TelaPrincipalState extends State<TelaPrincipal> with SingleTickerProviderStateMixin {
  List<Lancamento> todos = [];
  List<Fixa> fixas = [];
  Map<String, double> limites = {}; // categoria -> limite mensal
  DateTime mesAtual = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String busca = '';
  String filtroTipo = 'todos';
  late TabController tabCtrl;
  final textoCtrl = TextEditingController();
  final chatCtrl = ScrollController();
  // 0 = Assistente, 1 = Aplicativo
  int modo = 0;
  List<String> conversa = ['🤖 Oi! Me fala o gasto como você fala.\nEx: almoço 35 #viagem ontem cartão'];

  final categorias = ['Mercado', 'Alimentação', 'Combustível', 'Manutenção', 'Transporte', 'Saúde', 'Lazer', 'Compras', 'Casa', 'Educação', 'Viagem', 'Outros', 'Salário'];
  final pagamentos = ['dinheiro', 'cartão', 'sodexo', 'pix'];
  final Map<String, String> mapaPalavras = {
    'mercado': 'Mercado', 'supermercado': 'Mercado', 'feira': 'Mercado',
    'almoco': 'Alimentação', 'jantar': 'Alimentação', 'lanche': 'Alimentação', 'pizza': 'Alimentação',
    'acai': 'Alimentação', 'padaria': 'Alimentação', 'ifood': 'Alimentação', 'restaurante': 'Alimentação',
    'gasolina': 'Combustível', 'etanol': 'Combustível', 'combustivel': 'Combustível',
    'oficina': 'Manutenção',
    'uber': 'Transporte', 'onibus': 'Transporte', 'metro': 'Transporte',
    'farmacia': 'Saúde', 'remedio': 'Saúde', 'consulta': 'Saúde', 'dentista': 'Saúde',
    'cinema': 'Lazer', 'bar': 'Lazer',
    'roupa': 'Compras', 'tenis': 'Compras',
    'racao': 'Casa', 'aluguel': 'Casa', 'luz': 'Casa', 'agua': 'Casa', 'internet': 'Casa', 'condominio': 'Casa',
    'escola': 'Educação', 'curso': 'Educação', 'faculdade': 'Educação',
    'viagem': 'Viagem',
    'salario': 'Salário',
  };

  List<String> get categoriasGasto => categorias.where((c) => c != 'Salário').toList();

@override void initState() {
  super.initState();
  tabCtrl = TabController(length: 3, vsync: this);
  _carregar();
  HomeWidget.initiallyLaunchedFromHomeWidget().then((uri) {
    if (uri != null) _abrirPeloWidget(uri);
  });
  HomeWidget.widgetClicked.listen((uri) {
    if (uri != null) _abrirPeloWidget(uri);
  });
}

void _abrirPeloWidget(Uri uri) {
  Future.delayed(const Duration(milliseconds: 500), () {
    if (!mounted) return;
    if (uri.host == 'entrada') _abrirForm(tipoPadrao: 'entrada');
    if (uri.host == 'gasto') _abrirForm(tipoPadrao: 'gasto');
  });
}

  @override
  void dispose() {
    tabCtrl.dispose();
    textoCtrl.dispose();
    chatCtrl.dispose();
    super.dispose();
  }

  // ---------- SALVAR / CARREGAR ----------

  Future<void> _carregar() async {
    final p = await SharedPreferences.getInstance();
    try {
      final s = p.getString('lancamentos');
      if (s != null) {
        todos = (jsonDecode(s) as List).map((e) => Lancamento.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (_) {}
    try {
      final s = p.getString('fixas');
      if (s != null) {
        fixas = (jsonDecode(s) as List).map((e) => Fixa.fromJson(Map<String, dynamic>.from(e))).toList();
      }
    } catch (_) {}
    try {
      final s = p.getString('limites');
      if (s != null) {
        final m = Map<String, dynamic>.from(jsonDecode(s));
        limites = m.map((k, v) => MapEntry(k, double.tryParse(v.toString()) ?? 0));
      }
    } catch (_) {}
    final mudou = _gerarFixas();
    if (mudou) await _salvar();
    if (mounted) {
      setState(() {});
      _lembreteInicial();
    }
  }

  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('lancamentos', jsonEncode(todos.map((e) => e.toJson()).toList()));
    await p.setString('fixas', jsonEncode(fixas.map((e) => e.toJson()).toList()));
  }

  Future<void> _salvarLimites() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('limites', jsonEncode(limites));
  }

  void _aviso(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------- CÁLCULOS E FORMATOS ----------

  List<Lancamento> filtradosMes(DateTime m) => todos.where((e) {
        final d = DateTime.tryParse(e.data) ?? DateTime.now();
        return d.year == m.year && d.month == m.month;
      }).toList();

  List<Lancamento> get filtrados {
    var l = filtradosMes(mesAtual);
    if (filtroTipo != 'todos') l = l.where((e) => e.tipo == filtroTipo).toList();
    if (busca.isNotEmpty) l = l.where((e) => e.descricao.toLowerCase().contains(busca.toLowerCase())).toList();
    l.sort((a, b) => b.data.compareTo(a.data));
    return l;
  }

  // Só conta o que já foi pago/recebido
  double soma(List<Lancamento> l, String t) => l.where((e) => e.tipo == t && e.pago).fold<double>(0, (s, e) => s + e.valor);

  // Despesas do mês que ainda não foram pagas
  double _aPagar(DateTime mes) => filtradosMes(mes).where((e) => e.tipo == 'gasto' && !e.pago).fold<double>(0, (s, e) => s + e.valor);

  String fmtV(double v) {
    final neg = v < 0;
    final partes = v.abs().toStringAsFixed(2).split('.');
    final inteiro = partes[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.');
    return '${neg ? '-' : ''}R\$ $inteiro,${partes[1]}';
  }

  String fmtD(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  String nomeMes(DateTime d) {
    const m = ['Janeiro', 'Fevereiro', 'Março', 'Abril', 'Maio', 'Junho', 'Julho', 'Agosto', 'Setembro', 'Outubro', 'Novembro', 'Dezembro'];
    return '${m[d.month - 1]} ${d.year}';
  }

  // Gastos pagos do mês mostrado (usado nos resumos)
  Map<String, double> get porCategoria {
    final m = <String, double>{};
    for (final e in filtradosMes(mesAtual).where((x) => x.tipo == 'gasto' && x.pago)) {
      m[e.categoria] = (m[e.categoria] ?? 0) + e.valor;
    }
    return m;
  }

  Map<String, double> get porPagamento {
    final m = <String, double>{};
    for (final e in filtradosMes(mesAtual).where((x) => x.tipo == 'gasto' && x.pago)) {
      m[e.pagamento] = (m[e.pagamento] ?? 0) + e.valor;
    }
    return m;
  }

  // ---------- DESPESAS E ENTRADAS FIXAS ----------

  Fixa? _fixaPorId(String? id) {
    if (id == null) return null;
    for (final f in fixas) {
      if (f.id == id) return f;
    }
    return null;
  }

  bool _fixaConcluida(Fixa f) => f.meses > 0 && f.gerados.length >= f.meses;
  bool _fixaVigente(Fixa f) => f.ativa && !_fixaConcluida(f);

  // Cria os lançamentos das fixas que ainda não foram criados neste mês.
  // Despesa fixa: nasce "a pagar" (só desconta do saldo quando você paga).
  // Entrada fixa: entra no saldo no dia marcado.
  bool _gerarFixas() {
    bool mudou = false;
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    for (final f in fixas) {
      if (!f.ativa) continue;
      final partes = f.inicio.split('-');
      var ano = int.tryParse(partes[0]) ?? agora.year;
      var mes = partes.length > 1 ? (int.tryParse(partes[1]) ?? agora.month) : agora.month;
      while (ano < agora.year || (ano == agora.year && mes <= agora.month)) {
        if (f.meses > 0 && f.gerados.length >= f.meses) break;
        final chave = _chaveMes(DateTime(ano, mes, 1));
        if (!f.gerados.contains(chave)) {
          final ultimoDia = DateTime(ano, mes + 1, 0).day;
          final dia = f.dia > ultimoDia ? ultimoDia : f.dia;
          final ehEntrada = f.tipo == 'entrada';
          // entrada só cai no saldo quando o dia chega
          if (ehEntrada && DateTime(ano, mes, dia).isAfter(hoje)) break;
          todos.add(Lancamento(
            descricao: f.descricao,
            valor: f.valor,
            tipo: ehEntrada ? 'entrada' : 'gasto',
            categoria: f.categoria,
            pagamento: f.pagamento,
            data: DateTime(ano, mes, dia, 12).toIso8601String(),
            fixaId: f.id,
            pendente: !f.valorFixo,
            pago: ehEntrada,
          ));
          f.gerados.add(chave);
          mudou = true;
        }
        mes++;
        if (mes > 12) {
          mes = 1;
          ano++;
        }
      }
    }
    return mudou;
  }

  // ---------- VENCIMENTOS E LEMBRETES ----------

  // Despesas a pagar que vencem hoje ou já passaram do vencimento
  List<Lancamento> _vencidasOuHoje() {
    final agora = DateTime.now();
    final fimHoje = DateTime(agora.year, agora.month, agora.day, 23, 59, 59);
    final lista = todos.where((e) {
      if (e.tipo != 'gasto' || e.pago) return false;
      final d = DateTime.tryParse(e.data) ?? DateTime(2100);
      return d.isBefore(fimHoje);
    }).toList();
    lista.sort((a, b) => a.data.compareTo(b.data));
    return lista;
  }

  String _txtVenc(Lancamento e) {
    final d = DateTime.tryParse(e.data) ?? DateTime.now();
    final h = DateTime.now();
    final ehHoje = d.year == h.year && d.month == h.month && d.day == h.day;
    if (ehHoje) return '📅 Vence hoje: ${e.descricao} (${fmtV(e.valor)})';
    return '❗ Atrasada desde ${fmtD(e.data)}: ${e.descricao} (${fmtV(e.valor)})';
  }

  // Ao abrir o app, avisa se tem despesa vencendo hoje ou atrasada
  void _lembreteInicial() {
    final v = _vencidasOuHoje();
    if (v.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('📅 Despesas para pagar'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: v.map((e) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text(_txtVenc(e)))).toList(),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Depois')),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                final d = DateTime.tryParse(v.first.data) ?? DateTime.now();
                setState(() {
                  modo = 1;
                  mesAtual = DateTime(d.year, d.month, 1);
                  filtroTipo = 'gasto';
                });
                tabCtrl.animateTo(0);
              },
              child: const Text('Ver e pagar'),
            ),
          ],
        ),
      );
    });
  }

  // ---------- LIMITES E ALERTAS ----------

  double _gastoCat(String cat, DateTime mes) {
    return filtradosMes(mes).where((e) => e.tipo == 'gasto' && e.pago && e.categoria == cat).fold<double>(0, (s, e) => s + e.valor);
  }

  String? _msgLimite(String cat, DateTime mes) {
    final lim = limites[cat] ?? 0;
    if (lim <= 0) return null;
    final gasto = _gastoCat(cat, DateTime(mes.year, mes.month, 1));
    final pct = gasto / lim;
    if (pct >= 1) {
      return '🚨 $cat: passou do limite! ${fmtV(gasto)} de ${fmtV(lim)}';
    }
    if (pct >= 0.8) {
      return '⚠️ $cat: você já usou ${(pct * 100).round()}% do limite (${fmtV(gasto)} de ${fmtV(lim)})';
    }
    return null;
  }

  List<String> _alertas(DateTime mes) {
    final r = <String>[];
    for (final e in _vencidasOuHoje()) {
      r.add(_txtVenc(e));
    }
    final pend = todos.where((e) => e.pendente && e.pago).length;
    if (pend > 0) r.add('🔁 $pend lançamento(s) fixo(s) esperando você confirmar o valor');
    for (final cat in limites.keys) {
      final m = _msgLimite(cat, mes);
      if (m != null) r.add(m);
    }
    return r;
  }

  Widget _cardAlertas(List<String> alertas, {int max = 3, EdgeInsets margem = const EdgeInsets.fromLTRB(12, 8, 12, 0)}) {
    final mostrar = alertas.take(max).toList();
    final extra = alertas.length - mostrar.length;
    return Container(
      width: double.infinity,
      margin: margem,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: Colors.orange.shade100, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...mostrar.map((m) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 1),
                child: Text(m, style: const TextStyle(color: Colors.black87, fontSize: 13)),
              )),
          if (extra > 0) Text('+ $extra aviso(s) na aba Resumos', style: const TextStyle(color: Colors.black54, fontSize: 12)),
        ],
      ),
    );
  }

  // Bloco de saldo (igual nos dois modos)
  Widget _blocoSaldo(DateTime mes, {String titulo = 'Saldo do mês', bool compacto = false}) {
    final ent = soma(filtradosMes(mes), 'entrada');
    final gas = soma(filtradosMes(mes), 'gasto');
    final aPagar = _aPagar(mes);
    final saldoMes = ent - gas;
    final saldoTotal = soma(todos, 'entrada') - soma(todos, 'gasto');
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(titulo, style: const TextStyle(fontSize: 12)),
        Text(
          fmtV(saldoMes),
          style: TextStyle(fontSize: compacto ? 22 : 26, fontWeight: FontWeight.bold, color: saldoMes < 0 ? Colors.red : Colors.green),
        ),
        Text('Saldo total: ${fmtV(saldoTotal)}', style: const TextStyle(fontSize: 12)),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            Text('Entradas\n${fmtV(ent)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.green)),
            Text('Gastos\n${fmtV(gas)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
            Text('A pagar\n${fmtV(aPagar)}', textAlign: TextAlign.center, style: TextStyle(color: Colors.orange.shade800)),
          ],
        ),
      ],
    );
  }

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

  // ---------- FORMULÁRIO DE LANÇAMENTO ----------

  void _abrirForm({Lancamento? editar, String tipoPadrao = 'gasto'}) {
    final descCtrl = TextEditingController(text: editar?.descricao ?? '');
    final valorCtrl = TextEditingController(text: editar != null ? editar.valor.toStringAsFixed(2).replaceAll('.', ',') : '');
    String tipo = editar?.tipo ?? tipoPadrao;
    String categoria = editar?.categoria ?? 'Outros';
    if (!categorias.contains(categoria)) categoria = 'Outros';
    String pagamento = editar?.pagamento ?? 'dinheiro';
    if (!pagamentos.contains(pagamento)) pagamento = 'dinheiro';
    DateTime data = editar != null ? (DateTime.tryParse(editar.data) ?? DateTime.now()) : DateTime.now();
    bool pago = editar?.pago ?? true;
    final mostrarPago = editar != null && editar.fixaId != null;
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
                Text(editar == null ? 'Novo lançamento' : 'Editar', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder())),
                const SizedBox(height: 10),
                TextField(
                  controller: valorCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Valor', border: OutlineInputBorder(), prefixText: 'R\$ '),
                ),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'entrada', label: Text('💰 Entrada')),
                    ButtonSegment(value: 'gasto', label: Text('💸 Gasto')),
                  ],
                  selected: {tipo},
                  onSelectionChanged: (s) => setM(() => tipo = s.first),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: categoria,
                  decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()),
                  items: categorias.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setM(() => categoria = v ?? 'Outros'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: pagamento,
                  decoration: const InputDecoration(labelText: 'Forma de pagamento', border: OutlineInputBorder()),
                  items: pagamentos.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setM(() => pagamento = v ?? 'dinheiro'),
                ),
                const SizedBox(height: 10),
                ListTile(
                  title: Text('Data: ${fmtD(data.toIso8601String())}'),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final p = await showDatePicker(context: ctx, initialDate: data, firstDate: DateTime(2020), lastDate: DateTime(2035));
                    if (p != null) setM(() => data = p);
                  },
                ),
                if (mostrarPago && tipo == 'gasto')
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Já foi pago'),
                    subtitle: const Text('Só desconta do saldo depois de pago.'),
                    value: pago,
                    onChanged: (v) => setM(() => pago = v),
                  ),
                if (erro.isNotEmpty) Text(erro, style: const TextStyle(color: Colors.red)),
                ElevatedButton(
                  onPressed: () {
                    final valor = _lerValor(valorCtrl.text);
                    if (descCtrl.text.trim().isEmpty || valor == null || valor <= 0) {
                      setM(() => erro = 'Preencha a descrição e um valor maior que zero');
                      return;
                    }
                    final novo = Lancamento(
                      descricao: descCtrl.text.trim(),
                      valor: valor,
                      tipo: tipo,
                      categoria: categoria,
                      pagamento: pagamento,
                      data: data.toIso8601String(),
                      fixaId: editar?.fixaId,
                      pendente: false,
                      pago: tipo == 'entrada' ? true : pago,
                    );
                    setState(() {
                      if (editar != null) {
                        final i = todos.indexOf(editar);
                        if (i >= 0) {
                          todos[i] = novo;
                        } else {
                          todos.add(novo);
                        }
                        // fixa com valor variável: o novo valor vira a base do próximo mês
                        final f = _fixaPorId(editar.fixaId);
                        if (f != null && !f.valorFixo) f.valor = valor;
                      } else {
                        todos.add(novo);
                      }
                    });
                    _salvar();
                    Navigator.pop(ctx);
                    if (tipo == 'gasto' && novo.pago) {
                      final aviso = _msgLimite(categoria, data);
                      if (aviso != null) _aviso(aviso);
                    }
                  },
                  child: const Text('Salvar'),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _excluir(Lancamento e) {
    final i = todos.indexOf(e);
    if (i < 0) return;
    setState(() => todos.removeAt(i));
    _salvar();
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('"${e.descricao}" excluído'),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () {
          setState(() => todos.insert(i > todos.length ? todos.length : i, e));
          _salvar();
        },
      ),
    ));
  }

  // ---------- PAGAR DESPESA ----------

  Future<void> _pagar(Lancamento e) async {
    final valorAntes = e.valor;
    final pendenteAntes = e.pendente;
    if (e.pendente) {
      // valor muda todo mês: confirma quanto foi pago
      final ctrl = TextEditingController(text: e.valor.toStringAsFixed(2).replaceAll('.', ','));
      final novoValor = await showDialog<double>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Pagar ${e.descricao}'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Valor pago', prefixText: 'R\$ ', border: OutlineInputBorder()),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            TextButton(
              onPressed: () {
                final v = _lerValor(ctrl.text);
                if (v != null && v > 0) Navigator.pop(ctx, v);
              },
              child: const Text('Pagar'),
            ),
          ],
        ),
      );
      if (novoValor == null || !mounted) return;
      setState(() {
        e.valor = novoValor;
        e.pendente = false;
        e.pago = true;
        final f = _fixaPorId(e.fixaId);
        if (f != null && !f.valorFixo) f.valor = novoValor;
      });
    } else {
      setState(() => e.pago = true);
    }
    _salvar();
    final aviso = _msgLimite(e.categoria, DateTime.tryParse(e.data) ?? DateTime.now());
    final extra = aviso != null ? '\n$aviso' : '';
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('"${e.descricao}" pago ✅$extra'),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () {
          setState(() {
            e.pago = false;
            e.valor = valorAntes;
            e.pendente = pendenteAntes;
          });
          _salvar();
        },
      ),
    ));
  }

  // ---------- FORMULÁRIO DE FIXA (despesa ou entrada) ----------

  void _abrirFormFixa({Fixa? editar}) {
    final agora = DateTime.now();
    final descCtrl = TextEditingController(text: editar?.descricao ?? '');
    final valorCtrl = TextEditingController(text: editar != null ? editar.valor.toStringAsFixed(2).replaceAll('.', ',') : '');
    final mesesCtrl = TextEditingController(text: (editar != null && editar.meses > 0) ? '${editar.meses}' : '');
    String tipo = editar?.tipo ?? 'gasto';
    String categoria = editar?.categoria ?? (tipo == 'entrada' ? 'Salário' : 'Casa');
    if (!(tipo == 'entrada' ? categorias : categoriasGasto).contains(categoria)) categoria = 'Outros';
    String pagamento = editar?.pagamento ?? 'dinheiro';
    if (!pagamentos.contains(pagamento)) pagamento = 'dinheiro';
    int dia = editar?.dia ?? agora.day;
    if (dia < 1 || dia > 31) dia = 1;
    bool valorFixo = editar?.valorFixo ?? true;
    bool ativa = editar?.ativa ?? true;
    DateTime inicioMes = DateTime(agora.year, agora.month, 1);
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
                Text(editar == null ? 'Nova fixa (todo mês)' : 'Editar fixa', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                if (editar == null) ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'gasto', label: Text('💸 Despesa')),
                      ButtonSegment(value: 'entrada', label: Text('💰 Entrada')),
                    ],
                    selected: {tipo},
                    onSelectionChanged: (s) => setM(() {
                      tipo = s.first;
                      categoria = tipo == 'entrada' ? 'Salário' : 'Casa';
                    }),
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: descCtrl,
                  decoration: InputDecoration(labelText: tipo == 'entrada' ? 'Descrição (ex: Salário)' : 'Descrição (ex: Aluguel)', border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: valorCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: valorFixo ? 'Valor' : 'Valor estimado', border: const OutlineInputBorder(), prefixText: 'R\$ '),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: categoria,
                  decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()),
                  items: (tipo == 'entrada' ? categorias : categoriasGasto).map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setM(() => categoria = v ?? 'Outros'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: pagamento,
                  decoration: InputDecoration(labelText: tipo == 'entrada' ? 'Forma de recebimento' : 'Forma de pagamento', border: const OutlineInputBorder()),
                  items: pagamentos.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => setM(() => pagamento = v ?? 'dinheiro'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: dia,
                  decoration: InputDecoration(labelText: tipo == 'entrada' ? 'Dia do mês que recebe' : 'Dia do mês que vence', border: const OutlineInputBorder()),
                  items: List.generate(31, (i) => DropdownMenuItem<int>(value: i + 1, child: Text('${i + 1}'))),
                  onChanged: (v) => setM(() => dia = v ?? 1),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: mesesCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Por quantos meses? (vazio = sem fim)', border: OutlineInputBorder()),
                ),
                if (editar == null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Primeiro mês: ${nomeMes(inicioMes)}'),
                    trailing: const Icon(Icons.calendar_month),
                    onTap: () async {
                      final p = await showDatePicker(
                        context: ctx,
                        initialDate: inicioMes,
                        firstDate: DateTime(agora.year, agora.month, 1),
                        lastDate: DateTime(agora.year + 3, 12, 31),
                      );
                      if (p != null) setM(() => inicioMes = DateTime(p.year, p.month, 1));
                    },
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Valor fixo todo mês'),
                  subtitle: Text(valorFixo
                      ? 'Sempre o mesmo valor (ex: aluguel, salário fixo).'
                      : 'Todo mês vem com o último valor e marcado para você confirmar ou mudar (ex: luz, água).'),
                  value: valorFixo,
                  onChanged: (v) => setM(() => valorFixo = v),
                ),
                if (editar != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Ativa'),
                    subtitle: const Text('Desligue para pausar, sem apagar.'),
                    value: ativa,
                    onChanged: (v) => setM(() => ativa = v),
                  ),
                if (erro.isNotEmpty) Text(erro, style: const TextStyle(color: Colors.red)),
                ElevatedButton(
                  onPressed: () {
                    final valor = _lerValor(valorCtrl.text);
                    if (descCtrl.text.trim().isEmpty || valor == null || valor <= 0) {
                      setM(() => erro = 'Preencha a descrição e um valor maior que zero');
                      return;
                    }
                    var meses = int.tryParse(mesesCtrl.text.trim()) ?? 0;
                    if (meses < 0) meses = 0;
                    setState(() {
                      if (editar != null) {
                        final antigo = editar.valor;
                        final reativou = !editar.ativa && ativa;
                        editar.descricao = descCtrl.text.trim();
                        editar.valor = valor;
                        editar.categoria = categoria;
                        editar.pagamento = pagamento;
                        editar.dia = dia;
                        editar.valorFixo = valorFixo;
                        editar.ativa = ativa;
                        editar.meses = meses;
                        if (reativou) editar.inicio = _chaveMes(DateTime.now());
                        // atualiza o lançamento deste mês se ele ainda não foi mexido
                        final mesAgora = _chaveMes(DateTime.now());
                        for (final l in todos) {
                          if (l.fixaId == editar.id && (l.pendente || l.valor == antigo) && _chaveMes(DateTime.tryParse(l.data) ?? DateTime(2000)) == mesAgora) {
                            l.valor = valor;
                          }
                        }
                      } else {
                        fixas.add(Fixa(
                          id: DateTime.now().millisecondsSinceEpoch.toString(),
                          tipo: tipo,
                          descricao: descCtrl.text.trim(),
                          valor: valor,
                          categoria: categoria,
                          pagamento: pagamento,
                          dia: dia,
                          valorFixo: valorFixo,
                          ativa: true,
                          inicio: _chaveMes(inicioMes),
                          meses: meses,
                        ));
                      }
                      _gerarFixas();
                    });
                    _salvar();
                    Navigator.pop(ctx);
                  },
                  child: const Text('Salvar'),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _excluirFixa(Fixa f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir fixa?'),
        content: Text('"${f.descricao}" não será mais lançada nos próximos meses. Os lançamentos que já foram feitos continuam.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Excluir')),
        ],
      ),
    );
    if (ok == true) {
      setState(() => fixas.remove(f));
      _salvar();
    }
  }

  // ---------- LIMITES POR CATEGORIA ----------

  void _abrirLimites() {
    final ctrls = <String, TextEditingController>{};
    for (final c in categoriasGasto) {
      final l = limites[c] ?? 0;
      ctrls[c] = TextEditingController(text: l > 0 ? l.toStringAsFixed(2).replaceAll('.', ',') : '');
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Limite por categoria (por mês)', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text('Deixe vazio para não ter limite. Você recebe um aviso ao chegar em 80% e quando passar.'),
              const SizedBox(height: 12),
              ...categoriasGasto.map((c) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextField(
                      controller: ctrls[c],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: c, border: const OutlineInputBorder(), prefixText: 'R\$ ', hintText: 'sem limite'),
                    ),
                  )),
              ElevatedButton(
                onPressed: () {
                  setState(() {
                    for (final c in categoriasGasto) {
                      final v = _lerValor(ctrls[c]!.text);
                      if (v != null && v > 0) {
                        limites[c] = v;
                      } else {
                        limites.remove(c);
                      }
                    }
                  });
                  _salvarLimites();
                  Navigator.pop(ctx);
                },
                child: const Text('Salvar limites'),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  // ---------- IMPORTAR CSV ----------

  Future<void> _importarCSV() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
      if (r == null || r.files.isEmpty) return;
      if (!mounted) return;
      final file = r.files.single;
      if (file.bytes == null) {
        _aviso('Não consegui ler esse arquivo. Tenta mandar como .csv ou .txt');
        return;
      }
      var texto = utf8.decode(file.bytes!, allowMalformed: true);
      if (texto.startsWith('\uFEFF')) texto = texto.substring(1);
      final linhas = const LineSplitter().convert(texto).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      if (linhas.isEmpty) {
        _aviso('O arquivo está vazio');
        return;
      }
      final primeira = _semAcento(linhas.first.toLowerCase());
      final temCabecalho = primeira.contains('descricao') && primeira.contains('valor');
      final delim = linhas.any((l) => l.contains(';')) ? ';' : ',';
      int importados = 0;
      int repetidos = 0;
      int ignorados = 0;

      for (var i = 0; i < linhas.length; i++) {
        if (i == 0 && temCabecalho) continue;
        final linha = linhas[i];
        Lancamento? novo;

        // formato: descricao,valor,tipo,categoria,data
        final partes = linha.split(delim).map((p) => p.replaceAll('"', '').trim()).toList();
        final estruturada = temCabecalho || delim == ';' || partes.length >= 4;
        if (estruturada && partes.length >= 2) {
          final valorBruto = _lerValor(partes[1]);
          if (valorBruto != null && valorBruto != 0 && partes[0].isNotEmpty) {
            final tipoTxt = partes.length > 2 ? _semAcento(partes[2].toLowerCase()) : '';
            final ehEntrada = tipoTxt.contains('entrada') || tipoTxt.contains('receita') || tipoTxt.contains('income');
            String cat = (partes.length > 3 && partes[3].isNotEmpty) ? partes[3] : 'Outros';
            for (final c in categorias) {
              if (_semAcento(c.toLowerCase()) == _semAcento(cat.toLowerCase())) {
                cat = c;
                break;
              }
            }
            final d = partes.length > 4 ? _lerData(partes[4]) : null;
            novo = Lancamento(
              descricao: partes[0],
              valor: valorBruto.abs(),
              tipo: ehEntrada ? 'entrada' : 'gasto',
              categoria: cat,
              pagamento: 'dinheiro',
              data: (d ?? DateTime.now()).toIso8601String(),
            );
          }
        }

        // se não for no formato de colunas, tenta entender como frase (ex: "almoço 35 cartão")
        novo ??= _interpretar(linha);
        if (novo == null) {
          ignorados++;
          continue;
        }
        final nv = novo;
        final jaExiste = todos.any((e) => e.descricao == nv.descricao && e.valor == nv.valor && e.tipo == nv.tipo && fmtD(e.data) == fmtD(nv.data));
        if (jaExiste) {
          repetidos++;
          continue;
        }
        todos.add(nv);
        importados++;
      }

      setState(() {});
      _salvar();
      if (importados == 0 && repetidos == 0) {
        _aviso('Não entendi esse arquivo. Manda print das 3 primeiras linhas');
      } else {
        var msg = '$importados importados';
        if (repetidos > 0) msg += ', $repetidos repetidos ignorados';
        if (ignorados > 0) msg += ', $ignorados linhas não entendidas';
        _aviso(msg);
      }
    } catch (e) {
      if (mounted) _aviso('Erro: $e');
    }
  }

  // =====================================================
  //  TELA
  // =====================================================

  @override
  Widget build(BuildContext context) {
    final tecladoAberto = MediaQuery.of(context).viewInsets.bottom > 0;
    final agora = DateTime.now();
    final hojeD = DateTime(agora.year, agora.month, agora.day);
    final mesReal = DateTime(agora.year, agora.month, 1);
    final mesAnterior = DateTime(mesAtual.year, mesAtual.month - 1, 1);
    final antEntr = soma(filtradosMes(mesAnterior), 'entrada');
    final antGas = soma(filtradosMes(mesAnterior), 'gasto');
    final atualEntr = soma(filtradosMes(mesAtual), 'entrada');
    final atualGas = soma(filtradosMes(mesAtual), 'gasto');
    final alertasReal = _alertas(mesReal);
    final alertasMes = _alertas(mesAtual);
    final lista = filtrados;
    final gastosCat = porCategoria;
    final maxCat = gastosCat.values.isEmpty ? 1.0 : gastosCat.values.reduce((a, b) => a > b ? a : b);
    final catsResumo = <String>{...gastosCat.keys, ...limites.keys.where((k) => (limites[k] ?? 0) > 0)}.toList()
      ..sort((a, b) => _gastoCat(b, mesAtual).compareTo(_gastoCat(a, mesAtual)));
    final totEntrFixas = fixas.where((f) => _fixaVigente(f) && f.tipo == 'entrada').fold<double>(0, (s, f) => s + f.valor);
    final totDespFixas = fixas.where((f) => _fixaVigente(f) && f.tipo != 'entrada').fold<double>(0, (s, f) => s + f.valor);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Meu Orçamento'),
        actions: [
          IconButton(
            icon: Icon(widget.noturno ? Icons.light_mode : Icons.dark_mode),
            onPressed: () => widget.onTema(!widget.noturno),
          ),
          IconButton(icon: const Icon(Icons.upload_file), tooltip: 'Importar CSV', onPressed: _importarCSV),
        ],
      ),
      body: Column(
        children: [
          // SELETOR DE MODO - ASSISTENTE / APLICATIVO
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, icon: Icon(Icons.smart_toy), label: Text('Assistente')),
                ButtonSegment(value: 1, icon: Icon(Icons.apps), label: Text('Aplicativo')),
              ],
              selected: {modo},
              onSelectionChanged: (s) => setState(() => modo = s.first),
            ),
          ),
          if (modo == 0) ...[
            // ===== MODO ASSISTENTE =====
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
                      decoration: BoxDecoration(color: souEu ? Colors.deepPurple : Colors.grey.shade200, borderRadius: BorderRadius.circular(16)),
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
          ] else ...[
            // ===== MODO APLICATIVO =====
            if (!tecladoAberto) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => mesAtual = DateTime(mesAtual.year, mesAtual.month - 1, 1))),
                    Text(nomeMes(mesAtual), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => mesAtual = DateTime(mesAtual.year, mesAtual.month + 1, 1))),
                  ],
                ),
              ),
              _blocoSaldo(mesAtual),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    Expanded(child: ElevatedButton.icon(onPressed: () => _abrirForm(tipoPadrao: 'entrada'), icon: const Icon(Icons.add), label: const Text('Entrada'))),
                    const SizedBox(width: 8),
                    Expanded(child: ElevatedButton.icon(onPressed: () => _abrirForm(tipoPadrao: 'gasto'), icon: const Icon(Icons.remove), label: const Text('Gasto'))),
                  ],
                ),
              ),
              if (alertasMes.isNotEmpty)
                InkWell(
                  onTap: () => tabCtrl.animateTo(1),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text('⚠️ ${alertasMes.length} aviso(s) - toque para ver', style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ),
            ],
            TabBar(
              controller: tabCtrl,
              isScrollable: true,
              tabs: const [Tab(text: 'Lançamentos'), Tab(text: 'Resumos'), Tab(text: 'Comparar'), Tab(text: 'Fixas')],
            ),
            Expanded(
              child: TabBarView(
                controller: tabCtrl,
                children: [
                  // ---------- ABA LANÇAMENTOS ----------
                  Column(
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
                          FilterChip(label: const Text('Todos'), selected: filtroTipo == 'todos', onSelected: (_) => setState(() => filtroTipo = 'todos')),
                          const SizedBox(width: 6),
                          FilterChip(label: const Text('Entradas'), selected: filtroTipo == 'entrada', onSelected: (_) => setState(() => filtroTipo = 'entrada')),
                          const SizedBox(width: 6),
                          FilterChip(label: const Text('Gastos'), selected: filtroTipo == 'gasto', onSelected: (_) => setState(() => filtroTipo = 'gasto')),
                        ],
                      ),
                      Expanded(
                        child: lista.isEmpty
                            ? const Center(child: Text('Nenhum lançamento neste mês'))
                            : ListView.builder(
                                padding: const EdgeInsets.only(bottom: 80),
                                itemCount: lista.length,
                                itemBuilder: (_, i) {
                                  final e = lista[i];
                                  final marca = e.fixaId != null ? '🔁 ' : '';
                                  final confirmar = e.pendente ? '  ⚠️ confirmar valor' : '';
                                  String status = '';
                                  if (!e.pago) {
                                    final d = DateTime.tryParse(e.data) ?? DateTime.now();
                                    final dd = DateTime(d.year, d.month, d.day);
                                    if (dd == hojeD) {
                                      status = '  📅 vence hoje';
                                    } else if (dd.isBefore(hojeD)) {
                                      status = '  ❗ atrasada';
                                    } else {
                                      status = '  ⏳ a pagar';
                                    }
                                  }
                                  final corValor = !e.pago ? Colors.orange.shade800 : (e.tipo == 'entrada' ? Colors.green : Colors.red);
                                  final valorTxt = Text(fmtV(e.valor), style: TextStyle(color: corValor, fontWeight: FontWeight.bold));
                                  final botoes = <Widget>[];
                                  if (!e.pago) {
                                    botoes.add(Column(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        valorTxt,
                                        const SizedBox(height: 4),
                                        SizedBox(
                                          height: 30,
                                          child: FilledButton(
                                            style: FilledButton.styleFrom(
                                              padding: const EdgeInsets.symmetric(horizontal: 14),
                                              minimumSize: const Size(0, 30),
                                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                            ),
                                            onPressed: () => _pagar(e),
                                            child: const Text('Pagar'),
                                          ),
                                        ),
                                      ],
                                    ));
                                  } else {
                                    botoes.add(valorTxt);
                                    if (e.pendente) {
                                      botoes.add(IconButton(
                                        icon: const Icon(Icons.check_circle_outline, size: 22, color: Colors.orange),
                                        tooltip: 'Confirmar valor',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          setState(() => e.pendente = false);
                                          _salvar();
                                        },
                                      ));
                                    }
                                  }
                                  botoes.add(IconButton(
                                    icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _excluir(e),
                                  ));
                                  return ListTile(
                                    title: Text(e.descricao),
                                    subtitle: Text('$marca${e.pagamento} • ${e.categoria}\n${fmtD(e.data)}$status$confirmar'),
                                    isThreeLine: true,
                                    trailing: Row(mainAxisSize: MainAxisSize.min, children: botoes),
                                    onTap: () => _abrirForm(editar: e),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),

                  // ---------- ABA RESUMOS ----------
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (alertasMes.isNotEmpty) _cardAlertas(alertasMes, max: 10, margem: const EdgeInsets.only(bottom: 12)),
                        Row(
                          children: [
                            Expanded(
                              child: Text('📊 Gastos por categoria - ${nomeMes(mesAtual)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            ),
                            TextButton.icon(onPressed: _abrirLimites, icon: const Icon(Icons.flag, size: 18), label: const Text('Limites')),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (catsResumo.isEmpty) const Text('Sem gastos pagos neste mês'),
                        ...catsResumo.map((c) {
                          final gasto = _gastoCat(c, mesAtual);
                          final lim = limites[c] ?? 0;
                          final temLim = lim > 0;
                          final pct = temLim ? gasto / lim : 0.0;
                          Color cor = Theme.of(context).colorScheme.primary;
                          if (temLim && pct >= 1) {
                            cor = Colors.red;
                          } else if (temLim && pct >= 0.8) {
                            cor = Colors.orange;
                          }
                          final valorBarra = temLim ? (pct > 1 ? 1.0 : pct) : (gasto / maxCat);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(c),
                                    Text(temLim ? '${fmtV(gasto)} de ${fmtV(lim)}' : fmtV(gasto)),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                LinearProgressIndicator(value: valorBarra, minHeight: 14, borderRadius: BorderRadius.circular(8), color: cor),
                                if (temLim && pct >= 0.8)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      pct >= 1 ? '🚨 Passou do limite' : '⚠️ Perto do limite (${(pct * 100).round()}%)',
                                      style: TextStyle(color: cor, fontSize: 12),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                        const SizedBox(height: 16),
                        const Text('💳 Por forma de pagamento', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        ...porPagamento.entries.map((e) => ListTile(
                              title: Text(e.key),
                              trailing: Text(fmtV(e.value), style: const TextStyle(fontWeight: FontWeight.bold)),
                            )),
                        const SizedBox(height: 60),
                      ],
                    ),
                  ),

                  // ---------- ABA COMPARAR ----------
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Text('Comparando ${nomeMes(mesAnterior)} x ${nomeMes(mesAtual)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 12),
                        Card(child: ListTile(title: const Text('Entradas'), subtitle: Text('Mês passado: ${fmtV(antEntr)}'), trailing: Text(fmtV(atualEntr), style: const TextStyle(fontWeight: FontWeight.bold)))),
                        Card(child: ListTile(title: const Text('Gastos'), subtitle: Text('Mês passado: ${fmtV(antGas)}'), trailing: Text(fmtV(atualGas), style: const TextStyle(fontWeight: FontWeight.bold)))),
                        Card(child: ListTile(title: const Text('Saldo'), subtitle: Text('Mês passado: ${fmtV(antEntr - antGas)}'), trailing: Text(fmtV(atualEntr - atualGas), style: const TextStyle(fontWeight: FontWeight.bold)))),
                        const SizedBox(height: 12),
                        Text(
                          atualGas > antGas ? '⚠️ Gastou ${fmtV(atualGas - antGas)} A MAIS' : '✅ Gastou ${fmtV(antGas - atualGas)} A MENOS',
                          style: const TextStyle(fontSize: 16),
                        ),
                      ],
                    ),
                  ),

                  // ---------- ABA FIXAS ----------
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Entradas fixas: ${fmtV(totEntrFixas)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.green)),
                                  Text('Despesas fixas: ${fmtV(totDespFixas)}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
                                ],
                              ),
                            ),
                            ElevatedButton.icon(onPressed: () => _abrirFormFixa(), icon: const Icon(Icons.add), label: const Text('Nova')),
                          ],
                        ),
                      ),
                      Expanded(
                        child: fixas.isEmpty
                            ? const Center(
                                child: Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Text(
                                    'Nada fixo ainda.\nToque em "Nova" para cadastrar aluguel, internet, salário...',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.only(bottom: 80),
                                itemCount: fixas.length,
                                itemBuilder: (_, i) {
                                  final f = fixas[i];
                                  final ehEntrada = f.tipo == 'entrada';
                                  final icone = ehEntrada ? '💰' : '💸';
                                  final infoValor = f.valorFixo ? 'valor fixo' : 'valor muda todo mês';
                                  final duracao = f.meses > 0 ? ' • ${f.gerados.length} de ${f.meses} meses' : ' • sem fim';
                                  final estado = !f.ativa ? ' • ⏸ pausada' : (_fixaConcluida(f) ? ' • ✅ concluída' : '');
                                  final diaTxt = ehEntrada ? 'Recebe todo dia ${f.dia}' : 'Vence todo dia ${f.dia}';
                                  return ListTile(
                                    title: Text('$icone ${f.descricao}', style: TextStyle(color: _fixaVigente(f) ? null : Colors.grey)),
                                    subtitle: Text('$diaTxt • ${f.categoria}\n$infoValor$duracao$estado'),
                                    isThreeLine: true,
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(fmtV(f.valor), style: TextStyle(fontWeight: FontWeight.bold, color: ehEntrada ? Colors.green : Colors.red)),
                                        IconButton(
                                          icon: const Icon(Icons.delete, size: 20, color: Colors.red),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => _excluirFixa(f),
                                        ),
                                      ],
                                    ),
                                    onTap: () => _abrirFormFixa(editar: f),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      floatingActionButton: modo == 1 && !tecladoAberto
          ? FloatingActionButton(onPressed: () => _abrirForm(), child: const Icon(Icons.add))
          : null,
    );
  }
}
