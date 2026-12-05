// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Sizes bounded only by their sum, which a solve may wrap, so it is done again keeping sizes
class Sizes;
  rand int q[$];
  rand int r[$];
  rand int w[$];
  constraint c {q.size() + r.size() + w.size() == 7;}
endclass

module t;
  initial begin
    // Test: the sizes are spread over their range, not each the least the others leave
    automatic Sizes s = new;
    automatic int randomize_result;
    automatic int triples[string];
    automatic int counts[0:7];
    automatic string key;
    repeat (100) begin
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
      `checkd(s.q.size() + s.r.size() + s.w.size(), 7);
      key = $sformatf("%0d/%0d/%0d", s.q.size(), s.r.size(), s.w.size());
      ++triples[key];
      ++counts[s.q.size()];
    end
    // Of the 36 triples, most seen; each size of q at least twice
    if (triples.num() < 20) begin
      $write("%%Error: %s:%0d: triples=%0d\n", `__FILE__, `__LINE__, triples.num());
      `stop;
    end
    foreach (counts[i]) begin
      if (counts[i] < 2) begin
        $write("%%Error: %s:%0d: counts[%0d]=%0d\n", `__FILE__, `__LINE__, i, counts[i]);
        `stop;
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
