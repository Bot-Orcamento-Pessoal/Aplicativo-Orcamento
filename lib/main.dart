import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Notificacoes.iniciar();
  runApp(const MeuApp());
}

// avisos entre as abas
final ValueNotifier<int> orcamentoMudou = ValueNotifier<int>(0); // orçamento salvou algo
final ValueNotifier<int> dadosRestaurados = ValueNotifier<int>(0); // backup restaurado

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
  double? valorPrevisto; // valor antes de pagar (fixa de valor variável), usado para desfazer o pagamento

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
    this.valorPrevisto,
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
        'valorPrevisto': valorPrevisto,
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
        valorPrevisto: j['valorPrevisto'] == null ? null : double.tryParse(j['valorPrevisto'].toString()),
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
  int nid; // número usado nas notificações desta fixa
  bool avisar; // avisar no celular antes do vencimento (opcional)
  List<int> avisoDias; // quantos dias antes (0 = no dia)
  int avisoHora; // hora do aviso em minutos desde 00:00 (540 = 09:00)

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
    this.nid = 0,
    this.avisar = false,
    List<int>? avisoDias,
    this.avisoHora = 540,
  })  : gerados = gerados ?? [],
        avisoDias = avisoDias ?? [0, 1];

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
        'nid': nid,
        'avisar': avisar,
        'avisoDias': avisoDias,
        'avisoHora': avisoHora,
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
        nid: int.tryParse((j['nid'] ?? 0).toString()) ?? 0,
        avisar: j['avisar'] == true,
        avisoDias: (j['avisoDias'] is List) ? (j['avisoDias'] as List).map((e) => int.tryParse(e.toString()) ?? 0).toList() : <int>[0, 1],
        avisoHora: int.tryParse((j['avisoHora'] ?? 540).toString()) ?? 540,
      );
}

// =====================================================
//  CONTAS A PAGAR (despesas fixas) - usado na Agenda e nos avisos
// =====================================================

class ContaFixa {
  final String descricao;
  final String? fixaId;
  final DateTime venc; // só a data
  final double valor;
  final bool pago;
  final bool estimado; // valor ainda não confirmado
  final bool projetada; // ainda não virou lançamento (mês futuro)
  ContaFixa({
    required this.descricao,
    this.fixaId,
    required this.venc,
    required this.valor,
    required this.pago,
    this.estimado = false,
    this.projetada = false,
  });
}

// Junta as despesas fixas já lançadas com as dos próximos meses (projeção)
List<ContaFixa> _contasDasFixas(List<Fixa> fixas, List<Lancamento> todos, {int mesesAFrente = 6}) {
  final r = <ContaFixa>[];
  for (final l in todos) {
    if (l.tipo != 'gasto' || l.fixaId == null) continue;
    final d = DateTime.tryParse(l.data) ?? DateTime.now();
    r.add(ContaFixa(
      descricao: l.descricao,
      fixaId: l.fixaId,
      venc: DateTime(d.year, d.month, d.day),
      valor: l.valor,
      pago: l.pago,
      estimado: l.pendente,
    ));
  }
  final agora = DateTime.now();
  for (final f in fixas) {
    if (f.tipo == 'entrada' || !f.ativa) continue;
    var restante = f.meses > 0 ? f.meses - f.gerados.length : 1000000;
    for (var off = 0; off <= mesesAFrente; off++) {
      final m = DateTime(agora.year, agora.month + off, 1);
      final chave = _chaveMes(m);
      if (f.gerados.contains(chave)) continue;
      if (chave.compareTo(f.inicio) < 0) continue;
      if (restante <= 0) break;
      restante--;
      final ultimo = DateTime(m.year, m.month + 1, 0).day;
      final dia = f.dia > ultimo ? ultimo : f.dia;
      r.add(ContaFixa(
        descricao: f.descricao,
        fixaId: f.id,
        venc: DateTime(m.year, m.month, dia),
        valor: f.valor,
        pago: false,
        estimado: !f.valorFixo,
        projetada: true,
      ));
    }
  }
  r.sort((a, b) => a.venc.compareTo(b.venc));
  return r;
}

