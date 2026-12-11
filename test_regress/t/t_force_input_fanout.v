// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// The checks of forced input ports take time linear in the size of the design: a net forced
// through one port that thousands of instances of distinct modules read; thousands of ports forced
// to constants on one variable that distinct modules of two instances each read with another; and
// a port forced at thousands of places, with a net joined with a forced port only after constant
// folding
module forced (
    input wire p
);
  initial begin
    #1 force p = 1'b1;
    #1 release p;
  end
endmodule

module monitor #(
    parameter int ID = 0
) (
    input wire p
);
  wire [31:0] observed = 32'(p) ^ 32'(ID);
endmodule

module forced_const #(
    parameter int ID = 0
) (
    input wire p
);
  initial begin
    #(ID + 10) force p = 1'b1;
    #1 release p;
  end
endmodule

// verilator lint_off MULTIDRIVEN
interface sites_src_if (
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] d = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
endinterface
// verilator lint_on MULTIDRIVEN

module sites #(
    parameter int N = 1
) (
    input wire [6:0] p,
    input bit clk
);
  sites_src_if s (clk);
  initial #1 s.cb.sample <= 7'h2a;
  for (genvar i = 0; i < N; i++) begin : g
    initial begin
      #(i + 2) force p = s.d;
      #0.2 release p;
    end
  end
endmodule

module folded (
    input wire [6:0] p
);
  initial begin
    #2 force p = 7'h11;
    #1 release p;
  end
endmodule

module t #(
    parameter int N = 8192
);
  bit raw;
  wire a = raw;
  forced f (a);
  for (genvar i = 0; i < N; i++) begin : g
    monitor #(.ID(i)) m (.p(a));
  end
  bit raw_hub, raw_other;
  bit hub;
  assign hub = raw_hub;
  wire other = raw_other;
  for (genvar i = 0; i < N; i++) begin : gh
    forced_const #(.ID(i)) f (hub);
    monitor #(.ID(N + i)) m_hub (hub), m_other (other);
  end
  bit clk;
  logic [6:0] raw_s = 7'h53, raw_u = 7'h56;
  wire [6:0] sbus = raw_s, ubus = raw_u;
  sites #(.N(2 * N)) ms (
      sbus,
      clk
  );
  folded mf (ubus << 0);
endmodule
