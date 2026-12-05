// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  function automatic int caseInside(int i, int c);
    case (i) inside
      [c +/- 2]: return 1;
      [100 +%- 10], 200: return 2;
      [-50 +/- 1.5]: return 3;
      default: return 0;
    endcase
  endfunction

  function automatic int five();
    return 5;
  endfunction

  localparam bit PIN = 12 inside {[10 +/- 2]};
  localparam bit POUT = 13 inside {[10 +/- 2]};
  localparam int PCASE = caseInside(-49, 0);
  localparam int PCASE2 = caseInside(91, 0);

  initial begin
    // Test: integral center, negative and real tolerances, case inside
    for (int i = -60; i <= 20; ++i) begin
      automatic int c = 3 + i / 10;
      `checkh(i inside {[c +/- 4]}, (i >= c - 4 && i <= c + 4));
      `checkh(i inside {[c +/- -4]}, (i >= c - 4 && i <= c + 4));
      `checkh(i inside {1, [10 +/- 2]}, (i == 1 || (i >= 8 && i <= 12)));
      `checkh(i inside {[3 +/- 1.9]}, (i >= 2 && i <= 4));
      `checkh(i inside {[3 +/- -1.9]}, (i >= 2 && i <= 4));
      `checkh(caseInside(i, 5), (i >= 3 && i <= 7) ? 1 : (i >= -51 && i <= -49) ? 3 : 0);
      // A call of a function with no side effects, copied into each bound
      `checkh(i inside {[2 +/- five()]}, (i >= -3 && i <= 7));
    end
    `checkh(PIN, 1'b1);
    `checkh(POUT, 1'b0);
    `checkh(PCASE, 3);
    `checkh(PCASE2, 2);
    // Test: percent tolerance, the expression A*B/100.0, truncated for an integral center
    for (int i = -20; i <= 20; ++i) begin
      `checkh(i inside {[7 +%- 25]}, (i >= 6 && i <= 8));
      `checkh(i inside {[-7 +%- 25]}, (i >= -8 && i <= -6));
      `checkh(i inside {[-10 +%- 10]}, (i >= -11 && i <= -9));
      `checkh(caseInside(i + 100, 0), (i >= -10 && i <= 10) ? 2 : 0);
    end
    for (int k = 0; k < 256; ++k) begin
      automatic bit [7:0] u = 8'(k);
      automatic bit [7:0] a8 = 8'd200;
      automatic bit [7:0] b8 = 8'd10;
      automatic int ai = 100000;
      automatic int v = k * 1000000 - 100000000;
      automatic real r = k * 0.125;
      automatic bit [64:0] cw = 65'h1_0000_0000_0000_0000;
      automatic bit [64:0] w = cw + 65'(k) - 65'd128;
      automatic logic [4:0] cl = 5'd8;
      // The tolerance is A*B/100.0 as an expression (IEEE 1800-2023 11.4.13): an integral A*B is
      // of its own width, then converted to real (11.8.2), so it wraps: 2000 is 208 in 8 bits,
      // 10**10 is 1410065408 in 32
      `checkh(u inside {[a8 +%- b8]}, (u >= 8'd198 && u <= 8'd202));
      `checkh(v inside {[ai +%- ai]}, (v >= -14000654 && v <= 14200654));
      `checkh(r inside {[7.0 +%- 25]}, (r >= 5.25 && r <= 8.75));
      `checkh(w inside {[cw +%- 0.0000000000000005]}, (w >= cw - 65'd92 && w <= cw + 65'd92));
      `checkh(5'(k) inside {[cl +%- 50]}, (5'(k) >= 5'd4 && 5'(k) <= 5'd12));
    end
    // Test: real center
    for (int k = 0; k < 40; ++k) begin
      automatic real r = 4.0 + k * 0.125;
      automatic real a = 7.0 + (k % 3);
      `checkh(r inside {[a +/- 1]}, (r >= a - 1.0 && r <= a + 1.0));
      `checkh(r inside {[a +/- -0.5]}, (r >= a - 0.5 && r <= a + 0.5));
      `checkh(r inside {[10.0 +/- 2]}, (r >= 8.0 && r <= 12.0));
    end
    // Test: bounds in the type of the center
    for (int k = 0; k < 300; ++k) begin
      automatic bit [7:0] u = 8'(k);
      automatic bit [7:0] cu = 8'd250 + 8'(k / 100);
      automatic bit signed [6:0] s = 7'(k);
      automatic bit signed [6:0] cs = -7'sd50 + 7'(k / 100);
      automatic bit [64:0] w = 65'h1_0000_0000_0000_0000 + 65'(k) - 65'd150;
      automatic bit [64:0] cw = 65'h1_0000_0000_0000_0000;
      automatic logic [4:0] cl = 5'd8;
      `checkh(u inside {[cu +/- 8'd3]}, (u >= cu - 8'd3 && u <= cu + 8'd3));
      `checkh(u inside {[8'd254 +/- 3]}, (u >= 8'd1 && u <= 8'd251));
      `checkh(u inside {[100 +/- 3]}, (u >= 8'd97 && u <= 8'd103));
      `checkh(s inside {[cs +/- 5]}, (s >= cs - 7'sd5 && s <= cs + 7'sd5));
      `checkh(w inside {[cw +/- 100]}, (w >= cw - 65'd100 && w <= cw + 65'd100));
      `checkh(5'(k) inside {[cl +/- 4]}, (5'(k) >= 5'd4 && 5'(k) <= 5'd12));
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
