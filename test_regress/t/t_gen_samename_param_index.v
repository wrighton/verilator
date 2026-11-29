// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A parameter of the elaborated one of same-named generate alternatives (IEEE 1800-2023 27.5)
// as the constant index of an instance array in a hierarchical name (IEEE 1800-2023 23.6)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module leaf;
  int val;
endmodule

module sel #(
    parameter bit C = 1
);
  leaf tgt[1:0] ();
  if (C) begin : cfg
    localparam int SELECTED = 1;
  end
  else begin : cfg
    localparam int SELECTED = 0;
  end
  int got;
  initial begin
    tgt[0].val = 10;
    tgt[1].val = 11;
    #1;
    got = tgt[int'(cfg.SELECTED)].val;
  end
  // Found upwards from the referencing scope, so this block's own 'cfg' (IEEE 1800-2023 23.8)
  if (1) begin : outer
    if (C) begin : cfg
      localparam int SELECTED = 0;
    end
    else begin : cfg
      localparam int SELECTED = 1;
    end
    leaf tgt[1:0] ();
    int got;
    initial begin
      tgt[0].val = 20;
      tgt[1].val = 21;
      #1;
      got = tgt[int'(cfg.SELECTED)].val;
    end
  end
endmodule

// In a generate condition, the blocks built before it
module cond_sel #(
    parameter bit C = 1
);
  sub #(.W(8)) tgt[1:0] ();
  if (C) begin : cfg
    localparam int SELECTED = 1;
  end
  else begin : cfg
    localparam int SELECTED = 0;
  end
  if ($bits(tgt[cfg.SELECTED].x) == 8) begin : g
    localparam int OK = 1;
  end
  else begin : g
    localparam int OK = 0;
  end
  int ok = g.OK;
endmodule

module sub #(
    parameter int W = 8
);
  logic [W-1:0] x;
endmodule

module t;
  sel #(.C(1)) s1 ();
  sel #(.C(0)) s0 ();
  cond_sel #(.C(1)) c1 ();
  cond_sel #(.C(0)) c0 ();
  initial begin
    #2;
    `checkd(s1.got, 11);
    `checkd(s0.got, 10);
    `checkd(s1.outer.got, 20);
    `checkd(s0.outer.got, 21);
    `checkd(c1.ok, 1);
    `checkd(c0.ok, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
