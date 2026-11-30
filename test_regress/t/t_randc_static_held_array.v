// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Each element of a static randc array takes one value of its cycle in a randomize() call,
// however many objects of its class the call randomizes (IEEE 1800-2023 18.4.2)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// No constraints: the variables are randomized without the solver
class S;
  randc static bit [2:0] sa[2];
  randc static bit [2:0] da[];
  randc static bit [2:0] c;
  rand bit [3:0] v;
endclass

class H1;
  rand S e[1];
  function new();
    foreach (e[i]) e[i] = new;
  endfunction
endclass

class H2;
  rand S e[2];
  function new();
    foreach (e[i]) e[i] = new;
  endfunction
endclass

class H3;
  rand S e[3];
  function new();
    foreach (e[i]) e[i] = new;
  endfunction
endclass

module t;
  // Values each cycled element took in the current window of 8 calls
  bit [7:0] seen[4];
  int calls;

  // Record this call's values; each window of 8 calls is a permutation of every element
  task automatic record();
    bit [2:0] vals[4];
    vals[0] = S::sa[0];
    vals[1] = S::sa[1];
    vals[2] = S::da[1];
    vals[3] = S::c;
    if (calls % 8 == 0) foreach (seen[i]) seen[i] = '0;
    foreach (vals[i]) begin
      `checkd(seen[i][vals[i]], 1'b0);
      seen[i][vals[i]] = 1'b1;
    end
    ++calls;
  endtask

  initial begin
    automatic H1 h1 = new;
    automatic H2 h2 = new;
    automatic H3 h3 = new;
    automatic S s = new;
    automatic int randomize_result;
    S::da = new[2];
    calls = 0;
    // One object randomized directly, then 1, 2 and 3 held objects, each for two cycles
    repeat (16) begin
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      record();
    end
    repeat (16) begin
      randomize_result = h1.randomize();
      `checkd(randomize_result, 1);
      record();
    end
    repeat (16) begin
      randomize_result = h2.randomize();
      `checkd(randomize_result, 1);
      record();
    end
    repeat (16) begin
      randomize_result = h3.randomize();
      `checkd(randomize_result, 1);
      record();
    end
    // Held objects alternating with direct calls still share each element's cycle
    repeat (16) begin
      randomize_result = (calls % 2 != 0) ? h3.randomize() : s.randomize();
      `checkd(randomize_result, 1);
      record();
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
