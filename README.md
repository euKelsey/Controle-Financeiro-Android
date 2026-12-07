# Controle Financeiro Android

![Versão](https://img.shields.io/badge/versão-1.0.3-success?style=flat-square)
![Flutter](https://img.shields.io/badge/Flutter-027DFD?style=flat-square&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?style=flat-square&logo=dart&logoColor=white)
![SQLite](https://img.shields.io/badge/SQLite-17638B?style=flat-square&logo=sqlite&logoColor=white)

Aplicativo pessoal de gerenciamento financeiro para Android, desenvolvido para organizar receitas, despesas, cartões de crédito e faturas, com acompanhamento mensal e anual.

**Status:** versão 1.0.3 (build 8) homologada em 07/12/2026 no Galaxy S25 FE, com 264 testes automatizados aprovados. APK oficial publicado no GitHub em 07/12/2026.

## Download e instalação

[**Baixar APK da versão 1.0.3**](https://github.com/euKelsey/Controle-Financeiro-Android/releases/download/v1.0.3/Controle-Financeiro-Android-v1.0.3.apk) · [Notas da versão](https://github.com/euKelsey/Controle-Financeiro-Android/releases/tag/v1.0.3) · [Versões anteriores](https://github.com/euKelsey/Controle-Financeiro-Android/releases)

- APK release assinado digitalmente (52,7 MiB; 55.261.401 bytes). SHA-256 conferido com o digest informado pelo GitHub.
- Baixe o arquivo no dispositivo Android e autorize a instalação pelo aplicativo de origem, se solicitado pelo sistema.
- Os dados são armazenados localmente. O aplicativo inclui backup e restauração manual em JSON; os arquivos não são criptografados. Mantenha-os em local privado. Não desinstale o aplicativo para atualizar, pois isso pode apagar os dados.

## Funcionalidades

- Login local e gerenciamento de categorias.
- Cadastro e gerenciamento de receitas, despesas e cartões de crédito.
- Compras no cartão, edição e cancelamento de compras e acompanhamento de faturas.
- Lançamentos fixos e recorrentes, com duração definida ou indeterminada.
- Dashboard inicial com saldo previsto e realizado, receitas e despesas, comprometimento da renda e vencimentos pendentes.
- Detalhamento mensal e planejamento anual em página dedicada.
- Gráfico interativo de receitas e despesas e detalhamento mensal.
- Vencimentos filtrados pelo mês selecionado.
- Detalhamento de receitas, despesas e compras por cartão em telas dedicadas.
- Limite disponível calculado considerando compras ainda não pagas.
- Backup e restauração manual dos dados, com validação e transação SQLite.
- Competência financeira configurável na aba Mais (dias 1 a 31; padrão 10); em meses curtos utiliza-se o último dia. Faturas mantêm seu próprio ciclo.
- Novos lançamentos manuais iniciam pendentes; marcador circular, etiquetas Pago/Pendente e filtros de situação.
- Confirmação de pagamentos, recebimentos e reversões, mantendo a posição da lista durante a atualização.
- Temas claro e escuro, calendários em português e datas padronizadas.

## Arquitetura

O projeto separa interface, regras de negócio e persistência de dados.

| Diretório | Responsabilidade |
|---|---|
| `lib/app/` | Organização da aplicação |
| `lib/models/` | Modelos de dados |
| `lib/repositories/` | Acesso aos dados |
| `lib/services/` | Regras de negócio |
| `lib/database/` | Persistência SQLite |
| `lib/screens/` | Interface |
| `lib/theme/` | Temas |
| `test/` e `integration_test/` | Testes automatizados |

## Execução para desenvolvimento

Requisitos: Flutter SDK, ambiente Android configurado e dispositivo ou emulador.

```bash
git clone https://github.com/euKelsey/Controle-Financeiro-Android.git
cd Controle-Financeiro-Android
flutter pub get
flutter run
```

## Qualidade e testes

Resultados da regressão final da v1.0.3:

| Suite | Testes aprovados |
|---|---:|
| Unitários e de interface | 132 |
| Integração | 132 |
| Total | 264 |

Análise estática sem erros ou avisos de nível warning; 55 ocorrências informativas registradas.

Homologação no Galaxy S25 FE: competência configurável, nova dashboard, backup/restauração, marcação e reversão de pagamentos, alinhamento dos cards e preservação da rolagem.

```bash
flutter analyze
flutter test
flutter test integration_test
```

Os testes de integração exigem um dispositivo ou emulador compatível.

Consulte o [histórico de alterações](CHANGELOG.md).

## Próximos passos

- Backup e restauração homologados; nenhuma alteração adicional prevista nesta versão.
- Avaliação futura da proteção dos backups, sem compromisso de implementação nesta versão.
- Revisão de dependências, arquitetura, segurança e desempenho.
- Avaliação futura de uma versão para iOS.

A aplicação é independente da versão desktop; sincronização entre plataformas não faz parte do planejamento atual.

---

*Projeto pessoal voltado ao aprendizado prático e à evolução contínua de uma aplicação funcional.*
