# Fase 1 — Escolha do tradutor (checklist) — concluída (app 1.4.0)

- [x] Dependências `http`, `flutter_secure_storage`; permissão INTERNET no manifesto principal
- [x] `lib/servicos/traducao/motor.dart` — interface com `traduzirLote`, `id`, `precisaInternet`; erros HTTP legíveis
- [x] `lib/servicos/traducao/llm.dart` — prompt de mangá + JSON numerado (comum a Groq/Gemini)
- [x] `groq.dart`, `deepl.dart` (+ consumo), `microsoft.dart`, `gemini.dart`, `libretranslate.dart`
- [x] `lib/servicos/tradutor.dart` — cadeia de motores + ML Kit de reserva, aviso, cache por motor, `versaoCache` 3
- [x] `lib/dados/preferencias.dart` — cadeia/extras em `tradutores.json`, chaves no cofre (secure storage)
- [x] `Config.tradutor` (motor por capítulo) + processador/ambiente
- [x] `lib/ui/config.dart` — seção "Tradutor" (ligar, ordem, chave, testar, consumo)
- [x] `lib/ui/inicio.dart` — escolher tradutor no "Novo capítulo"
- [x] Testes com `MockClient` (pedido, lote, erros, reserva, chave fora dos arquivos)
- [x] Script Python: `--tradutor deepl` + `DEEPL_KEY`
- [x] `scripts/testar.sh`, `scripts/release.sh`, CLAUDE.md (árvore), CHANGELOG, plano, commit + tag

Falta (precisa de você): testar com chaves reais no celular (Groq/DeepL), pelo app de teste.
