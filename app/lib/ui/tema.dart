// Aparência → ThemeData (Material 3). Toda cor das telas sai daqui: nada de
// Colors.amber/redAccent soltos (os temas claros ficariam ilegíveis).
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../dados/aparencia.dart';

/// Cores com função que o ColorScheme não tem (aviso, sucesso).
class CoresExtras extends ThemeExtension<CoresExtras> {
  final Color aviso, sucesso;
  const CoresExtras({required this.aviso, required this.sucesso});

  @override
  CoresExtras copyWith({Color? aviso, Color? sucesso}) =>
      CoresExtras(aviso: aviso ?? this.aviso, sucesso: sucesso ?? this.sucesso);

  @override
  CoresExtras lerp(CoresExtras? o, double t) =>
      o == null ? this : CoresExtras(aviso: Color.lerp(aviso, o.aviso, t)!, sucesso: Color.lerp(sucesso, o.sucesso, t)!);
}

extension TemaDoApp on BuildContext {
  ColorScheme get cores => Theme.of(this).colorScheme;
  CoresExtras get extras =>
      Theme.of(this).extension<CoresExtras>() ?? const CoresExtras(aviso: Color(0xFFFFC107), sucesso: Color(0xFF3DD68C));
  TextTheme get textos => Theme.of(this).textTheme;
}

/// Raio dos cantos (cartões, botões, folhas).
double raio(Aparencia a) => a.cantosRetos ? 4 : 16;

ThemeData temaDe(Aparencia a, {required bool escuro}) {
  final p = a.paleta(escuro: escuro);
  final claroOuEscuro = escuro ? 0xFFFFFFFF : 0xFF000000;
  final fundo = Color(p.fundo), sup = Color(p.superficie), destaque = Color(p.destaque);
  final cs = ColorScheme.fromSeed(seedColor: destaque, brightness: escuro ? Brightness.dark : Brightness.light).copyWith(
    primary: destaque,
    onPrimary: Color(p.sobreDestaque),
    surface: fundo,
    onSurface: Color(p.texto),
    surfaceContainerLowest: fundo,
    surfaceContainerLow: Color(misturar(p.fundo, p.superficie, .5)),
    surfaceContainer: sup,
    surfaceContainerHigh: Color(misturar(p.superficie, claroOuEscuro, .05)),
    surfaceContainerHighest: Color(misturar(p.superficie, claroOuEscuro, .10)),
    surfaceTint: Colors.transparent,
  );
  final r = raio(a);
  RoundedRectangleBorder forma([double? x]) => RoundedRectangleBorder(borderRadius: BorderRadius.circular(x ?? r));
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    scaffoldBackgroundColor: fundo,
    appBarTheme: AppBarTheme(
        backgroundColor: fundo, foregroundColor: cs.onSurface, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
    cardTheme: CardThemeData(
        color: sup, elevation: 0, shape: forma(), margin: const EdgeInsets.symmetric(vertical: 4), clipBehavior: Clip.antiAlias),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: sup,
      indicatorColor: destaque.withValues(alpha: .22),
      surfaceTintColor: Colors.transparent,
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12, color: cs.onSurface)),
    ),
    dialogTheme: DialogThemeData(backgroundColor: sup, shape: forma(a.cantosRetos ? 4 : 24)),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: sup,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(a.cantosRetos ? 4 : 24))),
    ),
    floatingActionButtonTheme:
        FloatingActionButtonThemeData(
        backgroundColor: destaque, foregroundColor: Color(p.sobreDestaque), shape: forma(), elevation: 2, highlightElevation: 4),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: forma(), minimumSize: const Size(64, 48))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: forma(), minimumSize: const Size(64, 48))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Color(misturar(p.superficie, claroOuEscuro, .06)),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(r), borderSide: BorderSide.none),
    ),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: forma()),
    popupMenuTheme: PopupMenuThemeData(color: Color(misturar(p.superficie, claroOuEscuro, .05)), shape: forma(12)),
    listTileTheme: ListTileThemeData(shape: forma()),
    dividerTheme: DividerThemeData(color: cs.onSurface.withValues(alpha: .08)),
    extensions: [
      CoresExtras(
        aviso: Color(ajustarContraste(0xFFFFB300, p.superficie, minimo: 3)),
        sucesso: Color(ajustarContraste(0xFF2EBD72, p.superficie, minimo: 3)),
      ),
    ],
  );
}

/// Aparência atual (salva em aparencia.json); as telas escutam.
class ControleAparencia extends ChangeNotifier {
  Aparencia atual = Aparencia();
  ArquivoAparencia? _arquivo;

  void carregar(File f) {
    _arquivo = ArquivoAparencia(f);
    atual = _arquivo!.ler();
    notifyListeners();
  }

  void mudar(void Function(Aparencia a) f) {
    f(atual);
    try {
      _arquivo?.gravar(atual);
    } catch (_) {}
    notifyListeners();
  }
}

final aparencia = ControleAparencia();
