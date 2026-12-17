// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Forces of an input port to a net a clocking block drives that stay separate: the force source
// of a port clocked by a process waiting on an event a task triggers through its argument, with a
// constant forced peer on the net of the clock; and a port forced to its source at one source
// location, then through a shift by zero at the same location
interface te_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module te_a (
    input wire [6:0] p
);
  initial begin
    #2 force p = t.s.d;
    #4 release p;
  end
endmodule

module te_b (
    input wire [6:0] p,
    input wire [6:0] sense,
    input bit go
);
  always @(sense or go) begin
    if (go && sense == 7'h12) force p = 7'h11;
    else release p;
  end
endmodule

module t;
  logic [6:0] raw_w = 7'h34, raw_a = 7'h12;
  wire [6:0] w = raw_w, na = raw_a;
  bit clkv, wclk;
  always @(w) wclk = w[0];
  event a;
  task automatic fire(input event e);
    ->e;
  endtask
  always @(posedge wclk) fire(a);
  always @(a) begin
    clkv = 1;
    #0.1 clkv = 0;
  end
  te_src_if s (clkv);
  bit go;
  te_a fa (na);
  te_b fb (
      w,
      na,
      go
  );
  initial begin
    #0.5 s.cb.sample <= 7'h2b;
    #0.5 go = 1;
    #2 go = 0;
    #0.2 s.cb.sample <= 7'h2a;
    #0.8 go = 1;
  end

  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h53;
  wire [6:0] bus = raw;
  ss_f f (
      clk,
      bus
  );

  initial begin
    #2.5;
    `checkh(w, 7'h11);
    `checkh(na, 7'h12);
    #0.5;
    `checkh(bus, 7'h53);
    `checkh(f.p, 7'h2a);
    #2;
    `checkh(na, 7'h12);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

// verilator lint_off MULTIDRIVEN
interface ss_src_if (
    input bit clk
);
  wire [6:0] d;
  assign d = 'z;
  clocking cb @(posedge clk);
    output d;
  endclocking
endinterface
// verilator lint_on MULTIDRIVEN

// Two force statements at one source location, as a macro may expand them
module ss_f (
    input bit clk,
    input wire [6:0] p
);
  ss_src_if s (clk);
  initial begin
    #1 s.cb.d <= 7'h2a;
    #1.2;
`line 99 "macro_expansion.svh" 0
    force p = s.d;
    #0.2 release p;
    #0.2;
`line 99 "macro_expansion.svh" 0
    force p = s.d << 0;
    #2 release p;
  end
endmodule
