part of 'main.dart';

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
  int? parcelaNum; // compra parcelada no cartão: número desta parcela
  int? parcelaTotal; // compra parcelada no cartão: total de parcelas
  String? compraId; // liga todas as parcelas da mesma compra
  String? comprovante; // nome do arquivo do comprovante de pagamento (guardado na pasta do app)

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
    this.parcelaNum,
    this.parcelaTotal,
    this.compraId,
    this.comprovante,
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
        'parcelaNum': parcelaNum,
        'parcelaTotal': parcelaTotal,
        'compraId': compraId,
        'comprovante': comprovante,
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
        parcelaNum: j['parcelaNum'] == null ? null : int.tryParse(j['parcelaNum'].toString()),
        parcelaTotal: j['parcelaTotal'] == null ? null : int.tryParse(j['parcelaTotal'].toString()),
        compraId: j['compraId']?.toString(),
        comprovante: j['comprovante']?.toString(),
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
    if (l.tipo != 'gasto' || (l.fixaId == null && l.parcelaTotal == null)) continue;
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

// Dia do mês (se o mês for mais curto, usa o último dia)
DateTime _diaNoMes(DateTime mes, int dia) {
  final ultimo = DateTime(mes.year, mes.month + 1, 0).day;
  return DateTime(mes.year, mes.month, dia > ultimo ? ultimo : dia);
}

// Vencimento de cada parcela de uma compra no cartão, de acordo com o fechamento e o vencimento da fatura
List<DateTime> _vencimentosParcelas(DateTime compra, int fecha, int vence, int n) {
  // comprou depois do fechamento: entra na fatura do mês seguinte
  final mesFatura = DateTime(compra.year, compra.month + (compra.day > fecha ? 1 : 0), 1);
  // vencimento depois do fechamento: vence no mesmo mês; senão, no mês seguinte
  final primeiro = DateTime(mesFatura.year, mesFatura.month + (vence > fecha ? 0 : 1), 1);
  return [for (var i = 0; i < n; i++) _diaNoMes(DateTime(primeiro.year, primeiro.month + i, 1), vence)];
}

// =====================================================
//  BACKUP E RESTAURAÇÃO
// =====================================================

