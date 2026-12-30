// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

// Command goapi prints, as JSON, what each Go package below a folder exports:
// {"linux": {"core/host": {"Discover": "func(string) error"}}}, once for each
// system, since a file may be built for one only. tools/ci/check-breakage.py
// compares two of them.
//
//	go run tools/ci/goapi/main.go <root> <folder below root>
//
// It reads syntax, not types: a variable without a written type is "var", and
// methods that reach an exported type through an embedded private one are not
// seen. Commands, internal packages, testdata and tests export nothing.
package main

import (
	"encoding/json"
	"fmt"
	"go/ast"
	"go/build"
	"go/parser"
	"go/token"
	"go/types"
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"slices"
	"strconv"
	"strings"
)

type symbols map[string]string

func main() {
	if len(os.Args) != 3 {
		fmt.Fprintln(os.Stderr, "usage: goapi <root> <folder>")
		os.Exit(64)
	}
	out := map[string]map[string]symbols{}
	for _, goos := range []string{"linux", "darwin", "windows"} {
		packages, err := readTree(os.Args[1], os.Args[2], goos)
		if err != nil {
			fmt.Fprintln(os.Stderr, "goapi:", err)
			os.Exit(1)
		}
		out[goos] = packages
	}
	if err := json.NewEncoder(os.Stdout).Encode(out); err != nil {
		fmt.Fprintln(os.Stderr, "goapi:", err)
		os.Exit(1)
	}
}

func readTree(root, folder, goos string) (map[string]symbols, error) {
	ctx := build.Default
	ctx.GOOS, ctx.GOARCH, ctx.CgoEnabled = goos, "amd64", false
	packages := map[string]symbols{}
	err := filepath.WalkDir(filepath.Join(root, folder), func(file string, entry fs.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if entry.IsDir() {
			if slices.Contains([]string{"internal", "testdata", "vendor"}, entry.Name()) {
				return filepath.SkipDir
			}
			return nil
		}
		dir, name := filepath.Split(file)
		if !strings.HasSuffix(name, ".go") || strings.HasSuffix(name, "_test.go") {
			return nil
		}
		if built, err := ctx.MatchFile(dir, name); err != nil || !built {
			return err
		}
		rel, err := filepath.Rel(root, filepath.Clean(dir))
		if err != nil {
			return err
		}
		return readFile(file, packages, filepath.ToSlash(rel))
	})
	return packages, err
}

func readFile(file string, packages map[string]symbols, name string) error {
	tree, err := parser.ParseFile(token.NewFileSet(), file, nil, parser.SkipObjectResolution)
	if err != nil || tree.Name.Name == "main" {
		return err
	}
	if packages[name] == nil {
		packages[name] = symbols{}
	}
	normalise(tree)
	for _, decl := range tree.Decls {
		switch d := decl.(type) {
		case *ast.FuncDecl:
			packages[name].addFunc(d)
		case *ast.GenDecl:
			packages[name].addDecl(d)
		}
	}
	return nil
}

// normalise drops parameter names and writes each package as its import path,
// so that neither a renamed parameter nor a renamed import looks like a change.
func normalise(tree *ast.File) {
	imports := map[string]string{}
	for _, spec := range tree.Imports {
		full, _ := strconv.Unquote(spec.Path.Value)
		local := path.Base(full)
		if spec.Name != nil {
			local = spec.Name.Name
		}
		imports[local] = full
	}
	ast.Inspect(tree, func(node ast.Node) bool {
		switch n := node.(type) {
		case *ast.FuncType:
			unname(n.Params)
			unname(n.Results)
		case *ast.SelectorExpr:
			if id, ok := n.X.(*ast.Ident); ok && imports[id.Name] != "" {
				id.Name = imports[id.Name]
			}
		}
		return true
	})
}

func unname(fields *ast.FieldList) {
	if fields == nil {
		return
	}
	var list []*ast.Field
	for _, field := range fields.List {
		for range max(1, len(field.Names)) {
			list = append(list, &ast.Field{Type: field.Type})
		}
	}
	fields.List = list
}

func (s symbols) addFunc(d *ast.FuncDecl) {
	name, signature := d.Name.Name, typeParameters(d.Type.TypeParams)+types.ExprString(d.Type)
	if !ast.IsExported(name) {
		return
	}
	if d.Recv == nil {
		s[name] = signature
		return
	}
	receiver := d.Recv.List[0].Type
	if base := baseName(receiver); ast.IsExported(base) {
		s[base+"."+name] = "(" + types.ExprString(receiver) + ") " + signature
	}
}

