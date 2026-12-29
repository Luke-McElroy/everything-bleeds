// Records what the vendored goccwc binary (original/goccwc) prints for the
// chosen inputs and writes cases.jsonl in the current directory.
// Run from the unit directory: go run original/record.go
//
// Every line is one case: { id, fn, args, ok, note }.
// args is { flags, stdin, files }. ok is { stdout, exit }.
// cases.jsonl is the ground truth for the port; do not edit it by hand.
// To add a case, add its input below and run this script again.

package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
)

type caseSpec struct {
	id    string
	flags []string
	stdin string
	files map[string]string
	note  string
}

type args struct {
	Flags []string          `json:"flags"`
	Stdin string            `json:"stdin"`
	Files map[string]string `json:"files"`
}

type okResult struct {
	Stdout string `json:"stdout"`
	Exit   int    `json:"exit"`
}

type record struct {
	ID   string   `json:"id"`
	Fn   string   `json:"fn"`
	Args args     `json:"args"`
	Ok   okResult `json:"ok"`
	Note string   `json:"note"`
}

func oneFile(name, content string) map[string]string {
	return map[string]string{name: content}
}

var specs = []caseSpec{
	{"01", []string{}, "", nil, "empty stdin: all zeroes, byte/word/line default mode"},
	{"02", []string{}, "hello", nil, "no trailing newline still counts as one word"},
	{"03", []string{"-l"}, "a\nb\n", nil, "lines only"},
	{"04", []string{"-c"}, "hello\n", nil, "bytes only"},
	{"05", []string{"-w"}, "a b\nc\n", nil, "words only"},
	{"06", []string{"-m"}, "café\n", nil, "chars count UTF-8 runes, not bytes"},
	{"07", []string{}, "café 🙂\n", nil, "default mode with multibyte runes and emoji"},
	{"08", []string{"-w"}, " hello\n", nil, "leading-space quirk: prevChar starts at NUL (not space), so the leading space counts a phantom word (words=2)"},
	{"09", []string{"-w"}, "  \n", nil, "whitespace-only quirk: first space follows NUL so words=1"},
	{"10", []string{}, "a\r\nb\r\n", nil, "CRLF counts \\r as whitespace and \\n as newline"},
	{"11", []string{"-l"}, "a\nb", nil, "no trailing newline: lines counts only \\n"},
	{"12", []string{"-l", "-w"}, "a b\nc d\n", nil, "combined flags: lines then words, no bytes"},
	{"13", []string{"-m"}, "🙂🙂\n", nil, "chars counts two emoji plus newline as 3 runes"},
	{"14", []string{}, "a\tb\n", nil, "tab is whitespace"},
	{"15", []string{}, "", oneFile("a.txt", "one two\nthree\n"), "single file: counts then filename"},
	{"16", []string{"-c"}, "", oneFile("a.txt", ""), "empty file"},
	{"17", []string{}, "", map[string]string{"a.txt": "one two\nthree\n", "b.txt": "four\n"}, "two files: per-file rows then total row"},
	{"18", []string{"-m"}, "", map[string]string{"a.txt": "café\n", "b.txt": "🙂\n"}, "multi-file chars quirk: totals.chars is never accumulated, total row prints 0"},
	{"19", []string{"-l"}, "", map[string]string{"a.txt": "a\nb\n", "b.txt": "c\n"}, "multi-file lines with total"},
	{"20", []string{"-w"}, "", oneFile("a.txt", "café tea\n"), "word count with non-ASCII word"},
	{"21", []string{"-m"}, "", nil, "empty stdin chars only"},
	{"22", []string{}, "\n\n\n", nil, "blank lines: three lines, zero words"},
}

func main() {
	unitDir, err := os.Getwd()
	if err != nil {
		fatal(err)
	}

	tmp, err := os.MkdirTemp("", "ccwc-record-")
	if err != nil {
		fatal(err)
	}
	defer os.RemoveAll(tmp)

	// goccwc is its own Go module (original/goccwc/go.mod); build it from that
	// directory so the unit directory itself needs no go.mod.
	bin := filepath.Join(tmp, "goccwc")
	build := exec.Command("go", "build", "-o", bin, ".")
	build.Dir = filepath.Join(unitDir, "original", "goccwc")
	if out, err := build.CombinedOutput(); err != nil {
		fatalf("go build goccwc: %v\n%s", err, out)
	}

	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)

	for _, s := range specs {
		caseDir := filepath.Join(tmp, "case-"+s.id)
		if err := os.MkdirAll(caseDir, 0o755); err != nil {
			fatal(err)
		}
		names := make([]string, 0, len(s.files))
		for name := range s.files {
			if err := os.WriteFile(filepath.Join(caseDir, name), []byte(s.files[name]), 0o644); err != nil {
				fatal(err)
			}
			names = append(names, name)
		}
		sort.Strings(names)

		cmdArgs := append([]string{}, s.flags...)
		cmdArgs = append(cmdArgs, names...)

		cmd := exec.Command(bin, cmdArgs...)
		cmd.Dir = caseDir
		cmd.Stdin = strings.NewReader(s.stdin)
		var stdout, stderr bytes.Buffer
		cmd.Stdout = &stdout
		cmd.Stderr = &stderr
		runErr := cmd.Run()
		if runErr != nil {
			fatalf("case %s: goccwc exited non-zero: %v\nstderr: %s", s.id, runErr, stderr.String())
		}

		files := map[string]string{}
		for k, v := range s.files {
			files[k] = v
		}
		flags := append([]string{}, s.flags...)

		rec := record{
			ID:   s.id,
			Fn:   "wc",
			Args: args{Flags: flags, Stdin: s.stdin, Files: files},
			Ok:   okResult{Stdout: stdout.String(), Exit: 0},
			Note: s.note,
		}
		if err := enc.Encode(rec); err != nil {
			fatal(err)
		}
	}

	if err := os.WriteFile("cases.jsonl", buf.Bytes(), 0o644); err != nil {
		fatal(err)
	}
	fmt.Printf("wrote %d cases to cases.jsonl\n", len(specs))
}

func fatal(err error) {
	fmt.Fprintln(os.Stderr, err)
	os.Exit(1)
}

func fatalf(format string, a ...any) {
	fmt.Fprintf(os.Stderr, format+"\n", a...)
	os.Exit(1)
}
