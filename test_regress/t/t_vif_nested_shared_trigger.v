// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A member of a nested interface instance, written by functions called through virtual
// interfaces of several types, has one value-change trigger

interface inner_if;
  int t;
  function automatic void set(int v);
    t = v;
  endfunction
endinterface

interface outa_if;
  inner_if u ();
  function automatic void wr(int v);
    u.t = v;
  endfunction
endinterface

interface outb_if;
  inner_if u ();
  function automatic void wr(int v);
    u.set(v + 100);
  endfunction
endinterface

interface outc_if;
  inner_if u ();
  function automatic void wr(int v);
    u.t = v + 200;
  endfunction
endinterface

class WriterA;
  virtual outa_if vi;
  function new(virtual outa_if v);
    vi = v;
  endfunction
  task run(int v);
    vi.wr(v);
  endtask
endclass

class WriterB;
  virtual outb_if vi;
  function new(virtual outb_if v);
    vi = v;
  endfunction
  task run(int v);
    vi.wr(v);
  endtask
endclass

class WriterC;
  virtual outc_if vi;
  function new(virtual outc_if v);
    vi = v;
  endfunction
  task run(int v);
    vi.wr(v);
  endtask
endclass

class WriterInner;
  virtual inner_if vi;
  function new(virtual inner_if v);
    vi = v;
  endfunction
  task run(int v);
    vi.set(v);
  endtask
endclass

module t;
  outa_if a1 ();
  outa_if a2 ();
  outb_if b1 ();
  outc_if c1 ();

  int a1_seen, a2_seen, b1_seen, c1_seen;
  int a1_changes, b1_changes;
  always @(a1.u.t) begin
    a1_seen = a1.u.t;
    ++a1_changes;
  end
  always @(a2.u.t) a2_seen = a2.u.t;
  always @(b1.u.t) begin
    b1_seen = b1.u.t;
    ++b1_changes;
  end
  always @(c1.u.t) c1_seen = c1.u.t;

  initial begin
    automatic WriterA wa1 = new(a1);
    automatic WriterA wa2 = new(a2);
    automatic WriterB wb1 = new(b1);
    automatic WriterC wc1 = new(c1);
    automatic WriterInner wi_a1 = new(a1.u);
    automatic WriterInner wi_b1 = new(b1.u);
    #1;
    wa1.run(1);
    wa2.run(2);
    wb1.run(3);
    wc1.run(4);
    #1;
    `checkd(a1_seen, 1);
    `checkd(a2_seen, 2);
    `checkd(b1_seen, 103);
    `checkd(c1_seen, 204);
    wi_a1.run(11);
    wi_b1.run(13);
    #1;
    `checkd(a1_seen, 11);
    `checkd(b1_seen, 13);
    `checkd(a1_changes, 2);
    `checkd(b1_changes, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
