package main

import (
	"context"
	"crypto/subtle"
	"log"
	"net/http"
	"os"
	"os/exec"
	"strings"
	"time"

	"github.com/coder/websocket"
	"github.com/coder/websocket/wsjson"
)

type translation struct {
	Text     string `json:"text"`
	Mode     string `json:"mode"`
	Prettify bool   `json:"prettify"`
}

type translator func(context.Context, translation) (string, error)

type message struct {
	Type string `json:"type"`
	ID   string `json:"id"`
	translation
}

type reply struct {
	Type   string `json:"type"`
	ID     string `json:"id"`
	Result string `json:"result,omitempty"`
	Error  string `json:"error,omitempty"`
}

// One socket per submission. Keep reading while Claude runs so disconnecting
// or explicitly cancelling the matching request terminates the child process.
func serveTranslation(c *websocket.Conn, slots chan struct{}, translate translator) {
	defer c.CloseNow()
	c.SetReadLimit(128 << 10)
	readCtx, stop := context.WithTimeout(context.Background(), 10*time.Second)
	defer stop()
	var req message
	if err := wsjson.Read(readCtx, c, &req); err != nil {
		return
	}
	send := func(out reply) {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		out.ID = req.ID
		if wsjson.Write(ctx, c, out) == nil {
			c.Close(websocket.StatusNormalClosure, "")
		}
	}
	if req.Type != "translate" || req.ID == "" || len(req.ID) > 100 || strings.TrimSpace(req.Text) == "" || req.instruction() == "" {
		send(reply{Type: "error", Error: "invalid_request"})
		return
	}
	select {
	case slots <- struct{}{}:
	default:
		send(reply{Type: "error", Error: "busy"})
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	go func() {
		for {
			var next message
			if err := wsjson.Read(context.Background(), c, &next); err != nil || (next.Type == "cancel" && next.ID == req.ID) {
				cancel()
				return
			}
		}
	}()
	result, err := translate(ctx, req.translation)
	<-slots
	switch {
	case ctx.Err() == context.Canceled:
		c.Close(websocket.StatusNormalClosure, "cancelled")
	case ctx.Err() == context.DeadlineExceeded:
		send(reply{Type: "error", Error: "timeout"})
	case err != nil:
		send(reply{Type: "error", Error: "incomplete"})
	default:
		send(reply{Type: "result", Result: result})
	}
}

func handler(token string, translate translator) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	})
	slots := make(chan struct{}, 2)
	mux.HandleFunc("GET /v1/ws", func(w http.ResponseWriter, r *http.Request) {
		c, err := websocket.Accept(w, r, nil)
		if err == nil {
			serveTranslation(c, slots, translate)
		}
	})
	expected := []byte("Bearer " + token)
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		if subtle.ConstantTimeCompare([]byte(r.Header.Get("Authorization")), expected) != 1 {
			http.Error(w, "Unauthorized", http.StatusUnauthorized)
			return
		}
		mux.ServeHTTP(w, r)
	})
}

func main() {
	token := os.Getenv("TRANSLATOR_TOKEN")
	if len(token) < 32 || strings.ContainsAny(token, " \t\r\n") {
		log.Fatal("Set TRANSLATOR_TOKEN to a random token of at least 32 characters")
	}
	binary, err := exec.LookPath("claude")
	if err != nil {
		log.Fatal("Install Claude Code and sign in first")
	}
	addr := os.Getenv("TRANSLATOR_ADDR")
	if addr == "" {
		addr = "127.0.0.1:8787"
	}
	server := http.Server{
		Addr: addr, Handler: handler(token, claude(binary)),
		ReadTimeout: 10 * time.Second, WriteTimeout: 105 * time.Second,
		IdleTimeout: 60 * time.Second, MaxHeaderBytes: 16 << 10,
	}
	log.Printf("Quick Translator listening on %s", addr)
	log.Fatal(server.ListenAndServe())
}
