// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// $finish while updates of nonblocking assignments with intra-assignment delays are pending, in
// the evaluation that is also due to resume the delayed processes: the updates are dropped, and
// their closures released to their pools. Without #0 anywhere, as the scheduler supporting it
// does not resume delayed processes once $finish was called.

class Cls;
  int v = 0;
endclass

module t;
  int q = 0;
  string s = "";
  Cls c = new;
  int forked = 0;
  event e;

  initial begin
    @e;
    $write("*-* All Finished *-*\n");
    $finish;
  end
  initial begin
    q <= #5 1;
    s <= #10 "late";
    c.v <= #15 3;
    // Due to resume in the same evaluation as the process calling $finish
    fork
      forked = 1;
    join_none
    ->e;
  end

  final begin
    `checkd(q, 0);
    `checks(s, "");
    `checkd(c.v, 0);
    `checkd(forked, 0);
`ifdef VERILATOR
    // Their closures released
    `checkd($c32("VlClosurePoolsForTest::live()"), 0);
`endif
  end
endmodule
