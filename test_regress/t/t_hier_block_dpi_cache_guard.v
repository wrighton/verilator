// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Hierarchical blocks whose output reads what a method or a task writes at the clock, a static
// member of a class, a member of an object, a variable written by a method or by a recursive
// task, give the outputs of the same blocks instantiated directly when the model using them
// evaluates them again with the same inputs

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);

// verilog_format: off
`define GUARD_BODY(value) \
  class Acc; \
    static logic [6:0] sm = 0; \
    logic [6:0] m = 0; \
    static function void sadd(input logic [6:0] v); \
      sm = sm + v; \
    endfunction \
    function void add(input logic [6:0] v); \
      m = m + v; \
    endfunction \
  endclass \
  logic [6:0] n = 0; \
  logic [6:0] r = 0; \
  class Bump; \
    function void w(); \
      n = n + 7'd1; \
    endfunction \
  endclass \
  Bump b = new; \
  Acc o = new; \
  task automatic rec(input int depth); \
    if (depth > 0) rec(depth - 1); \
    else r = r + 7'd3; \
  endtask \
  always @(posedge clk) begin \
    Acc::sadd(7'd1); \
    o.add(7'd2); \
    b.w(); \
    rec(2); \
  end \
  assign y = value ^ s;
// verilog_format: on

module sm_h (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  /*verilator hier_block*/
  `GUARD_BODY(Acc::sm)
endmodule

module sm_r (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  `GUARD_BODY(Acc::sm)
endmodule

module om_h (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  /*verilator hier_block*/
  `GUARD_BODY(o.m)
endmodule

module om_r (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  `GUARD_BODY(o.m)
endmodule

module n_h (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  /*verilator hier_block*/
  `GUARD_BODY(n)
endmodule

module n_r (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  `GUARD_BODY(n)
endmodule

module r_h (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  /*verilator hier_block*/
  `GUARD_BODY(r)
endmodule

module r_r (
    input clk,
    input [6:0] s,
    output [6:0] y
);
  `GUARD_BODY(r)
endmodule

module t;
  logic clk = 0;
  logic clk2 = 0;
  logic [6:0] s = 7'h15;
  logic [6:0] i = 0;
  // The pins are expressions, so the model using the blocks calls their combinational update at
  // the other clock too, with the same inputs
  wire [6:0] p = i > 7'd100 ? ~s : s;
  wire [6:0] sm_hy, sm_ry;
  sm_h usmh (
      .clk,
      .s(p),
      .y(sm_hy)
  );
  sm_r usmr (
      .clk,
      .s(p),
      .y(sm_ry)
  );
  wire [6:0] om_hy, om_ry;
  om_h uomh (
      .clk,
      .s(p),
      .y(om_hy)
  );
  om_r uomr (
      .clk,
      .s(p),
      .y(om_ry)
  );
  wire [6:0] n_hy, n_ry;
  n_h unh (
      .clk,
      .s(p),
      .y(n_hy)
  );
  n_r unr (
      .clk,
      .s(p),
      .y(n_ry)
  );
  wire [6:0] r_hy, r_ry;
  r_h urh (
      .clk,
      .s(p),
      .y(r_hy)
  );
  r_r urr (
      .clk,
      .s(p),
      .y(r_ry)
  );
  // Written at the clock with its own value, so the model using the blocks calls their
  // combinational update after the clock update, with the same inputs
  always @(posedge clk) s <= s;
  always @(posedge clk2) i <= i + 7'd1;
  initial begin
    repeat (12) begin
      #1 clk = 1;
      #1 `checkh({sm_hy, om_hy, n_hy, r_hy}, {sm_ry, om_ry, n_ry, r_ry});
      clk = 0;
      #1 clk2 = 1;
      #1 `checkh({sm_hy, om_hy, n_hy, r_hy}, {sm_ry, om_ry, n_ry, r_ry});
      clk2 = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
