import 'package:flutter/material.dart';

import '../cores.dart';
import '../models/importacao.dart';
import '../servicos/api_cliente.dart';
import '../servicos/dados_servico.dart';
import '../servicos/filtro_global.dart';
import '../servicos/importacao_servico.dart';
import '../utils/formatadores.dart';
import '../widgets/appbar_semob.dart';
import '../widgets/estrutura_semob.dart';
import '../widgets/notificacao.dart';
import '../widgets/retorno_ao_menu.dart';

// Tela do administrador: ver os relatórios que foram enviados ao sistema e
// remover os que não devem ficar no banco.
// R = ler (a lista, com busca)
// D = deletar (ícone de lixeira)
class TelaRelatorios extends StatefulWidget {
  const TelaRelatorios({super.key});

  @override
  State<TelaRelatorios> createState() => _TelaRelatoriosState();
}

class _TelaRelatoriosState extends State<TelaRelatorios> {
  final _buscaController = TextEditingController();

  List<Importacao> _itens = [];
  bool _carregando = true;
  bool _removendo = false;
  String _busca = '';

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _buscaController.dispose();
    super.dispose();
  }

  void _mostrarMensagem(String texto, {bool ehErro = false}) {
    mostrarNotificacao(context, texto, ehErro: ehErro);
  }

  Future<void> _carregar() async {
    setState(() {
      _carregando = true;
    });
    try {
      final lista = await ImportacaoServico.listar();
      if (!mounted) return;
      setState(() {
        _itens = lista;
        _carregando = false;
      });
    } on ErroApi catch (e) {
      // API fora do ar, sem rede, sessão expirada...
      if (!mounted) return;
      setState(() {
        _carregando = false;
      });
      _mostrarMensagem(e.mensagem, ehErro: true);
    }
  }

  // Lista já filtrada pelo texto da busca (nome do arquivo ou tipo)
  List<Importacao> get _filtrados {
    final termo = _busca.toLowerCase();
    return _itens
        .where(
          (i) =>
              i.arquivo.toLowerCase().contains(termo) ||
              i.nomeTipo.toLowerCase().contains(termo),
        )
        .toList();
  }

  String _textoPeriodo(Importacao i) {
    final inicio = i.periodoInicio;
    final fim = i.periodoFim;
    if (inicio == null || fim == null) return 'sem datas';
    if (inicio == fim) return formatarData(inicio);
    return '${formatarData(inicio)} a ${formatarData(fim)}';
  }

  String _textoEnvio(Importacao i) {
    return 'Enviado por ${i.enviadoPor ?? 'usuário removido'} em '
        '${formatarData(i.enviadoEm)} ${formatarHora(i.enviadoEm)}';
  }

  Widget _iconeStatus(Importacao i) {
    switch (i.status) {
      case 'concluida':
        return const Icon(Icons.check_circle, color: Cores.sucesso);
      case 'processando':
        return const Icon(Icons.hourglass_top, color: Cores.atencao);
      default:
        return const Icon(Icons.error, color: Cores.erro);
    }
  }

  // Depois de remover, o primeiro e o último dia com dados podem ter mudado.
  // Atualiza isso e, se a data escolhida nos filtros ficou fora do novo
  // intervalo, volta para o padrão (senão o calendário daria erro).
  Future<bool> _atualizarDisponibilidade() async {
    try {
      await DadosServico.inicializar();
    } on ErroApi {
      return false;
    }
    final ref = FiltroGlobal.dataRef;
    if (ref != null &&
        (ref.isAfter(DadosServico.dataMaxima) ||
            ref.isBefore(DadosServico.dataMinima))) {
      FiltroGlobal.dataRef = null;
    }
    return true;
  }

  Future<void> _confirmarRemocao(Importacao i) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover relatório'),
        content: Text(
          'Deseja realmente remover "${i.arquivo}"?\n\n'
          'Os dados que este relatório gravou serão apagados do sistema e '
          'deixarão de aparecer nos dashboards. Dias que foram atualizados '
          'por um relatório mais recente não são afetados.\n\n'
          'Esta ação não pode ser desfeita. Para recuperar os dados, envie o '
          'arquivo de novo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Cores.erro,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmou != true) return;

    setState(() {
      _removendo = true;
    });
    final erro = await ImportacaoServico.remover(i.id);
    if (!mounted) return;
    if (erro != null) {
      setState(() {
        _removendo = false;
      });
      _mostrarMensagem(erro, ehErro: true);
      return;
    }

    final atualizou = await _atualizarDisponibilidade();
    if (!mounted) return;
    await _carregar();
    if (!mounted) return;
    setState(() {
      _removendo = false;
    });

    if (atualizou) {
      _mostrarMensagem('Relatório removido.');
    } else {
      _mostrarMensagem(
        'O relatório foi removido, mas não foi possível atualizar os '
        'dashboards. Saia e entre novamente para ver os dados atuais.',
        ehErro: true,
      );
    }
  }

  void _verDetalhes(Importacao i) {
    Widget linha(String rotulo, String valor) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: '$rotulo: ',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              TextSpan(text: valor),
            ],
          ),
        ),
      );
    }

    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(i.arquivo),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                linha('Tipo', i.nomeTipo),
                linha(
                  'Periodicidade',
                  i.periodicidade ?? periodicidadeNaoInformada,
                ),
                linha('Período', _textoPeriodo(i)),
                linha('Situação', i.nomeStatus),
                linha('Envio', _textoEnvio(i)),
                if (i.gravados.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Registros gravados',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final e in i.gravados.entries)
                    Text('${Importacao.nomeGravado(e.key)}: ${formatarInteiro(e.value)}'),
                ],
                if (i.avisos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Avisos',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final a in i.avisos)
                    Text(a, style: const TextStyle(color: Cores.atencao)),
                ],
                if (i.erros.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Erros',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final e in i.erros)
                    Text(e, style: const TextStyle(color: Cores.erro)),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  static const String periodicidadeNaoInformada = 'não indicada';

  Widget _cartaoRelatorio(Importacao i) {
    return Card(
      child: ListTile(
        leading: _iconeStatus(i),
        title: Text(
          i.arquivo,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          '${i.nomeTipo}  |  ${i.periodicidade ?? periodicidadeNaoInformada}  |  '
          'Período: ${_textoPeriodo(i)}\n'
          '${_textoEnvio(i)}  |  ${i.nomeStatus}',
        ),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.info_outline, color: Cores.azulMedio),
              tooltip: 'Ver detalhes',
              onPressed: () => _verDetalhes(i),
            ),
            IconButton(
              icon: const Icon(Icons.delete, color: Cores.erro),
              tooltip: 'Remover relatório',
              onPressed: _removendo ? null : () => _confirmarRemocao(i),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lista = _filtrados;

    return RetornoAoMenu(
      child: EstruturaSemob(
        appBar: AppBarSemob(
          titulo: 'Relatórios Importados',
          aoVoltar: () => voltarAoMenu(context),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1000),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Linha com a busca e o botão de atualizar
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _buscaController,
                          decoration: const InputDecoration(
                            hintText: 'Buscar por nome do arquivo ou tipo',
                            prefixIcon: Icon(Icons.search),
                            border: OutlineInputBorder(),
                            filled: true,
                          ),
                          onChanged: (texto) {
                            setState(() {
                              _busca = texto;
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 56),
                        ),
                        onPressed: (_carregando || _removendo) ? null : _carregar,
                        icon: const Icon(Icons.refresh),
                        label: const Text('Atualizar'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '${lista.length} relatório(s)',
                    style: const TextStyle(fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: _carregando
                        ? const Center(child: CircularProgressIndicator())
                        : lista.isEmpty
                        ? const Center(
                            child: Text('Nenhum relatório encontrado.'),
                          )
                        : ListView.builder(
                            itemCount: lista.length,
                            itemBuilder: (context, indice) {
                              return _cartaoRelatorio(lista[indice]);
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
