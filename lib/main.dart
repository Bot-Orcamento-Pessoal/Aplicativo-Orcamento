import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';

void main() => runApp(const MeuApp());

class MeuApp extends StatelessWidget {
  const MeuApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Meu Orçamento',
      theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple)),
      home: const TelaPrincipal(),
    );
  }
}

class Lancamento {
  String descricao; double valor; String tipo; String categoria; String pagamento; String data;
  Lancamento({required this.descricao, required this.valor, required this.tipo, required this.categoria, required this.pagamento, required this.data});
  Map<String, dynamic> toJson() => {'descricao': descricao, 'valor': valor, 'tipo': tipo, 'categoria': categoria, 'pagamento': pagamento, 'data': data};
  factory Lancamento.fromJson(Map<String, dynamic> j) => Lancamento(descricao: j['descricao'] ?? '', valor: (j['valor'] ?? 0).toDouble(), tipo: j['tipo'] ?? 'gasto', categoria: j['categoria'] ?? 'Outros', pagamento: j['pagamento'] ?? 'dinheiro', data: j['data'] ?? DateTime.now().toIso8601String());
}

class TelaPrincipal extends StatefulWidget {
  const TelaPrincipal({super.key});
  @override
  State<TelaPrincipal> createState() => _TelaPrincipalState();
}

class _TelaPrincipalState extends State<TelaPrincipal> {
  List<Lancamento> todos = [];
  DateTime mesAtual = DateTime(DateTime.now().year, DateTime.now().month, 1);
  String busca = '';
  String filtroTipo = 'todos';

  final categorias = ['Mercado','Alimentação','Combustível','Manutenção','Transporte','Saúde','Lazer','Compras','Casa','Educação','Viagem','Outros','Salário'];
  final pagamentos = ['dinheiro','cartão','sodexo'];

  @override
  void initState() { super.initState(); _carregar(); }

  Future<void> _carregar() async {
    final prefs = await SharedPreferences.getInstance();
    final s = prefs.getString('lancamentos');
    if (s != null) { setState(() { todos = (jsonDecode(s) as List).map((e) => Lancamento.fromJson(e)).toList(); }); }
  }

