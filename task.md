# Fase 7b — Capítulos pela internet com código curto (EM ANDAMENTO, pausada em 2026-11-29)

Plano em `implementation_plan.md` (fase 7b). Depois dela: fase 10a (perfil: obras, conquistas, gráficos).
10b (ranking global) adiada pelo usuário.

- [x] ponte Go `app/android/wormhole/ponte.go` (wormhole-william v1.0.8): Enviar/Receber, progresso,
      Cancelar imediato (a biblioteca não respeita o contexto esperando o outro lado → `protegido`)
- [x] teste Go real pelos servidores públicos: `cd app/android/wormhole && WORMHOLE_REDE=1 go test -v ./...`
      (3 MB ida e volta em ~3 s; código errado só espera o outro lado → precisa cancelar/tempo limite na UI)
- [x] `scripts/gerar_wormhole.sh` → `app/android/app/libs/wormhole.aar` (5,8 MB; .so 7 MB por ABI; fora do git).
      Precisou do javac do Android Studio (`~/apps/android-studio/jbr`); gomobile/gobind em ~/go/bin
- [ ] Gradle: `implementation(files("libs/wormhole.aar"))` em app/build.gradle.kts; R8 keep `com.tradutormanga.ponte.**` e `go.**`
- [ ] Kotlin: canal `tradutor/wormhole` em MainActivity.kt (enviar/receber/cancelar; avisos do Ouvinte postados
      na thread principal → invokeMethod para o Dart)
- [ ] Dart: `servicos/compartilhar/wormhole.dart` (interface + implementação do canal; falsa nos testes),
      mensagens legíveis dos erros em inglês da biblioteca
- [ ] UI `ui/compartilhar.dart`: "Enviar pela internet" (código grande, copiar, compartilhar texto, progresso,
      cancelar) e "Receber pela internet" (digitar código, esperando/progresso, tempo limite, importarPacote/importar)
- [ ] release.sh e testar.sh aparelho chamam gerar_wormhole.sh; CI (apk): setup-go + gomobile + javac
- [ ] conferir_apk.sh: libgojni.so e classes da ponte no APK
- [ ] testes: canal falso (host); integração no app de teste enviando e recebendo no mesmo aparelho
- [ ] docs (README/CHANGELOG), versão 2.2.0, release, instalar no celular do usuário (ele pediu nas últimas)

# Fase 9 — Imagem ruim, balão cortado, velocidade (checklist)

- [x] 9e.1 tempo por etapa (`Processador.etapas`, impresso no teste de integração)
- [x] 9e.2 2 páginas por trilha (OCR/rede de uma enquanto a outra usa o isolate)
- [x] 9a escala do OCR pela letra (`nucleo/letra.dart`), releitura ampliada, dica por capítulo
- [x] 9b repescagem (regiões suspeitas, realce, mosaico)
- [x] 9c emenda entre páginas (app)
- [x] 9c emenda no script (traduzir e site)
- [x] 9e.3/9e.4: adiados (análise ~60 ms no aparelho; medir com página real pesada)
- [ ] medir no moto g75 (app de teste), testar.sh, release, docs, tag v2.1.0

