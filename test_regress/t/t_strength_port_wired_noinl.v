// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  // verilator lint_off MULTIDRIVEN
  wand d;
  // verilator lint_on MULTIDRIVEN
endinterface
module drv_weak0_pull1 (
    output wire o,
    input logic v
);
  assign (weak0, pull1) o = v;
endmodule
module drv_pull (
    output wire o,
    input logic v
);
  assign (pull0, pull1) o = v;
endmodule
module wrp_a (
    ifc i,
    input logic v
);
  drv_weak0_pull1 u (
      i.d,
      v
  );
endmodule
module wrp_b (
    ifc i,
    input logic v
);
  drv_pull u (
      i.d,
      v
  );
endmodule

module t;
  // Test: a wand net driven through references by outputs of instances with strengths, which
  // the net resolves by its function
  ifc u ();
  logic va = 1'b1;
  logic vb = 1'b0;
  wrp_a a (
      u,
      va
  );
  wrp_b b (
      u,
      vb
  );
  initial begin
    #1;
    `checkh(u.d, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