  Future<void> _salvar() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lancamentos', jsonEncode(todos.map((e) => e.toJson()).toList()));
  }

  List<Lancamento> get filtrados {
    return todos.where((e) {
      final d = DateTime.tryParse(e.data) ?? DateTime.now();
      if (d.year != mesAtual.year || d.month != mesAtual.month) return false;
      if (filtroTipo != 'todos' && e.tipo != filtroTipo) return false;
      if (busca.isNotEmpty && !e.descricao.toLowerCase().contains(busca.toLowerCase())) return false;
      return true;
    }).toList()..sort((a,b) => b.data.compareTo(a.data));
  }

  double get totalEntradas => filtrados.where((e) => e.tipo == 'entrada').fold(0, (s,e) => s + e.valor);
  double get totalGastos => filtrados.where((e) => e.tipo == 'gasto').fold(0, (s,e) => s + e.valor);
  double get saldoMes => totalEntradas - totalGastos;
  double get saldoTotal => todos.where((e) => e.tipo == 'entrada').fold(0.0,(s,e)=>s+e.valor) - todos.where((e) => e.tipo == 'gasto').fold(0.0,(s,e)=>s+e.valor);

  String fmtData(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    return '${d.day.toString().padLeft(2,'0')}/${d.month.toString().padLeft(2,'0')}/${d.year} ${d.hour.toString().padLeft(2,'0')}:${d.minute.toString().padLeft(2,'0')}';
  }

  String fmtValor(double v) => 'R\$ ${v.toStringAsFixed(2).replaceAll('.', ',')}';
  String nomeMes(DateTime d) { const m = ['Janeiro','Fevereiro','Março','Abril','Maio','Junho','Julho','Agosto','Setembro','Outubro','Novembro','Dezembro']; return '${m[d.month-1]} ${d.year}'; }

  void _abrirForm({Lancamento? editar, String tipoPadrao = 'gasto'}) {
    final descCtrl = TextEditingController(text: editar?.descricao ?? '');
    final valorCtrl = TextEditingController(text: editar != null ? editar.valor.toStringAsFixed(2).replaceAll('.', ',') : '');
    String tipo = editar?.tipo ?? tipoPadrao;
    String categoria = editar?.categoria ?? 'Outros';
    String pagamento = editar?.pagamento ?? 'dinheiro';
    DateTime data = editar != null ? (DateTime.tryParse(editar.data) ?? DateTime.now()) : DateTime.now();

    showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setM) {
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom, left: 16, right: 16, top: 16),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(editar == null ? 'Novo lançamento' : 'Editar lançamento', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Descrição - ex: Almoço 35 #viagem', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            TextField(controller: valorCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor', border: OutlineInputBorder(), prefixText: 'R\$ ')),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: SegmentedButton<String>(segments: const [ButtonSegment(value: 'entrada', label: Text('Entrada')), ButtonSegment(value: 'gasto', label: Text('Gasto'))], selected: {tipo}, onSelectionChanged: (s) => setM(() => tipo = s.first))),
            ]),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(value: categorias.contains(categoria) ? categoria : 'Outros', decoration: const InputDecoration(labelText: 'Categoria', border: OutlineInputBorder()), items: categorias.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setM(() => categoria = v ?? 'Outros')),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(value: pagamento, decoration: const InputDecoration(labelText: 'Pagamento', border: OutlineInputBorder()), items: pagamentos.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) => setM(() => pagamento = v ?? 'dinheiro')),
            const SizedBox(height: 10),
            ListTile(title: Text('Data: ${fmtData(data.toIso8601String())}'), trailing: const Icon(Icons.calendar_today), onTap: () async { final p = await showDatePicker(context: ctx, initialDate: data, firstDate: DateTime(2020), lastDate: DateTime(2030)); if (p != null) setM(() => data = DateTime(p.year, p.month, p.day, data.hour, data.minute)); }),
            const SizedBox(height: 10),
            ElevatedButton(onPressed: () {
              final valor = double.tryParse(valorCtrl.text.replaceAll('R\$','').replaceAll('.','').replaceAll(',','.').trim()) ?? 0;
              if (descCtrl.text.trim().isEmpty || valor <= 0) return;
              var desc = descCtrl.text.trim();
              // Suporte a #categoria no texto, igual no Telegram
              final reg = RegExp(r'#(\w+)');
              final m = reg.firstMatch(desc);
              if (m != null) { final tag = m.group(1)!.toLowerCase(); final achada = categorias.firstWhere((c) => c.toLowerCase().startsWith(tag), orElse: () => categoria); categoria = achada; desc = desc.replaceAll(reg, '').trim(); }
              final novo = Lancamento(descricao: desc, valor: valor, tipo: tipo, categoria: categoria, pagamento: pagamento, data: data.toIso8601String());
              setState(() { if (editar != null) { final i = todos.indexOf(editar); todos[i] = novo; } else { todos.add(novo); } });
              _salvar(); Navigator.pop(ctx);
            }, child: Text(editar == null ? 'Salvar' : 'Salvar edição')),
            const SizedBox(height: 20),
          ])),
        );
      });
    });
  }

  Future<void> _importarCSV() async {
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['csv','txt']);
      if (r == null || r.files.single.path == null) return;
      final texto = await File(r.files.single.path!).readAsString();
      int importados = 0;
      for (final linha in const LineSplitter().convert(texto)) {
        if (linha.trim().isEmpty) continue;
        final p = linha.split(';').length > 1 ? linha.split(';') : linha.split(',');
        if (p.length < 2) continue;
        if (p[0].toLowerCase().contains('descricao')) continue;
        final desc = p[0].trim();
        final valor = double.tryParse(p[1].trim().replaceAll('R\$','').replaceAll('.','').replaceAll(',','.')) ?? 0;
        if (valor == 0) continue;
        String tipo = 'gasto';
        if (p.length > 2 && (p[2].toLowerCase().contains('entrada') || p[2].toLowerCase().contains('income') || p[2].toLowerCase().contains('receita'))) tipo = 'entrada';
        String cat = p.length > 3 ? p[3].trim() : 'Outros';
        String data = DateTime.now().toIso8601String();
        if (p.length > 4) { final d = DateTime.tryParse(p[4].trim()); if (d != null) data = d.toIso8601String(); }
        todos.add(Lancamento(descricao: desc, valor: valor.abs(), tipo: tipo, categoria: cat.isEmpty ? 'Outros' : cat, pagamento: 'dinheiro', data: data));
        importados++;
      }
      setState(() {}); _salvar();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$importados lançamentos importados!')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erro ao importar: $e'))); }
  }

  Map<String,double> get porCategoria {
    final m = <String,double>{};
    for (final e in filtrados.where((x) => x.tipo == 'gasto')) { m[e.categoria] = (m[e.categoria] ?? 0) + e.valor; }
    return m;
  }

  @override
  Widget build(BuildContext context) {
    final maxCat = porCategoria.values.isEmpty ? 1 : porCategoria.values.reduce((a,b) => a > b ? a : b);
    return Scaffold(
      appBar: AppBar(title: const Text('Meu Orçamento'), actions: [IconButton(icon: const Icon(Icons.delete_forever), onPressed: () async { final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(title: const Text('Apagar tudo do mês?'), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Não')), TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sim'))])); if (ok == true) { setState(() { todos.removeWhere((e) { final d = DateTime.tryParse(e.data) ?? DateTime.now(); return d.year == mesAtual.year && d.month == mesAtual.month; }); }); _salvar(); } })]),
      body: Column(children: [
        Container(margin: const EdgeInsets.all(12), padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.deepPurple.shade50, borderRadius: BorderRadius.circular(16)), child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => mesAtual = DateTime(mesAtual.year, mesAtual.month - 1, 1))), Text(nomeMes(mesAtual), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => mesAtual = DateTime(mesAtual.year, mesAtual.month + 1, 1)))]),
          Text('Saldo total: ${fmtValor(saldoTotal)}', style: const TextStyle(fontSize: 16)),
          Text('Saldo do mês: ${fmtValor(saldoMes)}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: saldoMes < 0 ? Colors.red : Colors.green)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [Text('Entradas\n${fmtValor(totalEntradas)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.green)), Text('Gastos\n${fmtValor(totalGastos)}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.red))]),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
          Expanded(child: ElevatedButton.icon(onPressed: _importarCSV, icon: const Icon(Icons.upload_file), label: const Text('Importar CSV do Telegram'))),
          const SizedBox(width: 8),
          Expanded(child: ElevatedButton.icon(onPressed: () => _abrirForm(tipoPadrao: 'entrada'), icon: const Icon(Icons.add), label: const Text('💰 Entrada'))),
          const SizedBox(width: 8),
          Expanded(child: ElevatedButton.icon(onPressed: () => _abrirForm(tipoPadrao: 'gasto'), icon: const Icon(Icons.remove), label: const Text('💸 Gasto'))),
        ])),
        Padding(padding: const EdgeInsets.all(12), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar...', border: OutlineInputBorder()), onChanged: (v) => setState(() => busca = v))),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [FilterChip(label: const Text('Todos'), selected: filtroTipo == 'todos', onSelected: (_) => setState(() => filtroTipo = 'todos')), const SizedBox(width: 6), FilterChip(label: const Text('Entradas'), selected: filtroTipo == 'entrada', onSelected: (_) => setState(() => filtroTipo = 'entrada')), const SizedBox(width: 6), FilterChip(label: const Text('Gastos'), selected: filtroTipo == 'gasto', onSelected: (_) => setState(() => filtroTipo = 'gasto'))])),
        if (porCategoria.isNotEmpty) Container(margin: const EdgeInsets.all(12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(border: Border.all(color: Colors.grey.shade300), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Gastos por categoria', style: TextStyle(fontWeight: FontWeight.bold)), const SizedBox(height: 8), ...porCategoria.entries.map((e) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [SizedBox(width: 110, child: Text(e.key)), Expanded(child: LinearProgressIndicator(value: e.value / maxCat, minHeight: 10)), const SizedBox(width: 8), Text(fmtValor(e.value))])))])),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Align(alignment: Alignment.centerLeft, child: Text('Lançamentos', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))),
        Expanded(child: filtrados.isEmpty ? const Center(child: Text('Nenhum lançamento neste mês')) : ListView.builder(itemCount: filtrados.length, itemBuilder: (_, i) { final e = filtrados[i]; return ListTile(title: Text(e.descricao), subtitle: Text('${e.pagamento} • ${e.categoria}\n${fmtData(e.data)}'), isThreeLine: true, trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(fmtValor(e.valor), style: TextStyle(color: e.tipo == 'entrada' ? Colors.green : Colors.red, fontWeight: FontWeight.bold)), IconButton(icon: const Icon(Icons.edit, size: 20), onPressed: () => _abrirForm(editar: e)), IconButton(icon: const Icon(Icons.delete, size: 20, color: Colors.red), onPressed: () { setState(() => todos.remove(e)); _salvar(); })]), onTap: () => _abrirForm(editar: e)); })),
      ]),
      floatingActionButton: FloatingActionButton(onPressed: () => _abrirForm(), child: const Icon(Icons.add)),
    );
  }
}