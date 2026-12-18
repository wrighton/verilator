// DESCRIPTION: Verilator: Verilog Test module
//
// Labeled concurrent assertions whose action blocks declare a variable and read another
// instance's variables by hierarchical reference
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub;
  int x;
  function int f();
    return x + 1;
  endfunction
  task tk(output int o);
    o = x + 2;
  endtask
endmodule

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  bit fail1, fail2, fail3;
  string got1, got2;
  int got3;
  int got4;
  int got5, got6, got7;
  // Named as a block in an action block is by default
  int unnamedblk1 = 7;
  sub u1 ();
  sub u2 ();

  // The action block stays in the label block
  a1 :
  assert property (@(posedge clk) !fail1)
  else begin
    string s;
    s = $sformatf("u1=%0d", u1.x);
    got1 = s;
  end
  // Another label block with an action block of the same shape
  a2 :
  assert property (@(posedge clk) !fail2)
  else begin
    string s;
    s = $sformatf("u2=%0d", u2.x);
    got2 = s;
  end
  // A named action block, named as another block of the module
  a4 :
  assert property (@(posedge clk) !fail2)
  else begin : b1
    int v;
    v = u2.x + 76;
    got7 = v;
  end
  initial begin : b1
    int v;
    v = 41;
  end
  // An action block calling a function and a task of another instance
  a5 :
  assert property (@(posedge clk) !fail1)
  else begin
    int n;
    n = u1.f();
    got5 = n;
    u2.tk(got6);
  end
  // The action block is moved out of the label block
  a3 :
  assert property (@(posedge clk) fail3 |-> ##1 !fail3)
  else begin
    int n;
    n = u1.x + u2.x;
    got3 = n;
  end

  initial begin
    u1.x = 11;
    u2.x = 22;
    #12;
    fail1 = 1;
    #10;
    fail1 = 0;
    fail2 = 1;
    #10;
    fail2 = 0;
    fail3 = 1;
    #20;
    fail3 = 0;
    #10;
    `checks(got1, "u1=11");
    `checks(got2, "u2=22");
    `checkd(got3, 33);
    `checkd(got7, 98);
    got4 = b1.v;
    `checkd(got4, 41);
    `checkd(got5, 12);
    `checkd(got6, 24);
    `checkd(unnamedblk1, 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
