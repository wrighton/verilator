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
      [-50 +/- 1.5]: return 3;
      default: return 0;
    endcase
  endfunction

  localparam bit PIN = 12 inside {[10 +/- 2]};
  localparam bit POUT = 13 inside {[10 +/- 2]};
  localparam int PCASE = caseInside(-49, 0);

  initial begin
    // Test: integral center, negative and real tolerances, case inside, dist
    for (int i = -60; i <= 20; ++i) begin
      automatic int c = 3 + i / 10;
      `checkh(i inside {[c +/- 4]}, (i >= c - 4 && i <= c + 4));
      `checkh(i inside {[c +/- -4]}, (i >= c - 4 && i <= c + 4));
      `checkh(i inside {1, [10 +/- 2]}, (i == 1 || (i >= 8 && i <= 12)));
      `checkh(i inside {[3 +/- 1.9]}, (i >= 2 && i <= 4));
      `checkh(i inside {[3 +/- -1.9]}, (i >= 2 && i <= 4));
      `checkh(caseInside(i, 5), (i >= 3 && i <= 7) ? 1 : (i >= -51 && i <= -49) ? 3 : 0);
      `checkh(i dist {[10 +/- 2] := 1}, (i >= 8 && i <= 12));
    end
    `checkh(PIN, 1'b1);
    `checkh(POUT, 1'b0);
    `checkh(PCASE, 3);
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
