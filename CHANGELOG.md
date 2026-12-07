# Histórico de alterações

## 1.0.3 — 07/12/2026 (build 8, homologada)

- MEL-009: competência financeira configurável, dias 1 a 31.
- MEL-010: visão geral inicial e planejamento anual em página dedicada.
- MEL-011: novos lançamentos manuais iniciam pendentes; marcador circular, status Pago, confirmação de pagamento/recebimento e reversão, preservação da rolagem durante atualização.
- Schema SQLite e identificação Android mantidos.
- 264 testes aprovados na regressão final (132 unitários/widgets e 132 de integração).
- Análise estática: zero erros e warnings; 55 ocorrências informativas.
- Homologação final no Galaxy S25 FE concluída pelo usuário, incluindo confirmação de pagamento e reversão e preservação da posição da lista.
- APK release (52,7 MB) compilado localmente; assinatura APK v2 verificada com sucesso (RSA 2048 bits).
- SHA-256 do APK local: `ed2090114c5f0638ed88b6d7d042f7b00c523039a36575dfef2b9d4986577548`.
- APK oficial publicado na [release v1.0.3](https://github.com/euKelsey/Controle-Financeiro-Android/releases/tag/v1.0.3) em 07/12/2026; digest SHA-256 informado pelo GitHub coincide com o hash local (55.261.401 bytes).
- Atualização 1.0.1 → 1.0.2 validada pelo usuário no aparelho, sem perda dos dados.
- Backup e restauração da versão de homologação validados pelo usuário no Galaxy S25 FE; alterações de backup fora do escopo atual.

## 1.0.2 — 01/12/2026 (build 3)

### Melhorias
- MEL-004: telas de detalhamento de receitas e despesas da competência.
- MEL-005: detalhamento de compras por cartão.
- MEL-006: limite disponível considera compras não pagas, independentemente do período selecionado.
- MEL-001: backup manual em JSON e restauração transacional com validação e backup preventivo.
- MEL-007: competência dos lançamentos comuns do dia 10 ao dia 9 do mês seguinte, identificada pelo mês inicial; regras de cartões preservadas.
- MEL-008: marcação rápida de pagamentos e recebimentos, reversão confirmada, filtros e totais por situação. Faturas e cancelados são protegidos desse fluxo.

### Compatibilidade e qualidade
- Schema SQLite e identificação Android preservados.
- 252 testes aprovados na regressão final (121 unitários/widgets e 131 de integração).
- Validação prática da MEL-008 transferida para o dispositivo físico.
- Backup JSON sem criptografia: armazenar em local privado.
- APK assinado, com certificado compatível com a V1.0.1, publicado na [release v1.0.2](https://github.com/euKelsey/Controle-Financeiro-Android/releases/tag/v1.0.2).
- SHA-256 do APK local validado: `74e1830d3fee357d66c4f74b11d3a39edbfd19475ec4003fc508d66f670af1c4`.
- Conferência do arquivo publicado e validação da preservação dos dados no dispositivo físico pendentes.

## 1.0.1 — Publicada (build 2)

- Versão funcional Android com receitas, despesas, recorrências, cartões, faturas e dashboard mensal/anual.
- 108 testes automatizados aprovados na release.
- APK assinado disponível na [release v1.0.1](https://github.com/euKelsey/Controle-Financeiro-Android/releases/tag/v1.0.1).

## Planejamento futuro

- Avaliação da proteção dos backups; backup e restauração atuais homologados, sem mudanças adicionais nesta versão.
- Modernização de dependências e ferramentas, revisão de arquitetura, segurança e testes.