// baseName is the type's own name in T, *T, T[P], pkg.T.
func baseName(expr ast.Expr) string {
	switch e := expr.(type) {
	case *ast.Ident:
		return e.Name
	case *ast.StarExpr:
		return baseName(e.X)
	case *ast.IndexExpr:
		return baseName(e.X)
	case *ast.IndexListExpr:
		return baseName(e.X)
	case *ast.SelectorExpr:
		return e.Sel.Name
	}
	return ""
}

func (s symbols) addDecl(d *ast.GenDecl) {
	var last *ast.ValueSpec // a constant without a value repeats the one above
	for i, spec := range d.Specs {
		switch v := spec.(type) {
		case *ast.TypeSpec:
			if ast.IsExported(v.Name.Name) {
				s.addType(v)
			}
		case *ast.ValueSpec:
			if d.Tok == token.CONST && len(v.Values) > 0 {
				last = v
			}
			s.addValues(d.Tok, v, last, i)
		}
	}
}

func (s symbols) addValues(tok token.Token, spec, from *ast.ValueSpec, position int) {
	for i, name := range spec.Names {
		if !ast.IsExported(name.Name) {
			continue
		}
		if tok == token.VAR {
			s[name.Name] = varType(spec, i)
			continue
		}
		s[name.Name] = constant(from, i, position)
	}
}

func varType(spec *ast.ValueSpec, i int) string {
	if spec.Type != nil {
		return "var " + types.ExprString(spec.Type)
	}
	if i < len(spec.Values) {
		if lit, ok := spec.Values[i].(*ast.CompositeLit); ok {
			return "var " + types.ExprString(lit.Type)
		}
	}
	return "var"
}

func constant(from *ast.ValueSpec, i, position int) string {
	out := "const"
	if from.Type != nil {
		out += " " + types.ExprString(from.Type)
	}
	usesIota := false
	ast.Inspect(from.Values[i], func(node ast.Node) bool {
		id, ok := node.(*ast.Ident)
		usesIota = usesIota || ok && id.Name == "iota"
		return true
	})
	out += " " + types.ExprString(from.Values[i])
	if usesIota {
		out += fmt.Sprintf(" where iota is %d", position)
	}
	return out
}

func (s symbols) addType(spec *ast.TypeSpec) {
	name, params := spec.Name.Name, typeParameters(spec.TypeParams)
	switch t := spec.Type.(type) {
	case *ast.StructType:
		s[name] = "type" + params + " struct"
		s.addFields(name, t.Fields)
	case *ast.InterfaceType:
		// One more method breaks whoever implements it, so it is one symbol.
		s[name] = "type" + params + " interface{" + strings.Join(methods(t), "; ") + "}"
	default:
		equals := ""
		if spec.Assign.IsValid() {
			equals = "= "
		}
		s[name] = "type" + params + " " + equals + types.ExprString(spec.Type)
	}
}

func (s symbols) addFields(owner string, fields *ast.FieldList) {
	for _, field := range fields.List {
		if len(field.Names) == 0 {
			if name := baseName(field.Type); ast.IsExported(name) {
				s[owner+"."+name] = "embedded " + types.ExprString(field.Type)
			}
		}
		for _, name := range field.Names {
			if ast.IsExported(name.Name) {
				s[owner+"."+name.Name] = "field " + types.ExprString(field.Type)
			}
		}
	}
}

func methods(t *ast.InterfaceType) []string {
	var out []string
	for _, field := range t.Methods.List {
		if len(field.Names) == 0 {
			out = append(out, types.ExprString(field.Type))
		}
		for _, name := range field.Names {
			out = append(out, name.Name+strings.TrimPrefix(types.ExprString(field.Type), "func"))
		}
	}
	slices.Sort(out)
	return out
}

func typeParameters(fields *ast.FieldList) string {
	if fields == nil {
		return ""
	}
	var out []string
	for _, field := range fields.List {
		for _, name := range field.Names {
			out = append(out, name.Name+" "+types.ExprString(field.Type))
		}
	}
	return "[" + strings.Join(out, ", ") + "]"
}
