// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Hierarchical blocks whose combinational logic reads what changes without their inputs
// changing, the member of a class object or the state of an event, give the outputs of the same
// blocks instantiated directly, also in evaluations where no input changed

class Acc;
  logic [7:0] m = 0;
  function void add(input logic [7:0] a);
    m = m + a;
  endfunction
endclass

// verilog_format: off
`define MEMBER_BODY \
  Acc o = new; \
  function automatic logic [7:0] rd(input Acc h); \
    return h.m; \
  endfunction \
  always @(posedge clk) o.add(x); \
  always_comb y = rd(o) + s;
`define EVENT_BODY \
  event e; \
  always @(posedge clk) -> e; \
  always_comb y = e.triggered ? x : s;
// verilog_format: on

module member_h (
    input clk,
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  /*verilator hier_block*/
  `MEMBER_BODY
endmodule

module member_r (
    input clk,
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  `MEMBER_BODY
endmodule

module event_h (
    input clk,
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  /*verilator hier_block*/
  `EVENT_BODY
endmodule

module event_r (
    input clk,
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  `EVENT_BODY
endmodule

module t (
    input clk,
    input [7:0] x,
    input [7:0] s,
    output logic [1:0] bad
);
  wire [7:0] mh, mr, eh, er;
  member_h umh (
      .clk,
      .x,
      .s,
      .y(mh)
  );
  member_r umr (
      .clk,
      .x,
      .s,
      .y(mr)
  );
  event_h ueh (
      .clk,
      .x,
      .s,
      .y(eh)
  );
  event_r uer (
      .clk,
      .x,
      .s,
      .y(er)
  );
  assign bad = {mh !== mr, eh !== er};
endmodule
