/// Regra de competência dos lançamentos comuns.
/// Faturas de cartão continuam usando sua competência própria.
class CompetenciaService {
  static const int diaPadrao = 10;
  static const String chavePreferencia = 'dia_inicio_competencia';
  static int _diaInicio = diaPadrao;
  static int get diaInicio => _diaInicio;

  static void configurar(int dia) {
    if (dia < 1 || dia > 31) throw ArgumentError('Dia inválido.');
    _diaInicio = dia;
  }

  static DateTime _inicio(int ano, int mes) {
    final ultimo = DateTime.utc(ano, mes + 1, 0).day;
    return DateTime.utc(ano, mes, diaInicio > ultimo ? ultimo : diaInicio);
  }

  const CompetenciaService._();

  /// Retorna a competência correspondente à data civil informada.
  /// Com o dia padrão 10, 09/12/2026 pertence a novembro; 10/12/2026, a dezembro.
  static ({int ano, int mes}) porData(DateTime data) {
    final referencia = DateTime.utc(
      data.year,
      data.month - (data.day < _inicio(data.year, data.month).day ? 1 : 0),
    );
    _validarPeriodo(referencia.year, referencia.month);
    return (ano: referencia.year, mes: referencia.month);
  }

  static ({int ano, int mes}) atual({DateTime? referencia}) =>
      porData(referencia ?? DateTime.now());

  /// Intervalo semiaberto: início inclusivo e fim exclusivo.
  static ({String inicio, String fimExclusivo}) intervalo({
    required int ano,
    required int mes,
  }) {
    _validarPeriodo(ano, mes);
    final inicio = _inicio(ano, mes);
    final fim = _inicio(ano, mes + 1);
    return (inicio: _iso(inicio), fimExclusivo: _iso(fim));
  }

  /// Identificador AAAA-MM, sem deslocar a competência de faturas.
  static String chave({required int ano, required int mes}) {
    _validarPeriodo(ano, mes);
    return '${ano.toString().padLeft(4, '0')}-'
        '${mes.toString().padLeft(2, '0')}';
  }

  /// Último dia necessário para gerar recorrências do ano financeiro.
  static DateTime horizonteAnual(int ano) {
    _validarPeriodo(ano, 12);
    return DateTime(ano + 1, 1, diaInicio - 1);
  }

  static void _validarPeriodo(int ano, int mes) {
    if (ano < 1 || ano > 9998 || mes < 1 || mes > 12) {
      throw ArgumentError('Competência financeira inválida.');
    }
  }

  static String _iso(DateTime data) =>
      '${data.year.toString().padLeft(4, '0')}-'
      '${data.month.toString().padLeft(2, '0')}-'
      '${data.day.toString().padLeft(2, '0')}';
}
