// SPDX-License-Identifier: Apache-2.0 OR MIT
// Copyright (c) 2015-2026 Sebastien Rousseau

package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/signal"

	"github.com/sebastienrousseau/dot-core/host"
	"github.com/sebastienrousseau/dot-core/protocol"
	"github.com/sebastienrousseau/dot-core/transaction"
)

// options holds the flags of every command; each command defines its own.
type options struct {
	root, plugin, planID, assurance string
	audit, process                  bool
}

// command is one dot-core subcommand. flags and check are optional; run works
// on the opened root.
type command struct {
	flags func(*flag.FlagSet, *options)
	check func(options) error
	run   func(*transaction.Engine, options) error
}

var commands = map[string]command{
	"init":              {}, // run handles it: there is no root to open yet
	"register":          {flags: registerFlags, check: checkRegister, run: register},
	"apply":             {flags: applyFlags, check: checkApply, run: apply},
	"archive":           {flags: archiveFlags, check: checkArchive, run: archive},
	"status":            {run: printed((*transaction.Engine).Status)},
	"plan-id":           {run: printed((*transaction.Engine).PlanID)},
	"recover":           {run: func(e *transaction.Engine, _ options) error { return e.Recover(false) }},
	"rollback":          {run: func(e *transaction.Engine, _ options) error { return e.Recover(true) }},
	"retry-effects":     {run: func(e *transaction.Engine, _ options) error { return e.ApplyEffects() }},
	"discard-abandoned": {run: func(e *transaction.Engine, _ options) error { return e.DiscardAbandoned() }},
}

var errExplicit = errors.New("DOT_E_POLICY: command requires an explicit plugin or plan ID")

func registerFlags(f *flag.FlagSet, o *options) {
	f.StringVar(&o.plugin, "plugin", "", "absolute hello executable")
	f.StringVar(&o.assurance, "assurance", protocol.AssuranceAudit, "required plugin assurance: audit or process")
}

func checkRegister(o options) error {
	if o.plugin == "" {
		return errExplicit
	}
	if o.assurance != protocol.AssuranceAudit && o.assurance != protocol.AssuranceProcess {
		return fmt.Errorf("DOT_E_POLICY: unsupported assurance")
	}
	return nil
}

func register(e *transaction.Engine, o options) error {
	return host.RegisterWithAssurance(e, o.plugin, o.assurance)
}

func applyFlags(f *flag.FlagSet, o *options) {
	f.BoolVar(&o.audit, "allow-audit-plugin", false, "explicitly accept trusted unsandboxed demo plugin")
	f.BoolVar(&o.process, "require-process-sandbox", false, "require the Linux Landlock/seccomp process sandbox")
}

func checkApply(o options) error {
	if o.audit == o.process {
		return fmt.Errorf("DOT_E_POLICY: select exactly one assurance flag")
	}
	return nil
}

func apply(e *transaction.Engine, o options) error {
	ctx, cancel := signal.NotifyContext(context.Background(), os.Interrupt)
	defer cancel()
	if o.process {
		return host.ApplyContained(ctx, e)
	}
	return host.Apply(ctx, e, o.audit)
}

func archiveFlags(f *flag.FlagSet, o *options) {
	f.StringVar(&o.planID, "plan-id", "", "exact sealed transaction ID to archive")
}

func checkArchive(o options) error {
	if o.planID == "" {
		return errExplicit
	}
	return nil
}

func archive(e *transaction.Engine, o options) error { return e.Archive(o.planID) }

// printed runs a query and prints its answer.
func printed(query func(*transaction.Engine) (string, error)) func(*transaction.Engine, options) error {
	return func(e *transaction.Engine, _ options) error {
		answer, err := query(e)
		if err == nil {
			fmt.Println(answer)
		}
		return err
	}
}

// parse reads the flags of one command and checks its policy.
func parse(name string, c command, args []string) (options, error) {
	var o options
	f := flag.NewFlagSet(name, flag.ContinueOnError)
	f.StringVar(&o.root, "root", "", "isolated hello demo directory (not your home/config)")
	if c.flags != nil {
		c.flags(f, &o)
	}
	if err := f.Parse(args); err != nil {
		return o, err
	}
	if o.root == "" || f.NArg() != 0 {
		return o, fmt.Errorf("DOT_E_POLICY: explicit root required")
	}
	if c.check != nil {
		return o, c.check(o)
	}
	return o, nil
}

func run(args []string) error {
	if len(args) == 0 {
		return fmt.Errorf("usage: dot-core init|register|apply|status|plan-id|recover|retry-effects|rollback|archive|discard-abandoned --root NEW_DEMO_DIRECTORY [--plugin ABSOLUTE_BINARY] [--assurance audit|process] [--allow-audit-plugin|--require-process-sandbox] [--plan-id SHA256]")
	}
	c, known := commands[args[0]]
	if !known {
		return fmt.Errorf("DOT_E_PROTOCOL: unknown command %q", args[0])
	}
	o, err := parse(args[0], c, args[1:])
	if err != nil {
		return err
	}
	if args[0] == "init" {
		return transaction.Init(o.root)
	}
	e, err := transaction.Open(o.root)
	if err != nil {
		return err
	}
	defer e.Close()
	return c.run(e, o)
}

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
