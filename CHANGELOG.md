# Histórico de versões

## App 1.1.0 (versionCode 2100) — 2026-11-28

### Corrigido
- **Tradução não funcionava no APK instalado** e a tela de configurações dizia
  que os idiomas estavam indisponíveis. O R8 (otimizador do build release)
  removia classes do ML Kit criadas por reflexão e o plugin de tradução nem se
  registrava. Regras de *keep* adicionadas; o teste de integração agora roda
  com o R8 ligado e `scripts/conferir_apk.sh` barra um APK com esse defeito.
- Configurações mostram o motivo real do erro (e "Tentar de novo"); inglês
  aparece como embutido, sem o botão "Remover" que não fazia nada.
- Falha de OCR era marcada como falha de tradução.
- Apagar um capítulo durante o processamento podia recriar a pasta dele.
- "Refazer" durante o processamento deixava páginas pendentes com o capítulo
  marcado como pronto.
- APK único era recusado como "downgrade" por cima do APK de 64 bits.

### Melhorado
- Cache de traduções só de acréscimo (não reescreve o arquivo todo na thread da interface).
- Tela e esteira compartilham o mesmo estado do capítulo (menos leituras de disco).
- APK único menor (sem bibliotecas x86): 134 → 105 MB.
- Testes de integração usam um app separado (`…tradutor_manga.teste`).

## App 1.0.0 (versionCode 2001) — 2026-11-28
- Primeira versão: OCR e tradução no aparelho (ML Kit), motor da página
  portado do script v3.6, texto desenhado na GPU, leitor, .zip/.cbz.
- **Defeito conhecido:** tradução quebrada no APK release (corrigido na 1.1.0).

## Script 3.6 — 2026-11-28
- Parte de imagem 6–11x mais rápida; retícula não vira mais "balão";
  onomatopeia fora de balão tratada como texto na arte; `.cbz` com as partes
  de webtoon em ordem; caixa do OCR fora da página não derruba a página.

## Script 3.5
- Tolerância a erros (Termux, iSH, a-Shell), texto pequeno, onomatopeias,
  limpeza do texto antes de traduzir. Detalhes em `docs/historico/`.

## Script 3.4
- Versão original.
