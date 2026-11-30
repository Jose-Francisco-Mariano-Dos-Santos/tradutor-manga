// Ponte do Magic Wormhole (wormhole-william) para o app: enviar e receber um
// arquivo com código curto, progresso e cancelamento. Compilada com
// `gomobile bind` numa .aar (scripts/gerar_wormhole.sh); o Kotlin chama
// Enviar/Receber e recebe os avisos pelo Ouvinte (em outra thread).
package ponte

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"sync"

	"github.com/psanford/wormhole-william/wormhole"
)

// Ouvinte recebe os avisos da transferência (chamado de outra thread).
type Ouvinte interface {
	Codigo(codigo string)
	Progresso(feito int64, total int64)
	Recebido(caminho string, nome string)
	// Fim: erro vazio = deu certo.
	Fim(erro string)
}

// Transferencia em andamento.
type Transferencia struct {
	cancelar context.CancelFunc
	o        *protegido
}

// Cancelar interrompe a transferência na hora: o Ouvinte recebe Fim("cancelado")
// e nada mais depois (a biblioteca nem sempre respeita o contexto enquanto
// espera o outro lado).
func (t *Transferencia) Cancelar() {
	t.cancelar()
	t.o.Fim("cancelado")
}

// protegido repassa os avisos até o primeiro Fim; depois ignora.
type protegido struct {
	o     Ouvinte
	trava sync.Mutex
	fim   bool
}

func (p *protegido) vivo() bool {
	p.trava.Lock()
	defer p.trava.Unlock()
	return !p.fim
}
func (p *protegido) Codigo(c string) {
	if p.vivo() {
		p.o.Codigo(c)
	}
}
func (p *protegido) Progresso(feito, total int64) {
	if p.vivo() {
		p.o.Progresso(feito, total)
	}
}
func (p *protegido) Recebido(caminho, nome string) {
	if p.vivo() {
		p.o.Recebido(caminho, nome)
	}
}
func (p *protegido) Fim(erro string) {
	p.trava.Lock()
	ja := p.fim
	p.fim = true
	p.trava.Unlock()
	if !ja {
		p.o.Fim(erro)
	}
}

func cliente(mailbox, transit string) *wormhole.Client {
	return &wormhole.Client{RendezvousURL: mailbox, TransitRelayAddress: transit, PassPhraseComponentLength: 2}
}

// Enviar oferece o arquivo [caminho] com o nome [nome]; o código sai em Codigo.
// mailbox/transit vazios = servidores públicos do Magic Wormhole.
func Enviar(caminho, nome, mailbox, transit string, ouvinte Ouvinte) *Transferencia {
	ctx, cancelar := context.WithCancel(context.Background())
	o := &protegido{o: ouvinte}
	go func() {
		defer cancelar()
		f, err := os.Open(caminho)
		if err != nil {
			o.Fim(err.Error())
			return
		}
		defer f.Close()
		codigo, res, err := cliente(mailbox, transit).SendFile(ctx, nome, f,
			wormhole.WithProgress(func(feito, total int64) { o.Progresso(feito, total) }))
		if err != nil {
			o.Fim(err.Error())
			return
		}
		o.Codigo(codigo)
		select {
		case r := <-res:
			if r.Error != nil {
				o.Fim(r.Error.Error())
			} else if !r.OK {
				o.Fim("transferência recusada")
			} else {
				o.Fim("")
			}
		case <-ctx.Done():
			o.Fim("cancelado")
		}
	}()
	return &Transferencia{cancelar, o}
}

// Receber baixa o arquivo do [codigo] para a pasta [destino] (nome do outro
// lado, sem caminho). Pasta enviada pelo programa do PC chega como .zip.
func Receber(codigo, destino, mailbox, transit string, ouvinte Ouvinte) *Transferencia {
	ctx, cancelar := context.WithCancel(context.Background())
	o := &protegido{o: ouvinte}
	go func() {
		defer cancelar()
		msg, err := cliente(mailbox, transit).Receive(ctx, strings.TrimSpace(codigo))
		if err != nil {
			o.Fim(err.Error())
			return
		}
		nome := filepath.Base(msg.Name)
		switch msg.Type {
		case wormhole.TransferFile:
		case wormhole.TransferDirectory:
			nome += ".zip"
		default:
			o.Fim("o outro lado mandou texto, não um arquivo")
			return
		}
		if nome == "." || nome == "/" || nome == "" {
			nome = "recebido"
		}
		caminho := filepath.Join(destino, nome)
		if err := copiar(ctx, caminho, msg, msg.TransferBytes64, o); err != nil {
			os.Remove(caminho)
			o.Fim(err.Error())
			return
		}
		if !o.vivo() {
			os.Remove(caminho) // cancelado no fim
			return
		}
		o.Recebido(caminho, nome)
		o.Fim("")
	}()
	return &Transferencia{cancelar, o}
}

func copiar(ctx context.Context, caminho string, r io.Reader, total int64, o *protegido) error {
	f, err := os.Create(caminho)
	if err != nil {
		return err
	}
	defer f.Close()
	buf := make([]byte, 256*1024)
	var feito int64
	for {
		if ctx.Err() != nil {
			return errors.New("cancelado")
		}
		n, err := r.Read(buf)
		if n > 0 {
			if _, e := f.Write(buf[:n]); e != nil {
				return e
			}
			feito += int64(n)
			o.Progresso(feito, total)
		}
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return fmt.Errorf("recebendo: %w", err)
		}
	}
}