class Backup {
  static const List<String> _chavesTexto = ['lancamentos', 'fixas', 'limites', 'agenda', 'notas'];
  static const List<String> _chavesInt = ['agenda_prox_id', 'fixa_prox_nid', 'cartao_fecha', 'cartao_vence', 'aba_inicial'];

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
            child: Align(alignment: Alignment.centerLeft, child: Text('Backup e ajustes', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(ultimo == null ? 'Você ainda não fez nenhum backup.' : 'Último backup: $ultimo', style: const TextStyle(fontSize: 13)),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.home_outlined),
            title: const Text('Tela inicial do app'),
            subtitle: const Text('Escolha qual aba abre primeiro'),
            onTap: () {
              Navigator.pop(ctx);
              _escolherTelaInicial(context);
            },
          ),
          const Divider(height: 1),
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

Future<void> _escolherTelaInicial(BuildContext context) async {
  final p = await SharedPreferences.getInstance();
  var atual = p.getInt('aba_inicial') ?? 0;
  if (!context.mounted) return;
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setM) {
        Widget op(int i, IconData icone, String nome) => ListTile(
              leading: Icon(icone),
              title: Text(nome),
              trailing: atual == i ? const Icon(Icons.check_circle, color: Color(0xFF22C55E)) : null,
              onTap: () async {
                await p.setInt('aba_inicial', i);
                abaInicial = i;
                setM(() => atual = i);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Pronto! Da próxima vez o app abre em $nome')));
                }
              },
            );
        return AlertDialog(
          title: const Text('Tela inicial do app'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              op(0, Icons.account_balance_wallet_outlined, 'Orçamento'),
              op(1, Icons.calendar_month_outlined, 'Agenda'),
              op(2, Icons.sticky_note_2_outlined, 'Notas'),
            ],
          ),
        );
      },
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
    tabCtrl = TabController(length: 5, vsync: this);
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
              destino: 'f',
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
    final cs = Theme.of(context).colorScheme;

    // versão pequena (usada dentro do modo Assistente)
    if (compacto) {
      Widget coluna(String rotulo, double v, Color cor) => Column(
            children: [
              Text(rotulo, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              const SizedBox(height: 2),
              Text(fmtV(v), style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: cor)),
            ],
          );
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(titulo, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(fmtV(saldoMes), style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: saldoMes < 0 ? Colors.red : const Color(0xFF16A34A))),
          Text('Saldo total: ${fmtV(saldoTotal)}', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              coluna('Entradas', ent, const Color(0xFF16A34A)),
              coluna('Gastos', gas, Colors.red),
              coluna('A pagar', aPagar, Colors.orange.shade800),
            ],
          ),
        ],
      );
    }

    // card verde clarinho com número grande
    const sombra = <Shadow>[Shadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1))];
    Widget mini(String rotulo, double v) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(rotulo, style: const TextStyle(fontSize: 11, color: Color(0xFFF0FDF4), shadows: sombra)),
            Text(fmtV(v), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white, shadows: sombra)),
          ],
        );
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF63C282), Color(0xFFA4DDB6)],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Color(0x1F22C55E), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white, shadows: sombra)),
          Text(
            fmtV(saldoMes),
            style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: saldoMes < 0 ? const Color(0xFFB91C1C) : Colors.white, shadows: sombra),
          ),
          Text('Saldo total: ${fmtV(saldoTotal)}', style: const TextStyle(fontSize: 11, color: Colors.white, shadows: sombra)),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [mini('Entradas', ent), mini('Gastos', gas), mini('A pagar', aPagar)],
          ),
        ],
      ),
    );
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
    final mostrarPago = editar != null && (editar.fixaId != null || editar.parcelaTotal != null);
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
                      parcelaNum: editar?.parcelaNum,
                      parcelaTotal: editar?.parcelaTotal,
                      compraId: editar?.compraId,
                      comprovante: editar?.comprovante,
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

  void _excluir(Lancamento e, {bool direto = false}) {
    if (!direto && e.compraId != null && todos.any((x) => x != e && x.compraId == e.compraId)) {
      _perguntarExcluirParcelas(e);
      return;
    }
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

  // ---------- COMPRA PARCELADA NO CARTÃO ----------

  Future<void> _perguntarExcluirParcelas(Lancamento e) async {
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Excluir parcela'),
        content: Text('"${e.descricao}" faz parte de uma compra parcelada.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'uma'), child: const Text('Só esta')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'todas'), child: const Text('Todas')),
        ],
      ),
    );
    if (r == null || !mounted) return;
    if (r == 'uma') {
      _excluir(e, direto: true);
      return;
    }
    final parcelas = todos.where((x) => x.compraId == e.compraId).toList();
    setState(() => todos.removeWhere((x) => x.compraId == e.compraId));
    _salvar();
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${parcelas.length} parcelas excluídas'),
      action: SnackBarAction(
        label: 'Desfazer',
        onPressed: () {
          setState(() => todos.addAll(parcelas));
          _salvar();
        },
      ),
    ));
  }

  Future<void> _abrirFormParcelado() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final descCtrl = TextEditingController();
    final valorCtrl = TextEditingController();
    final parcCtrl = TextEditingController(text: '2');
    final fechaCtrl = TextEditingController(text: (prefs.getInt('cartao_fecha') ?? 25).toString());
    final venceCtrl = TextEditingController(text: (prefs.getInt('cartao_vence') ?? 5).toString());
    String categoria = 'Compras';
    DateTime data = DateTime.now();
    String erro = '';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final total = _lerValor(valorCtrl.text);
          final n = int.tryParse(parcCtrl.text.trim()) ?? 0;
          final fecha = int.tryParse(fechaCtrl.text.trim()) ?? 0;
          final vence = int.tryParse(venceCtrl.text.trim()) ?? 0;
          var previa = '';
          if (total != null && total > 0 && n >= 2 && n <= 60 && fecha >= 1 && fecha <= 31 && vence >= 1 && vence <= 31) {
            final venc = _vencimentosParcelas(data, fecha, vence, n);
            final base = (total * 100).round() ~/ n;
            previa = '$n x de ${fmtV(base / 100)}\n1ª parcela vence em ${_dd(venc.first)} • última em ${_dd(venc.last)}';
          }
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('💳 Compra parcelada no cartão', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('Não desconta do saldo agora: cada parcela aparece no mês da fatura como "a pagar".', style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 12),
                  TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Descrição (ex: Notebook)', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: valorCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Valor total', border: OutlineInputBorder(), prefixText: 'R\$ '),
                          onChanged: (_) => setM(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: parcCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Parcelas', border: OutlineInputBorder()),
                          onChanged: (_) => setM(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: categoria,
                    decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()),
                    items: categoriasGasto.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                    onChanged: (v) => setM(() => categoria = v ?? 'Compras'),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('Data da compra: ${fmtD(data.toIso8601String())}'),
                    trailing: const Icon(Icons.calendar_today),
                    onTap: () async {
                      final p = await showDatePicker(context: ctx, initialDate: data, firstDate: DateTime(2020), lastDate: DateTime(2035));
                      if (p != null) setM(() => data = p);
                    },
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: fechaCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Fatura fecha dia', border: OutlineInputBorder()),
                          onChanged: (_) => setM(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: venceCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Fatura vence dia', border: OutlineInputBorder()),
                          onChanged: (_) => setM(() {}),
                        ),
                      ),
                    ],
                  ),
                  if (previa.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(previa, style: TextStyle(fontWeight: FontWeight.bold, color: Theme.of(ctx).colorScheme.primary)),
                    ),
                  if (erro.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(erro, style: const TextStyle(color: Colors.red))),
                  const SizedBox(height: 10),
                  ElevatedButton(
                    onPressed: () async {
                      if (descCtrl.text.trim().isEmpty || total == null || total <= 0) {
                        setM(() => erro = 'Preencha a descrição e o valor total');
                        return;
                      }
                      if (n < 2 || n > 60) {
                        setM(() => erro = 'Número de parcelas: de 2 a 60');
                        return;
                      }
                      if (fecha < 1 || fecha > 31 || vence < 1 || vence > 31) {
                        setM(() => erro = 'Dias de fechamento e vencimento: de 1 a 31');
                        return;
                      }
                      final venc = _vencimentosParcelas(data, fecha, vence, n);
                      final centavos = (total * 100).round();
                      final base = centavos ~/ n;
                      final ultima = centavos - base * (n - 1);
                      final compraId = DateTime.now().millisecondsSinceEpoch.toString();
                      final novas = <Lancamento>[
                        for (var i = 0; i < n; i++)
                          Lancamento(
                            descricao: '${descCtrl.text.trim()} (${i + 1}/$n)',
                            valor: (i == n - 1 ? ultima : base) / 100,
                            tipo: 'gasto',
                            categoria: categoria,
                            pagamento: 'cartão',
                            data: venc[i].toIso8601String(),
                            pago: false,
                            parcelaNum: i + 1,
                            parcelaTotal: n,
                            compraId: compraId,
                          ),
                      ];
                      await prefs.setInt('cartao_fecha', fecha);
                      await prefs.setInt('cartao_vence', vence);
                      if (!mounted) return;
                      setState(() {
                        todos.addAll(novas);
                        mesAtual = DateTime(venc.first.year, venc.first.month, 1);
                      });
                      tabCtrl.animateTo(4);
                      _salvar();
                      if (ctx.mounted) Navigator.pop(ctx);
                      _aviso('💳 $n parcelas criadas: a 1ª vence em ${_dd(venc.first)}');
                    },
                    child: const Text('Salvar parcelas'),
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

  // ---------- ABA PARCELADOS (compras no cartão) ----------

  // "Notebook (2/10)" vira "Notebook"
  String _nomeCompra(String descricao) {
    final m = RegExp(r'^(.*) \(\d+/\d+\)$').firstMatch(descricao);
    return m != null ? m.group(1)! : descricao;
  }

  Widget _cartaoCompra(List<Lancamento> l) {
    final primeira = l.first;
    final n = primeira.parcelaTotal ?? l.length;
    final total = l.fold<double>(0, (s, e) => s + e.valor);
    final pagas = l.where((e) => e.pago).length;
    final faltam = l.where((e) => !e.pago).toList();
    final restante = faltam.fold<double>(0, (s, e) => s + e.valor);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(_nomeCompra(primeira.descricao), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                Text(fmtV(total), style: const TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            const SizedBox(height: 4),
            Text('$n parcelas de ${fmtV(primeira.valor)} • $pagas paga(s) • falta ${fmtV(restante)}', style: const TextStyle(fontSize: 13)),
            if (faltam.isNotEmpty) Text('Próxima: parcela ${faltam.first.parcelaNum} de $n, vence ${fmtD(faltam.first.data)}', style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: n == 0 ? 0 : pagas / n, minHeight: 6, borderRadius: BorderRadius.circular(3)),
          ],
        ),
      ),
    );
  }

  Widget _abaParcelados() {
    final cs = Theme.of(context).colorScheme;
    final doMes = filtradosMes(mesAtual).where((e) => e.tipo == 'gasto' && e.parcelaTotal != null).toList();
    doMes.sort((a, b) => a.data.compareTo(b.data));
    final totalMes = doMes.fold<double>(0, (s, e) => s + e.valor);
    final pagoMes = doMes.where((e) => e.pago).fold<double>(0, (s, e) => s + e.valor);

    // todas as compras parceladas, de qualquer mês
    final grupos = <String, List<Lancamento>>{};
    for (final e in todos) {
      if (e.parcelaTotal == null) continue;
      grupos.putIfAbsent(e.compraId ?? e.descricao, () => <Lancamento>[]).add(e);
    }
    final compras = grupos.values.toList();
    for (final l in compras) {
      l.sort((a, b) => (a.parcelaNum ?? 0).compareTo(b.parcelaNum ?? 0));
    }
    compras.sort((a, b) => a.first.data.compareTo(b.first.data));

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Parcelas de ${nomeMes(mesAtual)}', style: TextStyle(fontSize: 13, color: cs.onPrimaryContainer)),
              Text(fmtV(totalMes), style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: cs.onPrimaryContainer)),
              Text('${doMes.length} parcela(s) • pago ${fmtV(pagoMes)} • a pagar ${fmtV(totalMes - pagoMes)}', style: TextStyle(fontSize: 13, color: cs.onPrimaryContainer)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (doMes.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Nenhuma parcela neste mês.')),
        for (final e in doMes)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.credit_card),
              title: Text(_nomeCompra(e.descricao)),
              subtitle: Text('Parcela ${e.parcelaNum} de ${e.parcelaTotal} • vence ${fmtD(e.data)}'),
              trailing: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(fmtV(e.valor), style: TextStyle(fontWeight: FontWeight.bold, color: e.pago ? Colors.green : Colors.orange.shade800)),
                  if (e.pago)
                    const Text('✅ PAGO', style: TextStyle(fontSize: 12, color: Colors.green, fontWeight: FontWeight.bold))
                  else
                    SizedBox(
                      height: 28,
                      child: TextButton(
                        style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(0, 28), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                        onPressed: () => _pagar(e),
                        child: const Text('Pagar'),
                      ),
                    ),
                ],
              ),
              onTap: () => _abrirForm(editar: e),
            ),
          ),
        const SizedBox(height: 16),
        const Text('Todas as compras parceladas', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (compras.isEmpty) const Text('Nenhuma compra parcelada ainda. Use o botão "Parcelado" na tela principal.'),
        for (final l in compras) _cartaoCompra(l),
      ],
    );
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
      duration: const Duration(seconds: 8),
      action: SnackBarAction(
        label: 'Anexar comprovante',
        onPressed: () => anexarComprovante(context, e, () {
          setState(() {});
          _salvar();
        }),
      ),
    ));
  }

  // Volta a despesa para "a pagar" (para quando pagou a errada)
  void _reabrirPagamento(Lancamento e) {
    final comp = e.comprovante;
    if (comp != null) Comprovantes.apagar(comp);
    setState(() {
      e.pago = false;
      e.comprovante = null;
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
          if (modo == 0) ..._telaAssistente(context, tecladoAberto, mesReal, alertasReal) else ...[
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
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: const TextStyle(fontSize: 13),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => _abrirForm(tipoPadrao: 'entrada'),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Entrada'),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: const TextStyle(fontSize: 13),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => _abrirForm(tipoPadrao: 'gasto'),
                      icon: const Icon(Icons.remove, size: 16),
                      label: const Text('Gasto'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: const TextStyle(fontSize: 13),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _abrirFormParcelado,
                      icon: const Icon(Icons.credit_card, size: 16),
                      label: const Text('Parcelado'),
                    ),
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
              tabs: const [Tab(text: 'Lançamentos'), Tab(text: 'Resumos'), Tab(text: 'Comparar'), Tab(text: 'Fixas'), Tab(text: 'Parcelados')],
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
                                  final marca = e.fixaId != null ? '🔁 ' : (e.parcelaTotal != null ? '💳 ' : '');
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
                                  final fixaPaga = (e.fixaId != null || e.parcelaTotal != null) && e.tipo == 'gasto' && e.pago;
                                  final textoSub = '$marca${e.pagamento} • ${e.categoria}${e.parcelaTotal != null ? ' • parcela ${e.parcelaNum} de ${e.parcelaTotal}' : ''}\n${fmtD(e.data)}$status$confirmar';
                                  return Card(
                                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                    clipBehavior: Clip.antiAlias,
                                    child: ListTile(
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
                                                  ComprovanteBotao(
                                                    lancamento: e,
                                                    onMudou: () {
                                                      setState(() {});
                                                      _salvar();
                                                    },
                                                  ),
                                                ],
                                              ),
                                            ],
                                          )
                                        : Text(textoSub),
                                    isThreeLine: true,
                                    trailing: Row(mainAxisSize: MainAxisSize.min, children: botoes),
                                    onTap: () => _abrirForm(editar: e),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),

                  // ---------- ABA RESUMOS ----------
                  SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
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
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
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

                  // ---------- ABA PARCELADOS ----------
                  _abaParcelados(),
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
