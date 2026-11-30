// Um relatório enviado ao sistema, como a API devolve em GET /importacoes.
class Importacao {
  final String id;
  final String arquivo;
  final String tipo; // resumo_geral, fcv, linhas, passageiros...
  final String? periodicidade; // Mensal, Quinzenal, Semanal (ou null)
  final DateTime? periodoInicio;
  final DateTime? periodoFim;
  final String status; // concluida, rejeitada, erro ou processando
  final Map<String, int> gravados; // quantos registros foram gravados, por parte
  final List<String> avisos;
  final List<String> erros;
  final DateTime enviadoEm; // já no horário local
  final String? enviadoPor; // nome do usuário que enviou

  Importacao({
    required this.id,
    required this.arquivo,
    required this.tipo,
    required this.periodicidade,
    required this.periodoInicio,
    required this.periodoFim,
    required this.status,
    required this.gravados,
    required this.avisos,
    required this.erros,
    required this.enviadoEm,
    required this.enviadoPor,
  });

  factory Importacao.doJson(Map<String, dynamic> json) {
    final periodo = json['periodo'];
    final inicio = periodo is Map ? periodo['inicio'] : null;
    final fim = periodo is Map ? periodo['fim'] : null;
    final gravados = json['gravados'];

    return Importacao(
      id: json['id'] as String,
      arquivo: json['arquivo'] as String,
      tipo: json['tipo'] as String,
      periodicidade: json['periodicidade'] as String?,
      periodoInicio: inicio is String ? DateTime.parse(inicio) : null,
      periodoFim: fim is String ? DateTime.parse(fim) : null,
      status: json['status'] as String,
      gravados: gravados is Map
          ? {
              for (final e in gravados.entries)
                e.key as String: (e.value as num).toInt(),
            }
          : <String, int>{},
      avisos: [for (final a in (json['avisos'] as List? ?? [])) a.toString()],
      erros: [for (final e in (json['erros'] as List? ?? [])) e.toString()],
      enviadoEm: _dataHoraUtc(json['enviadoEm'] as String),
      enviadoPor: json['enviadoPor'] as String?,
    );
  }

  // A API guarda a hora em UTC, mas o texto pode vir sem o "Z" no final
  // (ex.: "2026-11-30T14:05:00"). Sem o "Z", o Dart entenderia como hora local.
  static DateTime _dataHoraUtc(String texto) {
    final temFuso = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(texto);
    return DateTime.parse(temFuso ? texto : '${texto}Z').toLocal();
  }

  String get nomeTipo => _nomesTipo[tipo] ?? tipo;

  String get nomeStatus => _nomesStatus[status] ?? status;

  // Nome legível de uma chave de "gravados" (ex.: "dias_operacao.passageiros")
  static String nomeGravado(String chave) => _nomesGravados[chave] ?? chave;

  static const Map<String, String> _nomesTipo = {
    'resumo_geral': 'Resumo geral',
    'fcv': 'Fator de cumprimento de viagem',
    'linhas': 'Resumo por linha',
    'fxhr': 'Partidas por faixa horária',
    'resumo_fxhr': 'Resumo por faixa horária',
    'viagens': 'Viagens (detalhe)',
    'viag_nrealiz': 'Viagens não realizadas',
    'viag_ninic': 'Viagens não iniciadas',
    'viag_nterm': 'Viagens não terminadas',
    'passageiros': 'Passageiros',
    'saldos': 'Financeiro (saldos)',
  };

  static const Map<String, String> _nomesStatus = {
    'concluida': 'Concluída',
    'rejeitada': 'Rejeitada',
    'erro': 'Erro ao gravar',
    'processando': 'Processando',
  };

  static const Map<String, String> _nomesGravados = {
    'dias_operacao.resumo': 'Dias: viagens e km',
    'dias_operacao.fcv': 'Dias: FCV por faixa do dia',
    'dias_operacao.passageiros': 'Dias: passageiros',
    'dias_operacao.vendas': 'Dias: vendas e utilização',
    'dias_operacao.saldos': 'Dias: saldo do sistema',
    'linhas_dia': 'Km e viagens por linha',
    'faixas_linha': 'Faixas horárias por linha',
    'faixas_sistema': 'Faixas horárias do sistema',
    'ocorrencias': 'Ocorrências',
  };
}
