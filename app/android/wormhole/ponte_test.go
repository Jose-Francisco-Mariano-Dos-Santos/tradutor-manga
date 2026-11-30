package ponte

import (
	"bytes"
	"crypto/rand"
	"os"
	"path/filepath"
	"testing"
	"time"
)

type ouvinte struct {
	codigo   chan string
	fim      chan string
	recebido string
	total    int64
}

func novo() *ouvinte                             { return &ouvinte{codigo: make(chan string, 1), fim: make(chan string, 1)} }
func (o *ouvinte) Codigo(c string)               { o.codigo <- c }
func (o *ouvinte) Progresso(feito, total int64)  { o.total = total }
func (o *ouvinte) Recebido(caminho, nome string) { o.recebido = caminho }
func (o *ouvinte) Fim(erro string)               { o.fim <- erro }

// Ida e volta pelos servidores públicos (precisa de internet):
// WORMHOLE_REDE=1 go test ./...
func TestIdaEVolta(t *testing.T) {
	if os.Getenv("WORMHOLE_REDE") == "" {
		t.Skip("sem WORMHOLE_REDE=1")
	}
	dir := t.TempDir()
	dados := make([]byte, 3<<20)
	rand.Read(dados)
	orig := filepath.Join(dir, "cap.cbz")
	os.WriteFile(orig, dados, 0o644)
	saida := filepath.Join(dir, "saida")
	os.Mkdir(saida, 0o755)

	env := novo()
	Enviar(orig, "Capítulo 1.cbz", "", "", env)
	var codigo string
	select {
	case codigo = <-env.codigo:
	case e := <-env.fim:
		t.Fatalf("enviar: %s", e)
	case <-time.After(30 * time.Second):
		t.Fatal("sem código")
	}
	t.Logf("código %s", codigo)
	rec := novo()
	Receber(codigo, saida, "", "", rec)
	for _, o := range []*ouvinte{rec, env} {
		select {
		case e := <-o.fim:
			if e != "" {
				t.Fatalf("erro: %s", e)
			}
		case <-time.After(2 * time.Minute):
			t.Fatal("demorou")
		}
	}
	got, _ := os.ReadFile(rec.recebido)
	if filepath.Base(rec.recebido) != "Capítulo 1.cbz" || !bytes.Equal(got, dados) {
		t.Fatalf("arquivo diferente: %s (%d bytes)", rec.recebido, len(got))
	}
}

func TestCodigoErradoCancelado(t *testing.T) {
	if os.Getenv("WORMHOLE_REDE") == "" {
		t.Skip("sem WORMHOLE_REDE=1")
	}
	rec := novo()
	tr := Receber("1-codigo-inexistente", t.TempDir(), "", "", rec)
	time.AfterFunc(3*time.Second, tr.Cancelar)
	select {
	case e := <-rec.fim:
		if e == "" {
			t.Fatal("deveria falhar")
		}
		t.Logf("erro esperado: %s", e)
	case <-time.After(30 * time.Second):
		t.Fatal("não parou")
	}
}
