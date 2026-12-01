# Histórico de alterações

## 1.0.2 — Em preparação (build 3)

### Melhorias
- MEL-004: telas de detalhamento de receitas e despesas da competência.
- MEL-005: detalhamento de compras por cartão.
- MEL-006: limite disponível considera compras não pagas, independentemente do período selecionado.
- MEL-001: backup manual em JSON e restauração transacional com validação e backup preventivo.
- MEL-007: competência dos lançamentos comuns do dia 10 ao dia 9 do mês seguinte, identificada pelo mês inicial; regras de cartões preservadas.
- MEL-008: marcação rápida de pagamentos e recebimentos, reversão confirmada, filtros e totais por situação. Faturas e cancelados são protegidos desse fluxo.

### Compatibilidade e qualidade
- Schema SQLite e identificação Android preservados.
- 252 testes aprovados na preparação (121 unitários/widgets e 131 de integração).
- Validação prática da MEL-008 transferida para o dispositivo físico.
- Backup JSON sem criptografia: armazenar em local privado.
- A versão será publicada após regressão final e verificação do APK assinado.

## 1.0.1 — Publicada (build 2)

- Versão funcional Android com receitas, despesas, recorrências, cartões, faturas e dashboard mensal/anual.
- 108 testes automatizados aprovados na release.
- APK assinado disponível na [release v1.0.1](https://github.com/euKelsey/Controle-Financeiro-Android/releases/tag/v1.0.1).

## Planejamento 1.0.3

- Proteção dos backups e reforço da preservação de dados em atualizações.
- Modernização de dependências e ferramentas, revisão de arquitetura, segurança e testes.
