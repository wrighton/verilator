// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Input net ports of two instances of an interface bound into a module, sharing the net they
// are connected to, of which only one instance's is written, by a continuous assignment in
// another module: the other's gives the net its own value

// The ports' connections still warn as driven twice and as a loop, though both are the shared
// net's, whose own warnings are off
/* verilator lint_off MULTIDRIVEN */
/* verilator lint_off UNOPTFLAT */
interface ifc (
    input logic [3:0] vld
);
endinterface
/* verilator lint_on UNOPTFLAT */
/* verilator lint_on MULTIDRIVEN */

module dut (
    input logic [3:0] req,
    output logic [3:0] resp
);
  assign resp = req;
endmodule

interface harness_a;
  ifc i (.vld(dut.req));
endinterface

interface harness_b;
  ifc i (.vld(dut.req));
endinterface

bind dut harness_a ha ();
bind dut harness_b hb ();

module t;
  dut d (
      .req(),
      .resp()
  );
  logic [3:0] src;
  assign d.ha.i.vld = src;

  initial begin
    src = 4'b1010;
    #1;
    `checkh({d.req, d.resp, d.ha.i.vld, d.hb.i.vld}, {4{4'b1010}});
    src = 4'b0110;
    #1;
    `checkh({d.req, d.resp, d.ha.i.vld, d.hb.i.vld}, {4{4'b0110}});
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
