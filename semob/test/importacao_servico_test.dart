import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:semob/models/importacao.dart';
import 'package:semob/servicos/api_cliente.dart';
import 'package:semob/servicos/importacao_servico.dart';
import 'package:semob/servicos/sessao.dart';
import 'package:semob/tema.dart';
import 'package:semob/telas/tela_relatorios.dart';

const _umRelatorio = <String, dynamic>{
  'id': 'abc123',
  'arquivo': 'Passageiros_Mensal.html',
  'tipo': 'passageiros',
  'periodicidade': 'Mensal',
  'periodo': {'inicio': '2026-08-01', 'fim': '2026-08-31'},
  'status': 'concluida',
  'gravados': {'dias_operacao.passageiros': 31},
  'avisos': ['Aviso de teste'],
  'erros': <String>[],
  'enviadoEm': '2026-11-30T14:05:00',
  'enviadoPor': 'Administrador de teste',
};

// Resposta com o corpo em UTF-8, como a API real devolve. Sem o charset, o
// http codifica em latin1 e o app (que lê em UTF-8) não consegue ler acentos.
http.Response _resposta(String corpo, int status) => http.Response(
  corpo,
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(Sessao.sair);
  tearDown(Sessao.sair);

  group('Importacao.doJson', () {
    test('lê os campos e dá nome legível ao tipo, status e registros', () {
      final i = Importacao.doJson(_umRelatorio);
      expect(i.id, 'abc123');
      expect(i.nomeTipo, 'Passageiros');
      expect(i.nomeStatus, 'Concluída');
      expect(i.periodoInicio, DateTime(2026, 8, 1));
      expect(i.periodoFim, DateTime(2026, 8, 31));
      expect(i.gravados['dias_operacao.passageiros'], 31);
      expect(Importacao.nomeGravado('dias_operacao.passageiros'), 'Dias: passageiros');
      expect(i.avisos, ['Aviso de teste']);
    });

    test('hora sem fuso é tratada como UTC', () {
      final i = Importacao.doJson(_umRelatorio);
      expect(i.enviadoEm.isUtc, isFalse); // já convertida para o horário local
      expect(
        i.enviadoEm.toUtc(),
        DateTime.utc(2026, 11, 30, 14, 5),
      );
    });

    test('aceita período e periodicidade vazios', () {
      final i = Importacao.doJson({
        ..._umRelatorio,
        'periodicidade': null,
        'periodo': {'inicio': null, 'fim': null},
        'enviadoPor': null,
      });
      expect(i.periodicidade, isNull);
      expect(i.periodoInicio, isNull);
      expect(i.enviadoPor, isNull);
    });

    test('tipo desconhecido aparece como veio', () {
      final i = Importacao.doJson({..._umRelatorio, 'tipo': 'novo_tipo'});
      expect(i.nomeTipo, 'novo_tipo');
    });
  });

  group('ImportacaoServico', () {
    test('listar pede a lista à API com o token da sessão', () async {
      Sessao.token = 'token-valido';
      await http.runWithClient(
        () async {
          final lista = await ImportacaoServico.listar();
          expect(lista.single.arquivo, 'Passageiros_Mensal.html');
        },
        () => MockClient((req) async {
          expect(req.method, 'GET');
          expect(req.url.path, '/importacoes');
          expect(req.url.queryParameters['limite'], '200');
          expect(req.headers['Authorization'], 'Bearer token-valido');
          return _resposta(jsonEncode([_umRelatorio]), 200);
        }),
      );
    });

    test('listar lança ErroApi com a mensagem da API', () async {
      await http.runWithClient(
        () async {
          await expectLater(
            ImportacaoServico.listar(),
            throwsA(
              isA<ErroApi>().having(
                (e) => e.mensagem,
                'mensagem',
                'Sessão inválida ou expirada. Entre novamente.',
              ),
            ),
          );
        },
        () => MockClient(
          (_) async => _resposta(
            jsonEncode({'detail': 'Sessão inválida ou expirada. Entre novamente.'}),
            401,
          ),
        ),
      );
    });

    test('listar com formato inesperado lança ErroApi', () async {
      await http.runWithClient(
        () async {
          await expectLater(ImportacaoServico.listar(), throwsA(isA<ErroApi>()));
        },
        () => MockClient((_) async => _resposta(jsonEncode({'x': 1}), 200)),
      );
    });

    test('remover envia DELETE e devolve null quando dá certo', () async {
      Sessao.token = 'token-valido';
      String? chamada;
      await http.runWithClient(
        () async {
          expect(await ImportacaoServico.remover('abc123'), isNull);
        },
        () => MockClient((req) async {
          chamada = '${req.method} ${req.url.path}';
          expect(req.headers['Authorization'], 'Bearer token-valido');
          return _resposta(
            jsonEncode({'id': 'abc123', 'arquivo': 'x.html', 'removidos': {}}),
            200,
          );
        }),
      );
      expect(chamada, 'DELETE /importacoes/abc123');
    });

    test('remover devolve a mensagem de erro da API', () async {
      await http.runWithClient(
        () async {
          expect(
            await ImportacaoServico.remover('abc123'),
            'Acesso restrito a administradores.',
          );
        },
        () => MockClient(
          (_) async => _resposta(
            jsonEncode({'detail': 'Acesso restrito a administradores.'}),
            403,
          ),
        ),
      );
    });

    test('remover sem conexão devolve mensagem em vez de lançar', () async {
      await http.runWithClient(
        () async {
          expect(await ImportacaoServico.remover('abc123'), isNotNull);
        },
        () => MockClient((_) async => throw http.ClientException('Sem conexão')),
      );
    });
  });

  testWidgets('tela lista os relatórios e remove depois de confirmar', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.reset);

    var itens = [_umRelatorio];
    final chamadas = <String>[];

    await http.runWithClient(
      () async {
        await tester.pumpWidget(
          MaterialApp(theme: criarTema(), home: const TelaRelatorios()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Passageiros_Mensal.html'), findsOneWidget);
        expect(find.text('1 relatório(s)'), findsOneWidget);

        // Cancelar não remove nada
        await tester.tap(find.byTooltip('Remover relatório'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(chamadas.where((c) => c.startsWith('DELETE')), isEmpty);

        // Confirmar remove e recarrega a lista
        await tester.tap(find.byTooltip('Remover relatório'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Remover'));
        await tester.pumpAndSettle();

        expect(chamadas, contains('DELETE /importacoes/abc123'));
        expect(find.text('Passageiros_Mensal.html'), findsNothing);
        expect(find.text('Nenhum relatório encontrado.'), findsOneWidget);
        expect(find.text('Relatório removido.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
      () => MockClient((req) async {
        chamadas.add('${req.method} ${req.url.path}');
        if (req.method == 'DELETE') {
          itens = [];
          return _resposta(
            jsonEncode({'id': 'abc123', 'arquivo': 'x.html', 'removidos': {}}),
            200,
          );
        }
        return _resposta(jsonEncode(itens), 200);
      }),
    );
  });
}
