// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An automatic two-state variable wider than 64 bits is cleared in every word on each entry to
// its block

module t;
  typedef struct packed {
    bit a;
    bit [63:0] b;
  } s65_t;
  typedef union packed {
    bit [128:0] a;
    struct packed {
      bit x;
      bit [127:0] y;
    } b;
  } u129_t;

  initial begin
    // Timed, so the loop runs at run time, each iteration entering the block anew
    for (int i = 0; i < 3; ++i) begin
      automatic s65_t s;
      automatic u129_t u;
      `checkh(s, 65'h0);
      `checkh(u, 129'h0);
      s = {1'b1, 64'hdead_beef_1234_5678} ^ 65'(i);
      u = {1'b1, 128'h9abc_def0_0fed_cba9_dead_beef_1234_5678} ^ 129'(i);
      #1;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
