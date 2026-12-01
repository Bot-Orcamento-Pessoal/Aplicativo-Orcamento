import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const MyApp());

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Meu Orçamento',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class Gasto {
  String desc; double valor; String tipo; String data;
  Gasto(this.desc, this.valor, this.tipo, this.data);
  Map<String, dynamic> toJson() => {'desc': desc, 'valor': valor, 'tipo': tipo, 'data': data};
  factory Gasto.fromJson(Map<String, dynamic> j) => Gasto(j['desc'] ?? '', (j['valor'] ?? 0).toDouble(), j['tipo'] ?? 'dinheiro', j['data'] ?? '');
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  double saldo = 0;
  List<Gasto> gastos = [];
  List<Gasto> despesas = [];

  @override
  void initState() { super.initState(); _carregar(); }

  Future<void> _carregar() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      saldo = p.getDouble('saldo') ?? 0;
      gastos = (jsonDecode(p.getString('gastos') ?? '[]') as List).map((e) => Gasto.fromJson(e)).toList();
      despesas = (jsonDecode(p.getString('despesas') ?? '[]') as List).map((e) => Gasto.fromJson(e)).toList();
    });
  }

  Future<void> _salvar() async {
    final p = await SharedPreferences.getInstance();
    await p.setDouble('saldo', saldo);
    await p.setString('gastos', jsonEncode(gastos.map((e) => e.toJson()).toList()));
    await p.setString('despesas', jsonEncode(despesas.map((e) => e.toJson()).toList()));
  }

  double get totalGastos => gastos.fold(0, (s, g) => s + g.valor);

  Future<void> _importarCSV() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null || result.files.single.path == null) return;
    final conteudo = await File(result.files.single.path!).readAsString();
    int qtd = 0;
    for (var linha in const LineSplitter().convert(conteudo)) {
      if (linha.trim().isEmpty || linha.startsWith('tipo')) continue;
      final partes = linha.split(',');
      if (partes.length < 3) continue;
      final tipo = partes[0].trim().toLowerCase();
      final desc = partes[1].trim();
      final valor = double.tryParse(partes[2].trim().replaceAll('R\$', '').replaceAll(',', '.')) ?? 0;
      final resto = partes.length > 3 ? partes[3].trim() : '';
      if (tipo == 'despesa') {
        despesas.add(Gasto(desc, valor, resto.isEmpty ? 'pendente' : resto, ''));
      } else {
        gastos.add(Gasto(desc, valor, tipo == 'gasto' ? 'dinheiro' : tipo, resto));
        if (tipo == 'gasto' || tipo == 'dinheiro') saldo -= valor;
      }
      qtd++;
    }
    await _salvar();
    setState(() {});
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$qtd itens importados!')));
  }

  void _adicionarGasto() {
    final descC = TextEditingController();
    final valorC = TextEditingController();
    String tipo = 'dinheiro';
    showDialog(context: context, builder: (c) => AlertDialog(
      title: const Text('Novo gasto'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: descC, decoration: const InputDecoration(labelText: 'Descrição ex: mercado')),
        TextField(controller: valorC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Valor ex: 50')),
        DropdownButton<String>(value: tipo, isExpanded: true, items: const [
          DropdownMenuItem(value: 'dinheiro', child: Text('Dinheiro / Débito')),
          DropdownMenuItem(value: 'cartao', child: Text('Cartão')),
          DropdownMenuItem(value: 'sodexo', child: Text('Sodexo')),
        ], onChanged: (v) => tipo = v ?? 'dinheiro'),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        ElevatedButton(onPressed: () {
          final v = double.tryParse(valorC.text.replaceAll(',', '.')) ?? 0;
          if (v > 0) {
            setState(() {
              gastos.add(Gasto(descC.text.isEmpty ? 'Gasto' : descC.text, v, tipo, DateTime.now().toString().substring(0, 10)));
              if (tipo == 'dinheiro') saldo -= v;
            });
            _salvar();
          }
          Navigator.pop(c);
        }, child: const Text('Salvar'))],
    ));
  }

  void _adicionarSaldo() {
    final valorC = TextEditingController();
    showDialog(context: context, builder: (c) => AlertDialog(
      title: const Text('Adicionar saldo / entrada'),
      content: TextField(controller: valorC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Valor ex: 3000')),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        ElevatedButton(onPressed: () {
          final v = double.tryParse(valorC.text.replaceAll(',', '.')) ?? 0;
          setState(() => saldo += v);
          _salvar();
          Navigator.pop(c);
        }, child: const Text('Salvar'))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Meu Orçamento'), backgroundColor: Theme.of(context).colorScheme.inversePrimary),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
          const Text('Saldo atual', style: TextStyle(fontSize: 16)),
          Text('R\$ ${saldo.toStringAsFixed(2)}', style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
          Text('Total gastos: R\$ ${totalGastos.toStringAsFixed(2)}'),
        ]))),
        const SizedBox(height: 12),
        ElevatedButton.icon(onPressed: _importarCSV, icon: const Icon(Icons.upload_file), label: const Text('Importar CSV do Telegram')),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: ElevatedButton(onPressed: _adicionarSaldo, child: const Text('💰 Entrada'))),
          const SizedBox(width: 8),
          Expanded(child: ElevatedButton(onPressed: _adicionarGasto, child: const Text('💸 Gasto'))),
        ]),
        const SizedBox(height: 16),
        const Text('Gastos', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ...gastos.reversed.map((g) => ListTile(title: Text(g.desc), subtitle: Text('${g.tipo} - ${g.data}'), trailing: Text('R\$ ${g.valor.toStringAsFixed(2)}'))),
        const SizedBox(height: 16),
        const Text('Despesas', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        ...despesas.map((d) => ListTile(title: Text(d.desc), subtitle: Text(d.tipo), trailing: Text('R\$ ${d.valor.toStringAsFixed(2)}'))),
      ]),
      floatingActionButton: FloatingActionButton(onPressed: _adicionarGasto, child: const Icon(Icons.add)),
    );
  }
}