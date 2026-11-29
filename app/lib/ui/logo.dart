// Logo animado: livro aberto; três folhas passam da direita para a esquerda,
// cada uma com um símbolo (あ japonês, 한 coreano, 中 chinês) e, no fim, a
// página da direita mostra "A" — a tradução. Toca [voltas] vezes e para no
// último quadro (pumpAndSettle dos testes termina; "remover animações" do
// Android mostra direto o quadro final).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

const simbolosLogo = ['あ', '한', '中', 'A'];

class LogoAnimado extends StatefulWidget {
  final double tamanho;
  final int voltas;
  const LogoAnimado({super.key, this.tamanho = 120, this.voltas = 2});
  @override
  State<LogoAnimado> createState() => _LogoAnimadoState();
}

class _LogoAnimadoState extends State<LogoAnimado> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));
  var _feitas = 0;

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && ++_feitas < widget.voltas) _c.forward(from: 0);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _c.value = 1;
    } else if (!_c.isAnimating && _feitas == 0) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Logo do Tradutor de Mangá',
      child: SizedBox.square(
        dimension: widget.tamanho,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: _Livro(_c.value, cs.primary)),
        ),
      ),
    );
  }
}

/// Folha [i] (0..2) vira entre estes pedaços do ciclo.
const _viradas = [(0.12, 0.32), (0.36, 0.56), (0.60, 0.80)];

class _Livro extends CustomPainter {
  final double t;
  final Color capa;
  _Livro(this.t, this.capa);

  static const papel = Color(0xFFFAFAF7), tinta = Color(0xFF1A1A22), borda = Color(0xFF1A1A22);

  double _giro(int i) {
    final (a, b) = _viradas[i];
    final x = ((t - a) / (b - a)).clamp(0.0, 1.0);
    return Curves.easeInOutCubic.transform(x) * math.pi; // 0 = à direita, π = à esquerda
  }

  void _simbolo(Canvas c, String s, Rect r, {Color cor = tinta, double escalaX = 1}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(
          color: cor,
          fontSize: r.height * 0.42,
          fontWeight: FontWeight.w900,
          height: 1,
          fontFamilyFallback: const ['NotoCJK', 'Noto Sans CJK JP', 'Noto Sans CJK KR']),),
      textDirection: TextDirection.ltr,
    )..layout();
    c.save();
    c.translate(r.center.dx, r.center.dy);
    c.scale(escalaX, 1);
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    c.restore();
  }

  void _pagina(Canvas c, Rect r, double raio) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(raio));
    c.drawRRect(rr, Paint()..color = papel);
    c.drawRRect(rr, Paint()
      ..color = borda
      ..style = PaintingStyle.stroke
      ..strokeWidth = r.height * 0.035);
  }

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final meio = w / 2, topo = h * 0.2, base = h * 0.78, larg = w * 0.36, raio = w * 0.03;
    // capa do livro aberto
    final capaPath = Path()
      ..moveTo(meio, base + h * 0.08)
      ..quadraticBezierTo(meio - larg * 0.5, base + h * 0.02, meio - larg - w * 0.04, base + h * 0.04)
      ..lineTo(meio - larg - w * 0.04, topo + h * 0.06)
      ..lineTo(meio + larg + w * 0.04, topo + h * 0.06)
      ..lineTo(meio + larg + w * 0.04, base + h * 0.04)
      ..quadraticBezierTo(meio + larg * 0.5, base + h * 0.02, meio, base + h * 0.08)
      ..close();
    c.drawPath(capaPath, Paint()..color = capa);

    final esquerda = Rect.fromLTRB(meio - larg, topo, meio, base);
    final direita = Rect.fromLTRB(meio, topo, meio + larg, base);
    final viradas = [for (var i = 0; i < 3; i++) _giro(i)];
    final completas = viradas.where((g) => g >= math.pi).length;

    // página da esquerda: a última que passou (antes de todas, retícula)
    _pagina(c, esquerda, raio);
    if (completas > 0) {
      _simbolo(c, simbolosLogo[completas - 1], esquerda.deflate(w * 0.04));
    } else {
      final ponto = Paint()..color = tinta.withValues(alpha: .25);
      for (var i = 0; i < 4; i++) {
        for (var j = 0; j < 6; j++) {
          c.drawCircle(Offset(esquerda.left + larg * (0.2 + i * 0.2), topo + (base - topo) * (0.15 + j * 0.14)), w * 0.012 * (1 + j * .25), ponto);
        }
      }
    }
    // página da direita: a próxima (no fim, "A" na cor de destaque)
    final emMovimento = viradas.indexWhere((g) => g > 0 && g < math.pi);
    final debaixo = emMovimento >= 0 ? emMovimento + 1 : completas;
    _pagina(c, direita, raio);
    _simbolo(c, simbolosLogo[debaixo], direita.deflate(w * 0.04), cor: debaixo == 3 ? capa : tinta);

    // folha virando: largura = cos(giro) (3D achatado), sombra na lombada
    if (emMovimento >= 0) {
      final g = viradas[emMovimento];
      final k = math.cos(g);
      final r = Rect.fromLTRB(math.min(meio, meio + larg * k), topo - h * 0.02 * math.sin(g), math.max(meio, meio + larg * k),
          base + h * 0.01 * math.sin(g));
      if (r.width > 1) {
        c.drawRect(r.inflate(w * 0.01), Paint()..color = Colors.black.withValues(alpha: .18 * math.sin(g)));
        _pagina(c, r, raio);
        if (k.abs() > 0.18) _simbolo(c, simbolosLogo[emMovimento], r.deflate(w * 0.02), escalaX: k.abs());
      }
    }
    // lombada
    c.drawLine(Offset(meio, topo), Offset(meio, base), Paint()
      ..color = borda
      ..strokeWidth = w * 0.012);
  }

  @override
  bool shouldRepaint(_Livro o) => o.t != t || o.capa != capa;
}
