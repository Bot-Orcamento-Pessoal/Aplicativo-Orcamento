part of 'main.dart';

// =====================================================
//  COMPROVANTE DE PAGAMENTO (anexar, ver, trocar, remover)
// =====================================================

class Comprovantes {
  // pasta do app onde os comprovantes ficam guardados
  static Future<Directory> _pasta() async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/comprovantes');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  // caminho completo a partir do nome guardado no lançamento
  static Future<String> caminho(String nome) async => '${(await _pasta()).path}/$nome';

  // escolhe um arquivo (foto, print ou PDF) e guarda uma cópia; devolve o nome guardado (ou null se cancelou)
  static Future<String?> escolherEGuardar() async {
    final r = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
    );
    if (r == null || r.files.isEmpty) return null;
    final origem = r.files.single.path;
    if (origem == null) return null;
    final ext = origem.contains('.') ? origem.split('.').last.toLowerCase() : 'jpg';
    final nome = 'comp_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await File(origem).copy(await caminho(nome));
    return nome;
  }

  static Future<void> apagar(String nome) async {
    try {
      final f = File(await caminho(nome));
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  static bool ehPdf(String nome) => nome.toLowerCase().endsWith('.pdf');
}

Future<void> anexarComprovante(BuildContext context, Lancamento e, VoidCallback onMudou) async {
  final msg = ScaffoldMessenger.of(context);
  try {
    final nome = await Comprovantes.escolherEGuardar();
    if (nome == null) return;
    final antigo = e.comprovante;
    e.comprovante = nome;
    if (antigo != null) await Comprovantes.apagar(antigo);
    onMudou();
    msg.showSnackBar(const SnackBar(content: Text('📎 Comprovante anexado')));
  } catch (_) {
    msg.showSnackBar(const SnackBar(content: Text('Não consegui anexar o arquivo')));
  }
}

Future<void> _abrirArquivo(BuildContext context, String caminho) async {
  final r = await OpenFilex.open(caminho);
  if (r.type != ResultType.done && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Não consegui abrir o arquivo: ${r.message}')));
  }
}

Future<void> abrirComprovante(BuildContext context, Lancamento e, VoidCallback onMudou) async {
  final nome = e.comprovante;
  if (nome == null) return;
  final caminho = await Comprovantes.caminho(nome);
  final existe = await File(caminho).exists();
  if (!context.mounted) return;
  if (!existe) {
    e.comprovante = null;
    onMudou();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('O arquivo do comprovante não foi encontrado. Anexe de novo.')));
    return;
  }
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Comprovante • ${e.descricao}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            if (Comprovantes.ehPdf(nome))
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.picture_as_pdf, color: Colors.red, size: 36),
                title: Text('Arquivo PDF'),
                subtitle: Text('Toque em Abrir para ver'),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 400),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.file(File(caminho), fit: BoxFit.contain),
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: () => _abrirArquivo(ctx, caminho),
                  icon: const Icon(Icons.open_in_new, size: 16),
                  label: const Text('Abrir'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    anexarComprovante(context, e, onMudou);
                  },
                  icon: const Icon(Icons.swap_horiz, size: 16),
                  label: const Text('Trocar'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red, side: const BorderSide(color: Colors.red)),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await Comprovantes.apagar(nome);
                    e.comprovante = null;
                    onMudou();
                  },
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: const Text('Remover'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

// Botão (widget) que aparece nas despesas pagas: "Anexar comprovante" ou "Ver comprovante"
class ComprovanteBotao extends StatelessWidget {
  final Lancamento lancamento;
  final VoidCallback onMudou; // a tela salva e redesenha
  const ComprovanteBotao({super.key, required this.lancamento, required this.onMudou});

  @override
  Widget build(BuildContext context) {
    final tem = lancamento.comprovante != null;
    return TextButton.icon(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: const Color(0xFF16A34A),
      ),
      onPressed: () => tem ? abrirComprovante(context, lancamento, onMudou) : anexarComprovante(context, lancamento, onMudou),
      icon: Icon(tem ? Icons.attach_file : Icons.add_a_photo_outlined, size: 16),
      label: Text(tem ? 'Ver comprovante' : 'Anexar comprovante'),
    );
  }
}
