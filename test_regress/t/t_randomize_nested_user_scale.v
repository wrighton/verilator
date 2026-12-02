// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Calls by user code nested DEPTH deep, the innermost randomizing a leaf CALLS times: each call
// finds the stamps a returned call left on the leaf, within the range of the stamps of the calls
// in progress, so searches them; by halves, each in steps logarithmic in DEPTH

class Leaf;
  rand bit [6:0] v;
  int pre;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class Node;
  rand Leaf unused;
  Node next;
  Leaf leaf;
  int calls;
  int ok;
  function void pre_randomize();
    if (next != null) ok += next.randomize();
    else repeat (calls) ok += leaf.randomize();
  endfunction
endclass

module t;
  localparam int DEPTH = 1024;
  localparam int CALLS = 1000;
  // Searches per call of the leaf: of its pre, rand and post stamps
  localparam int SEARCHES = 3;
  // Steps of a search of the stamps of the calls in progress, at most
  localparam longint unsigned STEPS = 64'($clog2(DEPTH + 2) + 1);

  initial begin
    automatic Node chain[DEPTH];
    automatic Leaf leaf = new;
    longint unsigned steps;
    int res;
    foreach (chain[i]) chain[i] = new;
    for (int i = 1; i < DEPTH; ++i) chain[i-1].next = chain[i];
    chain[DEPTH-1].leaf = leaf;
    chain[DEPTH-1].calls = CALLS;
`ifdef VERILATOR
    steps = $c64("VlRandomizeCall::joinSteps()");
`endif
    res = chain[0].randomize();
`ifdef VERILATOR
    steps = $c64("VlRandomizeCall::joinSteps()") - steps;
`endif
    `checkd(res, 1);
    `checkd(chain[DEPTH-1].ok, CALLS);
    `checkd(leaf.pre, CALLS);
    `checkd(leaf.post, CALLS);
`ifdef VERILATOR
    `checkd(steps > 0, 1'b1);
    `checkd(steps <= CALLS * SEARCHES * STEPS, 1'b1);
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
