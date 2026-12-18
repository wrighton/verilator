// DESCRIPTION: Verilator: Verilog Test module
//
// Hierarchical references in the action blocks of labeled concurrent assertions, beside blocks
// of the names of the action blocks before and after the assertions, and in action blocks
// calling tasks, referring to their own blocks
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub #(
    parameter int X = 7
);
  int x = X;
  function int f();
    return x;
  endfunction
  task tk(output int o);
    o = x;
  endtask
endmodule

module t;
  localparam realtime PERIOD = 10ns;
  bit clk = 0;
  always #(PERIOD / 2) clk = ~clk;
  bit fire = 1;
  sub u1 ();
  int got1, got2, got3, got4, got5, got6, got7, got8, got9, got10;
  int got11, got12, got13, got14, got15;
  // Blocks of the names of action blocks, before the assertions
  if (1) begin : B
    sub #(99) u1 ();
  end
  initial begin : B2
    int d;
    d = 50;
  end
  a1 :
  assert property (@(posedge clk) 0)
  else begin : B
    begin : x
      int e;
      e = u1.x;
      got1 = e;
    end
  end
  a2 :
  assert property (@(posedge clk) 0)
  else begin : B
    int n;
    n = u1.f();
    got2 = n;
    u1.tk(got3);
  end
  a3 :
  assert property (@(posedge clk) 0)
  else begin : B2
    int d;
    d = 8;
    got4 = B2.d;
  end
  // The same, the blocks after the assertions
  a4 :
  assert property (@(posedge clk) 0)
  else begin : C
    begin : x
      int e;
      e = u1.x;
      got5 = e;
    end
  end
  if (1) begin : C
    sub #(98) u1 ();
  end
  // An action block calling a task, referring to its own blocks
  a5 :
  assert property (@(posedge clk) 0)
  else begin : D
    int d;
    int o;
    d = 8;
    u1.tk(o);
    got6 = D.d + o;
    begin : O
      int s;
      s = 3;
      got7 = O.s;
    end
  end
  // An action block calling a task, with a block of only automatic variables referring to it
  a9 :
  assert property (@(posedge clk) 0)
  else begin : AB
    automatic int k;
    u1.tk(k);
    begin : IB
      automatic int z;
      z = k + 74;
      got14 = IB.z;
      got15 = AB.k;
    end
  end
  // In a generate block, a property the passes move out, and references to the action block
  // by itself and by the label
  if (1) begin : g
    sub u1 ();
    initial u1.x = 41;
    a6 :
    assert property (@(posedge clk) fire |-> ##1 !fire)
    else begin
      int n;
      n = u1.x;
      got8 = n;
    end
    // A named action block the passes move out, by itself, by the label and by the full path
    a8 :
    assert property (@(posedge clk) fire |-> ##1 !fire)
    else begin : NB
      int n;
      n = 40;
      got11 = NB.n;
      got12 = a8.NB.n;
      got13 = g.a8.NB.n;
    end
    a7 :
    assert property (@(posedge clk) 0)
    else begin : E
      int d;
      d = 9;
      got9 = E.d;
      got10 = a7.E.d;
    end
  end
  initial begin
    #(PERIOD * 4);
    `checkd(got1, 7);
    `checkd(got2, 7);
    `checkd(got3, 7);
    `checkd(got4, 8);
    `checkd(got5, 7);
    `checkd(got6, 15);
    `checkd(got7, 3);
    `checkd(got8, 41);
    `checkd(got9, 9);
    `checkd(got10, 9);
    `checkd(got11, 40);
    `checkd(got12, 40);
    `checkd(got13, 40);
    `checkd(got14, 81);
    `checkd(got15, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
