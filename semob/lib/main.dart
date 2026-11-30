import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'cores.dart';
import 'servicos/dados_servico.dart';
import 'servicos/fonte_dados_api.dart';
import 'servicos/preferencias_visuais.dart';
import 'tema.dart';
import 'telas/tela_login.dart';

// Permite mostrar uma mensagem (SnackBar) de qualquer lugar do app, mesmo
// de fora das telas (ex.: quando não dá para buscar os dados).
final GlobalKey<ScaffoldMessengerState> chaveMensagens =
    GlobalKey<ScaffoldMessengerState>();

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Os dados vêm do servidor (API). Sem esta linha o app usaria os dados de
  // exemplo, que é o que os testes usam.
  DadosServico.fonte = FonteDadosApi();
  DadosServico.aoFalhar = (mensagem) {
    chaveMensagens.currentState?.showSnackBar(
      SnackBar(
        content: Text(mensagem),
        backgroundColor: Cores.erro,
        duration: const Duration(seconds: 8),
      ),
    );
  };
  // O VLibras lê os textos expostos na árvore semântica do Flutter Web.
  if (kIsWeb) SemanticsBinding.instance.ensureSemantics();
  runApp(const MeuApp());
}

class MeuApp extends StatelessWidget {
  const MeuApp({super.key});

  @override
  Widget build(BuildContext context) {
    final preferencias = PreferenciasVisuais.instancia;
    return AnimatedBuilder(
      animation: preferencias,
      builder: (context, _) => MaterialApp(
        title: 'SEMOB',
        scaffoldMessengerKey: chaveMensagens,
        debugShowCheckedModeBanner: false,
        locale: const Locale('pt', 'BR'),
        supportedLocales: const [Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: criarTema(),
        darkTheme: criarTema(escuro: true),
        themeMode: preferencias.escuro ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return Theme(
            data: criarTema(
              escuro: preferencias.escuro,
              reduzirMovimento: media.disableAnimations,
            ),
            child: LayoutBuilder(
              builder: (context, limites) {
                final tamanho = Size(
                  limites.maxWidth / preferencias.zoom,
                  limites.maxHeight / preferencias.zoom,
                );
                return SizedBox.expand(
                  child: FittedBox(
                    fit: BoxFit.fill,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: tamanho.width,
                      height: tamanho.height,
                      child: MediaQuery(
                        data: media.copyWith(
                          size: tamanho,
                          padding: media.padding / preferencias.zoom,
                          viewInsets: media.viewInsets / preferencias.zoom,
                          viewPadding: media.viewPadding / preferencias.zoom,
                          textScaler: TextScaler.linear(
                            media.textScaler.scale(1) * preferencias.letras,
                          ),
                        ),
                        child: child ?? const SizedBox.shrink(),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
        home: const TelaLogin(),
      ),
    );
  }
}
