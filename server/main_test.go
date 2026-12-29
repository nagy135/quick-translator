package main

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"github.com/coder/websocket/wsjson"
)

var valid = message{"translate", "abc", translation{"Grüße!", "de-en", true}}

func TestAuth(t *testing.T) {
	h := handler("test", nil)
	for _, path := range []string{"/healthz", "/v1/ws"} {
		r := httptest.NewRequest("GET", path, nil)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != 401 {
			t.Fatal(w.Code)
		}
	}
	r := httptest.NewRequest("GET", "/healthz", nil)
	r.Header.Set("Authorization", "Bearer test")
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	if w.Code != 204 || w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal(w)
	}
}

func connect(t *testing.T, s *httptest.Server, req message) (*websocket.Conn, context.Context) {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	t.Cleanup(cancel)
	c, _, err := websocket.Dial(ctx, s.URL+"/v1/ws", &websocket.DialOptions{HTTPHeader: http.Header{"Authorization": {"Bearer test"}}})
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.CloseNow() })
	if err := wsjson.Write(ctx, c, req); err != nil {
		t.Fatal(err)
	}
	return c, ctx
}

func expect(t *testing.T, s *httptest.Server, req message, want reply) {
	t.Helper()
	c, ctx := connect(t, s, req)
	var got reply
	if err := wsjson.Read(ctx, c, &got); err != nil || got != want {
		t.Fatalf("got %+v, %v; want %+v", got, err, want)
	}
	c.Close(websocket.StatusNormalClosure, "")
}

func TestRequest(t *testing.T) {
	s := httptest.NewServer(handler("test", func(ctx context.Context, in translation) (string, error) {
		if _, ok := ctx.Deadline(); !ok || in != valid.translation {
			t.Errorf("wrong request: %+v", in)
		}
		return "Greetings!", nil
	}))
	defer s.Close()
	expect(t, s, valid, reply{"result", "abc", "Greetings!", ""})
	for _, req := range []message{{}, {"translate", "a", translation{" ", "de-en", false}}, {"translate", "b", translation{"a", "invalid", false}}} {
		expect(t, s, req, reply{"error", req.ID, "", "invalid_request"})
	}
	large := valid
	large.Text = strings.Repeat("x", 128<<10)
	c, ctx := connect(t, s, large)
	if _, _, err := c.Read(ctx); websocket.CloseStatus(err) != websocket.StatusMessageTooBig {
		t.Fatal(err)
	}
}

func TestConcurrencyAndCancellation(t *testing.T) {
	started, done := make(chan struct{}, 2), make(chan struct{}, 2)
	wait := func(event <-chan struct{}) {
		t.Helper()
		select {
		case <-event:
		case <-time.After(3 * time.Second):
			t.Fatal("translation did not start or stop")
		}
	}
	s := httptest.NewServer(handler("test", func(ctx context.Context, _ translation) (string, error) {
		started <- struct{}{}
		<-ctx.Done()
		done <- struct{}{}
		return "", ctx.Err()
	}))
	defer s.Close()
	a, ctx := connect(t, s, valid)
	wait(started)
	b, _ := connect(t, s, valid)
	wait(started)
	expect(t, s, valid, reply{"error", "abc", "", "busy"})
	if err := wsjson.Write(ctx, a, message{Type: "cancel", ID: "abc"}); err != nil {
		t.Fatal(err)
	}
	wait(done)
	b.CloseNow()
	wait(done)
}

func TestFailureIsPrivate(t *testing.T) {
	s := httptest.NewServer(handler("test", func(context.Context, translation) (string, error) { return "", errors.New("private output") }))
	defer s.Close()
	expect(t, s, valid, reply{"error", "abc", "", "incomplete"})
}
func TestClaude(t *testing.T) {
	t.Setenv("TRANSLATOR_TOKEN", "secret")
	const success = `{"result":" Hallo! ","is_error":false,"subtype":"success","stop_reason":"end_turn"}`
	binary := filepath.Join(t.TempDir(), "claude")
	for _, out := range []string{success, "invalid", strings.Replace(success, "Hallo!", "", 1),
		strings.Replace(success, "false", "true", 1), strings.Replace(success, "end_turn", "max_tokens", 1)} {
		script := `#!/bin/sh
[ -z "$TRANSLATOR_TOKEN" ] && [ "$(cat)" = "Hello!" ] || exit 1
echo '` + out + `'
`
		if err := os.WriteFile(binary, []byte(script), 0700); err != nil {
			t.Fatal(err)
		}
		res, err := claude(binary)(context.Background(), translation{"Hello!", "en-de", false})
		if (err == nil) != (out == success) || (err == nil && res != "Hallo!") {
			t.Fatalf("got %q, %v", res, err)
		}
	}
}

func TestInstructions(t *testing.T) {
	for mode, task := range map[string]string{"de-en": "German into English", "en-de": "English into German", "fix-de": "Correct German"} {
		for _, prettify := range []bool{false, true} {
			prompt := translation{Mode: mode, Prettify: prettify}.instruction()
			if !strings.Contains(prompt, task) || strings.Contains(prompt, "naturally") != prettify {
				t.Fatal(prompt)
			}
		}
	}
}
