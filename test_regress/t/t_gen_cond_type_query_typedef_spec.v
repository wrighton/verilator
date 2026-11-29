// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Type queries below another module, of types declared in the module of the instance, which
// what that instance overrides does not change, through two specializations of that module
// changing the type the other one queries

interface tbus #(
    parameter int W = 3
);
  typedef logic [W-1:0] bus_t;
endinterface

module query_leaf #(
    parameter int Q = 7,
    parameter int R = 9
) (
    tbus b
);
  typedef logic [Q-1:0] q0_t;
  typedef logic [R-1:0] r0_t;
  typedef q0_t q_t;
  typedef r0_t r_t;
  typedef b.bus_t side_t;
  q_t q_payload;
  r_t r_payload;
  side_t side;
endmodule

// The specializations in either order
module holder;
  tbus bb ();
`ifdef T_OTHER_FIRST
  query_leaf #(.Q(11)) zz (bb);
  query_leaf #(.R(13)) aa (bb);
`else
  query_leaf #(.R(13)) aa (bb);
  query_leaf #(.Q(11)) zz (bb);
`endif
endmodule

module t;
  holder h ();
  if ($bits(h.aa.q_payload) == 7 && $bits(h.aa.side) == 3) begin : gq
    localparam int OK = 1;
  end else begin : gq
    localparam int OK = 0;
  end
  if ($bits(h.zz.r_payload) == 9) begin : gr
    localparam int OK = 1;
  end else begin : gr
    localparam int OK = 0;
  end

  initial begin
    `checkd(gq.OK, 1);
    `checkd(gr.OK, 1);
    `checkd($bits(h.aa.r_payload), 13);
    `checkd($bits(h.zz.q_payload), 11);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
