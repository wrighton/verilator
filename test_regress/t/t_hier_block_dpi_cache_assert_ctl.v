// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Hierarchical blocks whose outputs an immediate assertion decides, by a jump out of a block or
// by an action that calls a function or a task, give the outputs of the same blocks instantiated
// directly while the model using them turns assertions off and on, also in evaluations where no
// input changed

// verilog_format: off
`define JUMP_BODY \
  always_comb begin : lp \
    y = x; \
    assert (x[1]) else disable lp; \
    y = s; \
  end
`define CALL_BODY \
  logic [7:0] w; \
  function automatic void passed(ref logic [7:0] r); \
    /*verilator no_inline_task*/ \
    r = r ^ 8'h0f; \
  endfunction \
  function automatic void failed(ref logic [7:0] r); \
    /*verilator no_inline_task*/ \
    r = 8'd0; \
  endfunction \
  always_comb begin \
    w = x + s; \
    assert (x[0]) passed(w); \
    else failed(w); \
  end \
  assign y = w;
// verilog_format: on

module jump_h (
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  /*verilator hier_block*/
  `JUMP_BODY
endmodule

module jump_r (
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  `JUMP_BODY
endmodule

module call_h (
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  /*verilator hier_block*/
  `CALL_BODY
endmodule

module call_r (
    input [7:0] x,
    input [7:0] s,
    output logic [7:0] y
);
  `CALL_BODY
endmodule

module t (
    input clk,
    input [7:0] x,
    input [7:0] s,
    output logic [1:0] bad
);
  always @(posedge clk)
    if (s[0]) $assertoff;
    else $asserton;
  wire [7:0] jh, jr, ch, cr;
  jump_h ujh (
      .x,
      .s,
      .y(jh)
  );
  jump_r ujr (
      .x,
      .s,
      .y(jr)
  );
  call_h uch (
      .x,
      .s,
      .y(ch)
  );
  call_r ucr (
      .x,
      .s,
      .y(cr)
  );
  assign bad = {ch !== cr, jh !== jr};
endmodule
