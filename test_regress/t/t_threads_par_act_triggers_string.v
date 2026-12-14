// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input logic clk
);
  localparam int N = 8191;  // With clk, 128 64-bit trigger words
  int cyc = 0;
  logic [N-1:0] pins = '0;
`ifdef T_STRING_CONV
  // String values converted from packed variables
  logic [15:0] code = "xy";
  logic [15:0] upc = "ab";
  `define STR_TRIG (string'(code) == string'(upc))
`else
  // String variables read by integral expressions
  string s = "0";
  `define STR_TRIG (s.atoi() == 12)
`endif
  logic [N-1:0] q = '0;
  logic [N-1:0] exp_q = '0;

  // Sensitivity expressions that read strings
  genvar i;
  generate
    for (i = 0; i < N; ++i) begin : gen_q
      always_ff @(posedge (pins[i] && `STR_TRIG)) q[i] <= ~q[i];
    end
  endgenerate

  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) begin
`ifdef T_STRING_CONV
      code <= "ab";
`else
      s <= "12";
`endif
    end
    else if (cyc == 1) begin
      for (int k = 0; k < N; ++k) begin
        if ((k % 3) == 0) begin
          pins[k] <= 1'b1;
          exp_q[k] <= 1'b1;
        end
      end
    end
    else if (cyc == 3) begin
      `checkh(q, exp_q);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
