# Fase 7 — Compartilhar por pacote e link na Wi-Fi (checklist) — implementada (app 1.9.0)

- [x] No celular: teste de integração da 1.8.0 no app de teste (passou)
- [x] `Capitulo.id/modificado` + migração dos capítulos antigos
- [x] `lib/dados/pacote.dart` — exportar/importar pacote (.cbz com tradutor.json, originais, OCR)
- [x] `biblioteca.dart`/`indice.dart` — zip de pasta em pacote, substituir, garantirCaminho, importar desvia
- [x] `servicos/compartilhar/servidor.dart` e `cliente.dart`
- [x] `processador.dart` — receberPacote, sincronizar
- [x] `ui/compartilhar.dart` (TelaLink, TelaReceber) + `inicio.dart`
- [x] `qr_flutter`, `mobile_scanner` (unbundled), câmera, R8
- [x] `test/compartilhar_test.dart`
- [x] testar.sh, release (R8), docs, commit + tag v1.9.0 (integração no celular: 4/4, link pelo IP da Wi-Fi)
- [ ] No celular: link entre o app e o navegador do PC, `curl -OJ`

# Fase 6 — Senha do app (checklist) — concluída (app 1.8.0)

- [x] `lib/dados/seguranca.dart` — PBKDF2-SHA256 + sal no cofre, espera crescente após 5 erros (persistente)
- [x] `lib/servicos/bloqueio.dart` — ao abrir / ao voltar após N min, semBloquear (seletor, compartilhar), biometria, FLAG_SECURE
- [x] `lib/ui/bloqueio.dart` — Porteiro por cima de todas as telas (Overlay próprio), TelaBloqueio
- [x] Configurações: criar (aviso de esquecer), trocar, tirar, minutos, digital, esconder nos recentes
- [x] Android: FlutterFragmentActivity, temas AppCompat, canal tradutor/janela
- [x] Testes (`seguranca_test.dart`, 9) — o da tela achou o defeito do Overlay (falha sem a correção)
- [x] testar.sh, release, docs, commit + tag
- [ ] No celular: digital, FLAG_SECURE e o tema AppCompat (precisa de licença para usar o aparelho)
