import 'package:flutter_test/flutter_test.dart';

import '../lib/services/competencia_service.dart';

void main() {
  group('Competência configurável', () {
    tearDown(() => CompetenciaService.configurar(10));
    test('dia 1 usa mês civil e horizonte termina em dezembro', () {
      CompetenciaService.configurar(1);
      expect(CompetenciaService.porData(DateTime(2026, 12, 1)), (ano: 2026, mes: 12));
      expect(CompetenciaService.intervalo(ano: 2026, mes: 12),
        (inicio: '2026-12-01', fimExclusivo: '2027-01-01'));
      expect(CompetenciaService.horizonteAnual(2026), DateTime(2026, 12, 31));
    });
    test('dia 31 respeita fevereiro e mantém períodos consecutivos', () {
      CompetenciaService.configurar(31);
      expect(CompetenciaService.intervalo(ano: 2026, mes: 2),
        (inicio: '2026-02-28', fimExclusivo: '2026-03-31'));
      expect(CompetenciaService.porData(DateTime(2026, 2, 28)), (ano: 2026, mes: 2));
      expect(CompetenciaService.porData(DateTime(2026, 2, 27)), (ano: 2026, mes: 1));
      expect(CompetenciaService.intervalo(ano: 2024, mes: 2).inicio, '2024-02-29');
    });
    test('rejeita dias fora do intervalo', () {
      expect(() => CompetenciaService.configurar(0), throwsArgumentError);
      expect(() => CompetenciaService.configurar(32), throwsArgumentError);
    });
  });
  group('CompetenciaService - datas', () {
    final casos = <(String, int, int)>[
      ('2026-11-30', 2026, 11),
      ('2026-12-01', 2026, 11),
      ('2026-12-09', 2026, 11),
      ('2026-12-10', 2026, 12),
      ('2026-12-31', 2026, 12),
      ('2027-01-01', 2026, 12),
      ('2027-01-09', 2026, 12),
      ('2027-01-10', 2027, 1),
      ('2024-02-29', 2024, 2),
      ('2024-03-09', 2024, 2),
      ('2024-03-10', 2024, 3),
      ('2025-02-28', 2025, 2),
    ];
    for (final (data, ano, mes) in casos) {
      test('$data pertence a $ano/$mes', () {
        expect(CompetenciaService.porData(DateTime.parse(data)),
            (ano: ano, mes: mes));
      });
    }

    test('horario nao altera a data civil da competencia', () {
      expect(CompetenciaService.porData(DateTime(2026, 12, 9, 23, 59)),
          (ano: 2026, mes: 11));
      expect(CompetenciaService.porData(DateTime(2026, 12, 10)),
          (ano: 2026, mes: 12));
    });

    test('competencia atual aceita referencia deterministica', () {
      expect(CompetenciaService.atual(referencia: DateTime(2027, 1, 5)),
          (ano: 2026, mes: 12));
    });
  });

  group('CompetenciaService - intervalos', () {
    test('novembro tem inicio inclusivo e fim exclusivo', () {
      expect(CompetenciaService.intervalo(ano: 2026, mes: 11),
          (inicio: '2026-11-10', fimExclusivo: '2026-12-10'));
    });

    test('dezembro atravessa a virada do ano', () {
      expect(CompetenciaService.intervalo(ano: 2026, mes: 12),
          (inicio: '2026-12-10', fimExclusivo: '2027-01-10'));
    });

    test('fevereiro bissexto', () {
      expect(CompetenciaService.intervalo(ano: 2024, mes: 2),
          (inicio: '2024-02-10', fimExclusivo: '2024-03-10'));
    });

    test('intervalos consecutivos sem lacunas ou sobreposicoes', () {
      for (var mes = 1; mes <= 12; mes++) {
        final seguinte = DateTime(2026, mes + 1);
        final atual = CompetenciaService.intervalo(ano: 2026, mes: mes);
        final proximo = CompetenciaService.intervalo(
            ano: seguinte.year, mes: seguinte.month);
        expect(atual.fimExclusivo, proximo.inicio);
      }
    });

    test('chave preserva referencia AAAA-MM', () {
      expect(CompetenciaService.chave(ano: 2026, mes: 1), '2026-01');
      expect(CompetenciaService.chave(ano: 2026, mes: 12), '2026-12');
    });

    test('horizonte anual termina em nove de janeiro seguinte', () {
      expect(CompetenciaService.horizonteAnual(2026), DateTime(2027, 1, 9));
    });
  });

  group('CompetenciaService - validacao', () {
    for (final (ano, mes) in [(0, 1), (9999, 1), (2026, 0), (2026, 13)]) {
      test('rejeita periodo $ano/$mes', () {
        expect(() => CompetenciaService.intervalo(ano: ano, mes: mes),
            throwsArgumentError);
        expect(() => CompetenciaService.chave(ano: ano, mes: mes),
            throwsArgumentError);
      });
    }

    test('rejeita horizonte anual invalido', () {
      expect(() => CompetenciaService.horizonteAnual(9999),
          throwsArgumentError);
    });

    test('rejeita data cuja competencia extrapola os limites', () {
      expect(() => CompetenciaService.porData(DateTime(1, 1, 9)),
          throwsArgumentError);
      expect(() => CompetenciaService.porData(DateTime(9999, 1, 10)),
          throwsArgumentError);
    });
  });
}