String _fmtReais(double v) {
  final neg = v < 0;
  final partes = v.abs().toStringAsFixed(2).split('.');
  final inteiro = partes[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.');
  return '${neg ? '-' : ''}R\$ $inteiro,${partes[1]}';
}

// =====================================================
//  BACKUP E RESTAURAÇÃO
// =====================================================

class Backup {
  static const List<String> _chavesTexto = ['lancamentos', 'fixas', 'limites', 'agenda', 'notas'];
  static const List<String> _chavesInt = ['agenda_prox_id', 'fixa_prox_nid'];

  static Future<String> gerarTexto() async {
    final p = await SharedPreferences.getInstance();
    final dados = <String, dynamic>{};
    for (final k in _chavesTexto) {
      final v = p.getString(k);
      if (v != null) dados[k] = v;
    }
    for (final k in _chavesInt) {
      final v = p.getInt(k);
      if (v != null) dados[k] = v;
    }
    final noturno = p.getBool('noturno');
    if (noturno != null) dados['noturno'] = noturno;
    return const JsonEncoder.withIndent('  ').convert({
      'app': 'meu_organizador',
      'versao': 1,
      'criado_em': DateTime.now().toIso8601String(),
      'dados': dados,
    });
  }

  static Future<void> marcarFeito() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('ultimo_backup', DateTime.now().toIso8601String());
  }

  static Future<String?> ultimoBackup() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getString('ultimo_backup');
    final d = s == null ? null : DateTime.tryParse(s);
    if (d == null) return null;
    return '${_dd(d)} às ${_hhmm(d)}';
  }

  // Devolve null se deu certo, ou o texto do problema
  static Future<String?> restaurar(String texto) async {
    try {
      final j = jsonDecode(texto);
      if (j is! Map || j['app'] != 'meu_organizador' || j['dados'] is! Map) {
        return 'Esse texto/arquivo não parece ser um backup do app.';
      }
      final dados = Map<String, dynamic>.from(j['dados'] as Map);
      for (final k in _chavesTexto) {
        final v = dados[k];
        if (v == null) continue;
        if (v is! String) return 'Backup com dados inválidos ($k).';
        final x = jsonDecode(v);
        if (k == 'limites') {
          if (x is! Map) return 'Backup com dados inválidos ($k).';
        } else if (x is! List) {
          return 'Backup com dados inválidos ($k).';
        }
      }
      final p = await SharedPreferences.getInstance();
      // avisos antigos saem; cada aba agenda os novos depois de recarregar
      await Notificacoes.cancelarTudo();
      for (final k in _chavesTexto) {
        final v = dados[k];
        if (v is String) {
          await p.setString(k, v);
        } else {
          await p.remove(k);
        }
      }
      for (final k in _chavesInt) {
        final v = dados[k];
        if (v is int) {
          await p.setInt(k, v);
        } else {
          await p.remove(k);
        }
      }
      if (dados['noturno'] is bool) await p.setBool('noturno', dados['noturno'] as bool);
      dadosRestaurados.value++;
      return null;
    } catch (_) {
      return 'Não consegui ler o backup. O arquivo está completo?';
    }
  }
}

