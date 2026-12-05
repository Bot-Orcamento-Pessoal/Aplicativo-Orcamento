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
import 'dart:io';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';


part 'orcamento.dart';
part 'agenda.dart';
part 'notas.dart';
part 'assistente.dart';
part 'comprovante.dart';


Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  abaInicial = prefs.getInt('aba_inicial') ?? 0;
  await Notificacoes.iniciar();
  runApp(const MeuApp());
}

// avisos entre as abas
final ValueNotifier<int> orcamentoMudou = ValueNotifier<int>(0); // orçamento salvou algo
final ValueNotifier<int> dadosRestaurados = ValueNotifier<int>(0); // backup restaurado

int abaInicial = 0; // aba que abre primeiro: 0 Orçamento, 1 Agenda, 2 Notas
final ValueNotifier<String> toqueNotificacao = ValueNotifier<String>(''); // toque numa notificação

// =====================================================
//  VISUAL (verde claro, cards brancos, números grandes)
// =====================================================

ThemeData _tema(Brightness brilho) {
  const verde = Color(0xFF22C55E);
  final claro = brilho == Brightness.light;
  final fundo = claro ? const Color(0xFFF8F9F8) : const Color(0xFF0E110F);
  final superficie = claro ? Colors.white : const Color(0xFF151916);
  final esquema = ColorScheme.fromSeed(seedColor: verde, brightness: brilho).copyWith(
    primary: verde,
    onPrimary: claro ? Colors.white : const Color(0xFF052E16),
    primaryContainer: claro ? const Color(0xFFDCFCE7) : const Color(0xFF14532D),
    onPrimaryContainer: claro ? const Color(0xFF14532D) : const Color(0xFFDCFCE7),
    secondaryContainer: claro ? const Color(0xFFDCFCE7) : const Color(0xFF14532D),
    onSecondaryContainer: claro ? const Color(0xFF14532D) : const Color(0xFFDCFCE7),
    surface: superficie,
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: superficie,
    surfaceContainerLow: superficie,
    surfaceContainer: claro ? const Color(0xFFF3F4F3) : const Color(0xFF1C211D),
    surfaceContainerHigh: claro ? const Color(0xFFEEF0EE) : const Color(0xFF232925),
    surfaceContainerHighest: claro ? const Color(0xFFE8EBE8) : const Color(0xFF2A302B),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: esquema,
    scaffoldBackgroundColor: fundo,
    cardTheme: CardThemeData(
      color: superficie,
      elevation: 2,
      shadowColor: const Color(0x14000000),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: verde,
      foregroundColor: Colors.white,
      elevation: 3,
      shape: CircleBorder(),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: superficie,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: esquema.primaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (estados) => TextStyle(fontSize: 12, fontWeight: estados.contains(WidgetState.selected) ? FontWeight.bold : FontWeight.normal),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (estados) => IconThemeData(
          color: estados.contains(WidgetState.selected) ? const Color(0xFF16A34A) : (claro ? const Color(0xFF6B7280) : const Color(0xFF9CA3AF)),
        ),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: verde,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF16A34A),
        side: const BorderSide(color: verde),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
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
      theme: _tema(Brightness.light),
      darkTheme: _tema(Brightness.dark),
      themeMode: noturno ? ThemeMode.dark : ThemeMode.light,
      home: TelaRaiz(onTema: _mudarTema, noturno: noturno),
    );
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
  int aba = abaInicial;

  // canal com o Android: recebe o toque nos widgets da tela inicial
  static const MethodChannel _canalWidget = MethodChannel('app/widget');

  @override
  void initState() {
    super.initState();
    toqueNotificacao.addListener(_aoToque);
    Notificacoes.destinoDeAbertura().then((d) {
      if (d != null && d.isNotEmpty) toqueNotificacao.value = '$d#${DateTime.now().microsecondsSinceEpoch}';
    });
    _canalWidget.setMethodCallHandler((call) async {
      if (call.method == 'destino') _irParaDestino(call.arguments as String?);
    });
    _lerDestinoInicial();
  }

  @override
  void dispose() {
    toqueNotificacao.removeListener(_aoToque);
    _canalWidget.setMethodCallHandler(null);
    super.dispose();
  }

  // app aberto do zero pelo widget
  Future<void> _lerDestinoInicial() async {
    try {
      final d = await _canalWidget.invokeMethod<String>('destinoInicial');
      _irParaDestino(d);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('TESTE erro canal: $e')));
    }
  }

  // toque no widget: vai para a aba certa
  void _irParaDestino(String? d) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('TESTE widget recebeu: $d')));
    if (d == null || !d.startsWith('aba:')) return;
    final nome = d.substring(4);
    final i = nome == 'orcamento' ? 0 : (nome == 'agenda' ? 1 : (nome == 'notas' ? 2 : -1));
    if (i >= 0 && mounted) setState(() => aba = i);
  }

  // toque numa notificação: vai para a aba certa
  void _aoToque() {
    final d = toqueNotificacao.value.split('#').first;
    if (d.startsWith('c:')) {
      setState(() => aba = 1);
    } else if (d == 'f') {
      setState(() => aba = 0);
    } else if (d.startsWith('n:')) {
      setState(() => aba = 2);
    }
  }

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
