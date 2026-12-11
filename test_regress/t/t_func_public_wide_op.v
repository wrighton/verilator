// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Wide arguments of a public task, which are C arrays, as operands of wide operations

module t;
  // verilator lint_off UNOPTPUBLIC
  task automatic public_ops(input bit [128:0] v, input int s, output bit [128:0] o, output int n,
                            output bit gt);
    /*verilator public*/
    o = v << s;
    n = $countones(v);
    gt = v > {1'b0, 64'h1, 64'h1};
  endtask
  // verilator lint_on UNOPTPUBLIC

  initial begin
    int k;
    bit [128:0] v;
    bit [128:0] o;
    int n;
    bit gt;
    k = int'($test$plusargs("NO_SUCH_PLUSARG"));
    for (int i = 0; i < 4; ++i) begin
      v = {$urandom, $urandom, $urandom, $urandom, 1'(i)};
      public_ops(v, k + 3 + i, o, n, gt);
      `checkh(o, v << (3 + i));
      `checkh(n, $countones(v));
      `checkh(gt, v > {1'b0, 64'h1, 64'h1});
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