Future<void> abrirBackup(BuildContext context) async {
  final ultimo = await Backup.ultimoBackup();
  if (!context.mounted) return;
  showModalBottomSheet(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text('Backup dos dados', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(ultimo == null ? 'Você ainda não fez nenhum backup.' : 'Último backup: $ultimo', style: const TextStyle(fontSize: 13)),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.save_alt),
            title: const Text('Salvar backup em arquivo'),
            subtitle: const Text('Orçamento, fixas, agenda e notas'),
            onTap: () {
              Navigator.pop(ctx);
              _salvarBackupArquivo(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.copy),
            title: const Text('Copiar backup como texto'),
            subtitle: const Text('Depois cole em um lugar seguro (e-mail, nuvem...)'),
            onTap: () {
              Navigator.pop(ctx);
              _copiarBackup(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Restaurar de um arquivo'),
            onTap: () {
              Navigator.pop(ctx);
              _restaurarDeArquivo(context);
            },
          ),
          ListTile(
            leading: const Icon(Icons.content_paste),
            title: const Text('Restaurar colando o texto'),
            onTap: () {
              Navigator.pop(ctx);
              _restaurarColando(context);
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

Future<void> _salvarBackupArquivo(BuildContext context) async {
  final msg = ScaffoldMessenger.of(context);
  final texto = await Backup.gerarTexto();
  final d = DateTime.now();
  final nome = 'backup_organizador_${d.year}${_two(d.month)}${_two(d.day)}.json';
  try {
    final caminho = await FilePicker.platform.saveFile(
      dialogTitle: 'Salvar backup',
      fileName: nome,
      bytes: Uint8List.fromList(utf8.encode(texto)),
    );
    if (caminho == null) {
      msg.showSnackBar(const SnackBar(content: Text('Backup cancelado')));
      return;
    }
    await Backup.marcarFeito();
    msg.showSnackBar(const SnackBar(content: Text('Backup salvo ✅')));
  } catch (_) {
    await Clipboard.setData(ClipboardData(text: texto));
    await Backup.marcarFeito();
    msg.showSnackBar(const SnackBar(content: Text('Não consegui salvar o arquivo, então copiei o backup como texto. Cole em um lugar seguro.')));
  }
}

Future<void> _copiarBackup(BuildContext context) async {
  final msg = ScaffoldMessenger.of(context);
  final texto = await Backup.gerarTexto();
  await Clipboard.setData(ClipboardData(text: texto));
  await Backup.marcarFeito();
  msg.showSnackBar(const SnackBar(content: Text('Backup copiado ✅ Cole em um lugar seguro (e-mail, nuvem...)')));
}

Future<void> _restaurarDeArquivo(BuildContext context) async {
  final msg = ScaffoldMessenger.of(context);
  try {
    final r = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    if (r == null || r.files.isEmpty) return;
    final bytes = r.files.single.bytes;
    if (bytes == null) {
      msg.showSnackBar(const SnackBar(content: Text('Não consegui ler esse arquivo')));
      return;
    }
    final texto = utf8.decode(bytes, allowMalformed: true);
    if (!context.mounted) return;
    await _confirmarRestauro(context, texto);
  } catch (_) {
    msg.showSnackBar(const SnackBar(content: Text('Erro ao abrir o arquivo')));
  }
}

Future<void> _restaurarColando(BuildContext context) async {
  final ctrl = TextEditingController();
  final area = await Clipboard.getData('text/plain');
  final colado = area?.text;
  if (colado != null && colado.contains('meu_organizador')) ctrl.text = colado;
  if (!context.mounted) return;
  final texto = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Colar backup'),
      content: TextField(
        controller: ctrl,
        maxLines: 6,
        decoration: const InputDecoration(hintText: 'Cole aqui o texto do backup', border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Continuar')),
      ],
    ),
  );
  if (texto == null || texto.trim().isEmpty) return;
  if (!context.mounted) return;
  await _confirmarRestauro(context, texto);
}

Future<void> _confirmarRestauro(BuildContext context, String texto) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Restaurar backup?'),
      content: const Text('Isso SUBSTITUI todos os dados atuais (orçamento, fixas, agenda e notas) pelos do backup.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Restaurar')),
      ],
    ),
  );
  if (ok != true) return;
  final erro = await Backup.restaurar(texto);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(erro ?? 'Backup restaurado ✅')));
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
    dadosRestaurados.addListener(_carregarTema);
  }

  @override
  void dispose() {
    dadosRestaurados.removeListener(_carregarTema);
    super.dispose();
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
      title: 'Meu Organizador',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple, brightness: Brightness.light),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple, brightness: Brightness.dark),
      ),
      themeMode: noturno ? ThemeMode.dark : ThemeMode.light,
      home: TelaRaiz(onTema: _mudarTema, noturno: noturno),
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
  int proxNidFixa = 1;
  bool _reagendandoAvisos = false;
  bool _avisosPendentes = false;
  String _assinaturaAvisos = '';
  DateTime mesAtual = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String busca = '';
  String filtroTipo = 'todos';
  late TabController tabCtrl;
  final textoCtrl = TextEditingController();
  final chatCtrl = ScrollController();
  // 0 = Assistente, 1 = Aplicativo
  int modo = 1;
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

  @override
  void initState() {
    super.initState();
    tabCtrl = TabController(length: 4, vsync: this);
    dadosRestaurados.addListener(_aoRestaurar);
    _carregar();
  }

  @override
  void dispose() {
    dadosRestaurados.removeListener(_aoRestaurar);
    tabCtrl.dispose();
    textoCtrl.dispose();
    chatCtrl.dispose();
    super.dispose();
  }

  // ---------- SALVAR / CARREGAR ----------

  void _aoRestaurar() {
    _carregar(primeira: false);
  }

  Future<void> _carregar({bool primeira = true}) async {
    final p = await SharedPreferences.getInstance();
    todos = <Lancamento>[];
    fixas = <Fixa>[];
    limites = <String, double>{};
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
    proxNidFixa = p.getInt('fixa_prox_nid') ?? 1;
    for (final f in fixas) {
      if (f.nid >= proxNidFixa) proxNidFixa = f.nid + 1;
    }
    var nidMudou = false;
    for (final f in fixas) {
      if (f.nid <= 0) {
        f.nid = proxNidFixa;
        proxNidFixa++;
        nidMudou = true;
      }
    }
    final mudou = _gerarFixas();
    if (mudou || nidMudou) await _salvar();
    if (mounted) {
      setState(() {});
      if (primeira) _lembreteInicial();
    }
    await _reagendarAvisosFixas(forcar: true);
  }

  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('lancamentos', jsonEncode(todos.map((e) => e.toJson()).toList()));
    await p.setString('fixas', jsonEncode(fixas.map((e) => e.toJson()).toList()));
    await p.setInt('fixa_prox_nid', proxNidFixa);
    orcamentoMudou.value++;
    _reagendarAvisosFixas();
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

  // ---------- AVISOS DAS DESPESAS FIXAS (notificação opcional) ----------

  int _idAviso(Fixa f, int deslocMes, int k) => 1100000000 + f.nid * 1000 + deslocMes * 10 + k;

  List<int> _idsPossiveis(Fixa f) => [
        for (var m = 0; m <= 6; m++)
          for (var k = 0; k < 10; k++) _idAviso(f, m, k),
      ];

  // Lista dos avisos que devem existir agora (só de contas ainda não pagas)
  List<Map<String, dynamic>> _planoAvisos() {
    final plano = <Map<String, dynamic>>[];
    final usados = <int>{};
    final agora = DateTime.now();
    final contas = _contasDasFixas(fixas, todos, mesesAFrente: 6);
    for (final c in contas) {
      if (c.pago || c.fixaId == null) continue;
      final f = _fixaPorId(c.fixaId);
      if (f == null || !f.avisar || f.nid <= 0) continue;
      final desloc = (c.venc.year - agora.year) * 12 + c.venc.month - agora.month;
      if (desloc < 0 || desloc > 6) continue;
      final dias = [...f.avisoDias];
      dias.sort();
      for (var i = 0; i < dias.length && i < 10; i++) {
        final k = dias[i];
        final quando = DateTime(c.venc.year, c.venc.month, c.venc.day - k, f.avisoHora ~/ 60, f.avisoHora % 60);
        if (!quando.isAfter(agora)) continue;
        final id = _idAviso(f, desloc, i);
        if (!usados.add(id)) continue;
        final quandoTxt = k == 0 ? 'vence hoje' : (k == 1 ? 'vence amanhã' : 'vence em $k dias');
        plano.add({
          'id': id,
          'quando': quando.millisecondsSinceEpoch,
          'titulo': '💸 ${c.descricao} $quandoTxt',
          'corpo': '${_fmtReais(c.valor)}${c.estimado ? ' (valor estimado)' : ''} • vencimento ${_ddmm(c.venc)}',
        });
      }
    }
    return plano;
  }

  Future<void> _reagendarAvisosFixas({bool forcar = false}) async {
    if (!Notificacoes.pronto) return;
    if (_reagendandoAvisos) {
      _avisosPendentes = true;
      return;
    }
    _reagendandoAvisos = true;
    var forca = forcar;
    try {
      do {
        _avisosPendentes = false;
        final plano = _planoAvisos();
        final assinatura = jsonEncode(plano);
        if (forca || assinatura != _assinaturaAvisos) {
          for (final f in fixas) {
            if (f.nid > 0) await Notificacoes.cancelarIds(_idsPossiveis(f));
          }
          for (final a in plano) {
            await Notificacoes.agendar(
              id: a['id'] as int,
              titulo: a['titulo'] as String,
              corpo: a['corpo'] as String,
              quando: DateTime.fromMillisecondsSinceEpoch(a['quando'] as int),
            );
          }
          _assinaturaAvisos = assinatura;
          forca = false;
        }
      } while (_avisosPendentes);
    } finally {
      _reagendandoAvisos = false;
    }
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
        e.valorPrevisto = valorAntes;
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
        onPressed: () => _reabrirPagamento(e),
      ),
    ));
  }

  // Volta a despesa para "a pagar" (para quando pagou a errada)
  void _reabrirPagamento(Lancamento e) {
    setState(() {
      e.pago = false;
      final prev = e.valorPrevisto;
      if (prev != null) {
        final f = _fixaPorId(e.fixaId);
        if (f != null && !f.valorFixo && f.valor == e.valor) f.valor = prev;
        e.valor = prev;
        e.pendente = true;
        e.valorPrevisto = null;
      }
    });
    _salvar();
  }

  Future<void> _desfazerPagamento(Lancamento e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Desfazer pagamento?'),
        content: Text('"${e.descricao}" (${fmtV(e.valor)}) volta para "a pagar" e o valor sai do que foi pago neste mês.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Desfazer pagamento')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    _reabrirPagamento(e);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('"${e.descricao}" voltou para a pagar')));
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
    bool avisar = editar?.avisar ?? false;
    final avisoDias = <int>{...(editar?.avisoDias ?? [0, 1])};
    int avisoHora = editar?.avisoHora ?? 540;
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
                if (tipo == 'gasto') ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('🔔 Avisar no celular (opcional)'),
                    subtitle: const Text('Notificação antes do vencimento, enquanto não estiver paga.'),
                    value: avisar,
                    onChanged: (v) {
                      setM(() => avisar = v);
                      if (v) Notificacoes.pedirPermissao();
                    },
                  ),
                  if (avisar) ...[
                    Wrap(
                      spacing: 6,
                      children: [0, 1, 2, 3, 7]
                          .map((d) => FilterChip(
                                label: Text(d == 0 ? 'No dia' : (d == 7 ? '1 semana antes' : (d == 1 ? '1 dia antes' : '$d dias antes'))),
                                selected: avisoDias.contains(d),
                                onSelected: (v) => setM(() {
                                  if (v) {
                                    avisoDias.add(d);
                                  } else {
                                    avisoDias.remove(d);
                                  }
                                }),
                              ))
                          .toList(),
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Horário do aviso: ${_two(avisoHora ~/ 60)}:${_two(avisoHora % 60)}'),
                      trailing: const Icon(Icons.access_time),
                      onTap: () async {
                        final p = await showTimePicker(context: ctx, initialTime: TimeOfDay(hour: avisoHora ~/ 60, minute: avisoHora % 60));
                        if (p != null) setM(() => avisoHora = p.hour * 60 + p.minute);
                      },
                    ),
                  ],
                ],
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
                    final diasAviso = avisoDias.toList();
                    diasAviso.sort();
                    if (diasAviso.isEmpty) diasAviso.add(0);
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
                        editar.avisar = tipo == 'gasto' && avisar;
                        editar.avisoDias = diasAviso;
                        editar.avisoHora = avisoHora;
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
                          nid: proxNidFixa,
                          avisar: tipo == 'gasto' && avisar,
                          avisoDias: diasAviso,
                          avisoHora: avisoHora,
                        ));
                        proxNidFixa++;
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
      Notificacoes.cancelarIds(_idsPossiveis(f));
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
          IconButton(icon: const Icon(Icons.backup), tooltip: 'Backup', onPressed: () => abrirBackup(context)),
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
                                  final fixaPaga = e.fixaId != null && e.tipo == 'gasto' && e.pago;
                                  final textoSub = '$marca${e.pagamento} • ${e.categoria}\n${fmtD(e.data)}$status$confirmar';
                                  return ListTile(
                                    title: Text(e.descricao),
                                    subtitle: fixaPaga
                                        ? Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(textoSub),
                                              Wrap(
                                                crossAxisAlignment: WrapCrossAlignment.center,
                                                spacing: 6,
                                                children: [
                                                  const Icon(Icons.check_circle, color: Colors.green, size: 18),
                                                  const Text('PAGO', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
                                                  TextButton.icon(
                                                    style: TextButton.styleFrom(
                                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                                      minimumSize: const Size(0, 30),
                                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                      foregroundColor: Colors.orange.shade800,
                                                    ),
                                                    onPressed: () => _desfazerPagamento(e),
                                                    icon: const Icon(Icons.undo, size: 16),
                                                    label: const Text('Desfazer pagamento'),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          )
                                        : Text(textoSub),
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
                                  final avisoTxt = (!ehEntrada && f.avisar) ? ' • 🔔 avisa' : '';
                                  return ListTile(
                                    title: Text('$icone ${f.descricao}', style: TextStyle(color: _fixaVigente(f) ? null : Colors.grey)),
                                    subtitle: Text('$diaTxt • ${f.categoria}\n$infoValor$duracao$estado$avisoTxt'),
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

  Compromisso({
    required this.id,
    required this.nid,
    required this.titulo,
    this.detalhes = '',
    required this.inicio,
    this.temHora = true,
    List<int>? lembretes,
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
      };

  factory Compromisso.fromJson(Map<String, dynamic> j) => Compromisso(
        id: (j['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
        nid: int.tryParse((j['nid'] ?? 0).toString()) ?? 0,
        titulo: (j['titulo'] ?? '').toString(),
        detalhes: (j['detalhes'] ?? '').toString(),
        inicio: (j['inicio'] ?? DateTime.now().toIso8601String()).toString(),
        temHora: j['temHora'] != false,
        lembretes: (j['lembretes'] is List) ? (j['lembretes'] as List).map((e) => int.tryParse(e.toString()) ?? 0).toList() : <int>[0],
      );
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
  String atualizada;

  Nota({
    required this.id,
    this.titulo = '',
    this.texto = '',
    this.ehLista = false,
    List<ItemLista>? itens,
    this.fixada = false,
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
        'atualizada': atualizada,
      };

  factory Nota.fromJson(Map<String, dynamic> j) => Nota(
        id: (j['id'] ?? DateTime.now().millisecondsSinceEpoch).toString(),
        titulo: (j['titulo'] ?? '').toString(),
        texto: (j['texto'] ?? '').toString(),
        ehLista: j['ehLista'] == true,
        itens: (j['itens'] is List) ? (j['itens'] as List).map((e) => ItemLista.fromJson(Map<String, dynamic>.from(e))).toList() : <ItemLista>[],
        fixada: j['fixada'] == true,
        atualizada: (j['atualizada'] ?? DateTime.now().toIso8601String()).toString(),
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
      await _plugin.initialize(settings: const InitializationSettings(android: android));
      pronto = true;
    } catch (_) {
      pronto = false;
    }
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
  }) async {
    if (!pronto) return;
    if (!quando.isAfter(DateTime.now())) return;
    // mesmo instante de tempo, escrito em UTC (assim não precisa descobrir o fuso do aparelho)
    final data = tz.TZDateTime.from(quando, tz.UTC);
    const detalhes = NotificationDetails(
      android: AndroidNotificationDetails(
        'agenda_lembretes',
        'Lembretes da agenda',
        channelDescription: 'Avisos dos seus compromissos',
        importance: Importance.max,
        priority: Priority.high,
      ),
    );
    try {
      await _plugin.zonedSchedule(
        id: id,
        title: titulo,
        body: corpo,
        scheduledDate: data,
        notificationDetails: detalhes,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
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
//  TELA RAIZ: 3 ABAS (Orçamento, Agenda, Notas)
// =====================================================

class TelaRaiz extends StatefulWidget {
  final Function(bool) onTema;
  final bool noturno;
  const TelaRaiz({super.key, required this.onTema, required this.noturno});
  @override
  State<TelaRaiz> createState() => _TelaRaizState();
}

class _TelaRaizState extends State<TelaRaiz> {
  int aba = 0;

  @override
  Widget build(BuildContext context) {
    final tecladoAberto = MediaQuery.of(context).viewInsets.bottom > 0;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: aba,
        children: [
          TelaPrincipal(onTema: widget.onTema, noturno: widget.noturno),
          TelaAgenda(onTema: widget.onTema, noturno: widget.noturno, onAbrirOrcamento: () => setState(() => aba = 0)),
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
  _PedidoAgenda({
    this.erro,
    this.titulo = '',
    DateTime? quando,
    this.temHora = true,
    this.lembretes = const [0],
    this.informouLembrete = false,
    this.anoAssumido = false,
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
    dadosRestaurados.addListener(_carregar);
    _carregar();
  }

  @override
  void dispose() {
    orcamentoMudou.removeListener(_recarregarContas);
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

  // ---------- NOTIFICAÇÕES ----------

  String _corpoLembrete(Compromisso c, int m) {
    final q = c.quando;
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
        titulo: '📅 ${c.titulo}',
        corpo: _corpoLembrete(c, m),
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

  _PedidoAgenda _interpretar(String texto) {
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
    if (!informou) {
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
    final palavras = sb.toString().split(RegExp(r'[\s,;.!?]+')).where((x) => x.isNotEmpty).toList();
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
    final b = StringBuffer('✅ Agendado!\n📌 ${c.titulo}\n🗓️ ${_diaSemanaCurto(q)}, ${_dd(q)}${c.temHora ? ' às ${_hhmm(q)}' : ' (dia todo)'}');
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
      setState(() => resposta = '🤖 Para apagar, toque no dia no calendário e use a lixeira 🗑️ ao lado do compromisso.');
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

  Widget _calendario(Map<String, List<Compromisso>> porDia, Map<String, List<ContaFixa>> contasPorDia) {
    final cs = Theme.of(context).colorScheme;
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

    return GestureDetector(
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
        ],
      ),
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
        title: Text(c.titulo),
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
          IconButton(icon: const Icon(Icons.notifications_active_outlined), tooltip: 'Testar notificação', onPressed: _testarNotificacao),
        ],
      ),
      body: Column(
        children: [
          if (!tecladoAberto) _calendario(porDia, contasPorDia),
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
    );
  }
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
    if (_deb?.isActive ?? false) {
      _deb!.cancel();
      _salvar();
    }
    super.dispose();
  }

  Future<void> _carregar() async {
    final p = await SharedPreferences.getInstance();
    notas = <Nota>[];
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
      if (n.vazia) notas.remove(n);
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
    _salvar();
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('"${n.titulo.trim().isEmpty ? (n.ehLista ? 'Lista' : 'Anotação') : n.titulo.trim()}" excluída'),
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
          if (n.ehLista) IconButton(icon: const Icon(Icons.cleaning_services), tooltip: 'Limpar concluídos', onPressed: _limparConcluidos),
        ],
      ),
      body: n.ehLista
          ? ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                campoTitulo,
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
                        onSubmitted: (v) {
                          _addItem(v);
                          novoFoco.requestFocus();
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
