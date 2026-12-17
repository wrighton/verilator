// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkv(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// Input ports forced to a tristate net a clocking block drives, under wrappers, on a request path
// that a FIFO controller with public internal registers and a register core with every variable
// public also read; one chain's outer wrapper connects to a testbench variable, the other's to a
// plain net. The forced ports still collapse with the wrapper ports above them. Values only: a
// wrapper port kept separate as it connects to a variable has no enable from its connection.
interface bench_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface

module bench_leaf (
    input wire [6:0] p,
    input bit clk
);
  bench_src_if s (clk);
  initial begin
    #1 s.cb.sample <= 7'h2a;
    #1 force p = s.d;
    #2 release p;
  end
endmodule

module bench_fifo_ctrl (
    input wire [6:0] din,
    input bit clk
);
  logic [3:0] wptr  /*verilator public_flat_rw*/;
  logic [3:0] rptr  /*verilator public_flat_rw*/;
  logic [6:0] last;
  always @(posedge clk) begin
    wptr <= wptr + 1;
    rptr <= wptr;
    last <= din;
  end
endmodule

module bench_csr_core (
    input wire [6:0] d  /*verilator public_flat_rw*/,
    input bit clk  /*verilator public_flat_rw*/
);
  logic [6:0] r  /*verilator public_flat_rw*/;
  always @(posedge clk) r <= d;
endmodule

module bench_mid (
    input wire [6:0] p,
    input bit clk
);
  bench_leaf l (
      p,
      clk
  );
  bench_fifo_ctrl f (
      p,
      clk
  );
  bench_csr_core c (
      p,
      clk
  );
endmodule

module bench_wrap (
    input wire [6:0] p,
    input bit clk
);
  bench_mid m (
      p,
      clk
  );
endmodule

module bench_leaf2 (
    input wire [6:0] p,
    input bit clk
);
  bench_src_if s (clk);
  initial begin
    #1 s.cb.sample <= 7'h1d;
    #1 force p = s.d;
    #2 release p;
  end
endmodule

module bench_mid2 (
    input wire [6:0] p,
    input bit clk
);
  bench_leaf2 l (
      p,
      clk
  );
endmodule

module bench_wrap2 (
    input wire [6:0] p,
    input bit clk
);
  bench_mid2 m (
      p,
      clk
  );
endmodule

module t;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] a = 7'h53, raw2 = 7'h35;
  wire [6:0] b = raw2;
  bench_wrap w (
      a,
      clk
  );
  bench_wrap2 w2 (
      b,
      clk
  );
  initial begin
    #1.5;
    `checkv(w.m.l.p, 7'h53);
    `checkv(b, 7'h35);
    #1;
    `checkv(w.m.l.p, 7'h2a);
    `checkv(w.m.p, 7'h2a);
    `checkv(w.p, 7'h2a);
    `checkv(a, 7'h53);
    `checkv(w2.m.l.p, 7'h1d);
    `checkv(w2.p, 7'h1d);
    `checkv(b, 7'h1d);
    #2;
    `checkv(w.p, 7'h53);
    `checkv(b, 7'h35);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
