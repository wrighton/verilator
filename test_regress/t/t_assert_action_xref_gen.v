// DESCRIPTION: Verilator: Verilog Test module
//
// Hierarchical references in the action blocks of concurrent assertions in a generate block,
// to an instance in that block, with a same-named instance in a sibling block, where the
// assertion passes move the action out of its blocks
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub;
  int x = 41;
  task chk(int v, int e, output bit ok);
    ok = v == e;
  endtask
  function void vchk(int v, output int got);
    got = v;
  endfunction
endmodule

module t;
  localparam realtime PERIOD = 10ns;
  bit clk = 0;
  always #(PERIOD / 2) clk = ~clk;
  bit ok1;
  int got2, got3, got4;
  if (1) begin : g1
    sub u ();
    // A labeled action calling a task of the instance
    a1 :
    assert property (@(posedge clk) 0)
    else begin
      u.chk(u.x, 41, ok1);
    end
    // A labeled action declaring a variable, calling a void function and forking
    a2 :
    assert property (@(posedge clk) 0)
    else begin
      int k;
      k = u.x;
      u.vchk(k, got2);
      fork
        got3 = u.x;
      join_none
    end
    // An assertion the passes move into a block of their own
    assert property (@(posedge clk) 1 |-> s_eventually 1)
    else got4 = u.x;
  end
  if (1) begin : g2
    sub u ();
    initial u.x = 7;
  end
  initial begin
    #(PERIOD * 3);
    `checkd(ok1, 1'b1);
    `checkd(got2, 41);
    `checkd(got3, 41);
    `checkd(got4, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
