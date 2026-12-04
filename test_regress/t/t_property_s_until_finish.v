// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The tick of a $finish decides the attempts of s_until and s_until_with waiting for it, by the
// values sampled there, also where the simulation ends before they check (IEEE 1800-2023
// 16.12.12, F.5.3)

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;

  // The attempts started on the ticks at 5 and 15 pass on the tick at 25
  assert property (@(posedge clk) h s_until b) $display("[%0t] s_until passed", $time);
  else $display("[%0t] s_until failed", $time);
  assert property (@(posedge clk) h s_until_with b) $display("[%0t] s_until_with passed", $time);
  else $display("[%0t] s_until_with failed", $time);

  // Those of a right operand that has not held fail there
  bit c = 0;
  assert property (@(posedge clk) h s_until c) $display("[%0t] s_until of c passed", $time);
  else $display("[%0t] s_until of c failed", $time);

  // A 'not' of one passes where it fails, and fails where it passes (IEEE 1800-2023 16.12.3)
  assert property (@(posedge clk) not (h s_until c))
    $display("[%0t] not s_until of c passed", $time);
  else $display("[%0t] not s_until of c failed", $time);
  assert property (@(posedge clk) not (h s_until b)) $display("[%0t] not s_until passed", $time);
  else $display("[%0t] not s_until failed", $time);
  // Also on the ticks before, where a left operand falls or a right one rises
  bit hm = 1;
  bit bm = 0;
  initial begin
    #12 hm = 0;
    bm = 1;
  end
  assert property (@(posedge clk) not (hm s_until c))
    $display("[%0t] not s_until of hm passed", $time);
  else $display("[%0t] not s_until of hm failed", $time);
  assert property (@(posedge clk) not (h s_until bm))
    $display("[%0t] not s_until of bm passed", $time);
  else $display("[%0t] not s_until of bm failed", $time);

  // Also on an event, as a clock, triggered on that tick
  event ev;
  assert property (@(ev) h s_until b) $display("[%0t] s_until on an event passed", $time);
  else $display("[%0t] s_until on an event failed", $time);

  // A 'not' of one, on an event too, fails there, and passes where the tick fails it
  assert property (@(ev) not (h s_until b)) $display("[%0t] not s_until on an event passed", $time);
  else $display("[%0t] not s_until on an event failed", $time);
  bit hf = 1;
  initial #22 hf = 0;
  assert property (@(posedge clk) not (hf s_until c))
    $display("[%0t] not s_until of hf passed", $time);
  else $display("[%0t] not s_until of hf failed", $time);
  // A cover on an event is covered by the values sampled on its tick at the $finish
  cover property (@(ev) h s_until b) $display("[%0t] s_until on an event covered", $time);

  // Not those of a clock of the same name in another module, or of another generate block,
  // which does not tick there
  logic clk2 = 0;
  sub u (
      .clk(clk2),
      .h(h),
      .b(b)
  );
  for (genvar i = 0; i < 2; ++i) begin : g
    wire ck = i ? clk : clk2;
    assert property (@(posedge ck) h s_until b)
      $display("[%0t] s_until on g[%0d] passed", $time, i);
    else $display("[%0t] s_until on g[%0d] failed", $time, i);
  end

  // Nor of a clock of an instance in another generate block, by a hierarchical reference
  for (genvar i = 0; i < 2; ++i) begin : hg
    sub_clk v (.clk(i ? clk : clk2));
    assert property (@(posedge v.clk) h s_until b)
      $display("[%0t] s_until on hg[%0d].v.clk passed", $time, i);
    else $display("[%0t] s_until on hg[%0d].v.clk failed", $time, i);
  end

  initial begin
    repeat (2) begin
      #5 clk = 1;
      clk2 = 1;
      ->ev;
      #5 clk = 0;
      clk2 = 0;
    end
    #2 b = 1;
    #3 clk = 1;
    ->ev;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module sub (
    input clk,
    input h,
    input b
);
  assert property (@(posedge clk) h s_until b) $display("[%0t] s_until in u passed", $time);
  else $display("[%0t] s_until in u failed", $time);
endmodule

module sub_clk (
    input clk
);
endmodule
