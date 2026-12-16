// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An implication whose consequent is an unbounded always passes only vacuously, as the always
// holds only if its operand holds at every later tick (IEEE 1800-2023 16.12.11, 16.14.1): once
// for each attempt whose antecedent does not match, on the tick it fails, also after its first
// tick
module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire a = crc[0] | crc[7];
  wire b = crc[3] | crc[10];
  wire g = !(crc[4] & crc[8] & crc[13] & crc[20]);
  wire h = cyc inside {[10:12]};  // Matches h[*3] on one attempt only
  wire e = cyc >= 0;  // True, not constant

  localparam int LAST = 200;  // Outcomes are counted up to this tick
  int pass[4], fail[4];
  function automatic void count(int k, bit passed);
    if ($sampled(cyc) <= LAST) begin
      if (passed) ++pass[k];
      else ++fail[k];
    end
  endfunction
  assert property (@(posedge clk) a [* 3] |=> (always e)) count(0, 1);
  else count(0, 0);
  assert property (@(posedge clk) a [* 3] |-> (always [2:$] e)) count(1, 1);
  else count(1, 0);
  assert property (@(posedge clk) (a ##1 b) |=> (always e)) count(2, 1);
  else count(2, 0);
  assert property (@(posedge clk) h [* 3] |=> (always g)) count(3, 1);
  else count(3, 0);

  bit sa[LAST + 1], sb[LAST + 1], sg[LAST + 1], sh[LAST + 1];
  always @(posedge clk) begin
    if (cyc <= LAST) begin
      sa[cyc] = a;
      sb[cyc] = b;
      sg[cyc] = g;
      sh[cyc] = h;
    end
  end
  int exp_pass[4], exp_fail3 = 0;
  initial begin
    repeat (LAST + 1) @(negedge clk);
    for (int t = 0; t <= LAST; ++t) begin
      // a[*3]: fails on its first tick without a
      automatic int k = 0;
      while (k < 3 && t + k <= LAST && sa[t + k]) ++k;
      if (k < 3 && t + k <= LAST) begin
        ++exp_pass[0];
        ++exp_pass[1];
      end
      // h[*3]: fails on its first tick without h, else always g from t + 3 fails on its first
      // tick without g
      k = 0;
      while (k < 3 && t + k <= LAST && sh[t + k]) ++k;
      if (k < 3 && t + k <= LAST) begin
        ++exp_pass[3];
      end else if (k == 3) begin
        for (int u = t + 3; u <= LAST; ++u) begin
          if (!sg[u]) begin
            ++exp_fail3;
            break;
          end
        end
      end
      // a ##1 b: fails on t without a, or on t + 1 without b
      if (!sa[t] || (t + 1 <= LAST && !sb[t + 1])) ++exp_pass[2];
    end
    for (int i = 0; i < 4; ++i) `checkd(pass[i], exp_pass[i]);
    for (int i = 0; i < 3; ++i) `checkd(fail[i], 0);
    `checkd(fail[3], exp_fail3);
    `checkd(exp_fail3, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
