// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// std::randomize() with infeasible size constraints reports each constraint item of the
// unsatisfiable set once, after its last try of sizes, two on one line twice

module t;
  initial begin
    bit [3:0] q[$];
    bit [3:0] y;
    int randomize_result;

    // Elements no size allows
    q = '{1, 2};
    randomize_result = std::randomize(q) with {
      q.size() inside {[1:4]};
      foreach (q[i]) q[i] > 4'd5 && q[i] < 4'd3;
    };
    `checkd(randomize_result, 0);
    `checkd(q.size(), 2);

    // A size the unique elements do not allow
    randomize_result = std::randomize(q) with {
      q.size() inside {[1:20]};
      foreach (q[i]) q[i] < 4'd2;
      unique {q};
      q.size() > 2;
    };
    `checkd(randomize_result, 0);
    `checkd(q.size(), 2);

    // A size over the limit of +verilator+rand+array+max, named as the argument
    randomize_result = std::randomize(q) with {q.size() == 32'h0200_0000;};
    `checkd(randomize_result, 0);
    `checkd(q.size(), 2);

    // Two constraint items on one line
    randomize_result = std::randomize(q, y) with { q.size() == 1; y > 4'd10; y < 4'd5; };
    `checkd(randomize_result, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
