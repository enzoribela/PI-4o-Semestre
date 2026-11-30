import '../models/importacao.dart';
import 'api_cliente.dart';

// Lista e remove os relatórios enviados (API: /importacoes).
//
// remover devolve:
//   null        -> deu certo
//   uma String  -> mensagem de erro
// listar lança ErroApi se a API não responder.
class ImportacaoServico {
  static const String _formatoInesperado =
      'O servidor devolveu dados em um formato inesperado.';

  // Do mais novo para o mais antigo. A API aceita no máximo 200.
  static Future<List<Importacao>> listar({int limite = 200}) async {
    final r = await ApiCliente.requisitar('GET', '/importacoes?limite=$limite');
    if (!r.ok) throw ErroApi(r.mensagemErro);

    try {
      return [
        for (final item in r.corpo as List)
          Importacao.doJson(item as Map<String, dynamic>),
      ];
    } on TypeError {
      throw ErroApi(_formatoInesperado);
    } on FormatException {
      throw ErroApi(_formatoInesperado);
    }
  }

  // Só o administrador pode. A API apaga o registro e os dados que o relatório
  // gravou no banco.
  static Future<String?> remover(String id) async {
    try {
      final r = await ApiCliente.requisitar('DELETE', '/importacoes/$id');
      return r.ok ? null : r.mensagemErro;
    } on ErroApi catch (e) {
      return e.mensagem;
    }
  }
}
