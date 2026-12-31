// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// the read comes first in the text and later in time: a loop; the write to x is hidden in an expression
module t; bit clk = 0; always #5 clk = ~clk; int cyc = 0; int src = 0; logic [7:0] d = 1; string s = "0"; logic [7:0] y[6]; int n0, r2, r4;
  always @(posedge clk) begin cyc <= cyc + 1; case (cyc) 1: begin src <= 5; s <= "5"; end 2: d <= 7; 3: d <= 9; 4: begin src <= 0; s <= "0"; end 5: d <= 20; default: ; endcase end
  // The six blocks compute the same; the last one writes nothing in an expression
  always @(negedge clk) begin
    for (int i = 0; i < 5; ++i) if (y[i] !== y[5]) begin $write("%%Error: cyc %0d y[%0d]=%0d exp=%0d\n", cyc, i, y[i], y[5]); $stop; end
    if (cyc == 7) begin
      if (y[5] != 8'd20) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
  int x0; logic [7:0] z0; always_comb begin x0 = 0; for (int i = 0; i < 200; i++) begin if (i == 199) y[0] = z0; n0 = $sscanf(s, "%d", x0); if (x0 == 0) z0 = d; end z0 = d + 1; end
  int x1; logic [7:0] z1; always_comb begin x1 = 0; for (int i = 0; i < 200; i++) begin if (i == 199) y[1] = z1; if ($sscanf(s, "%d", x1) == 1) if (x1 == 0) z1 = d; end z1 = d + 1; end
  typedef enum int {A = 0, B = 5} e_t; e_t e2; logic [7:0] z2; always_comb begin e2 = A; for (int i = 0; i < 200; i++) begin if (i == 199) y[2] = z2; r2 = $cast(e2, src); if (e2 == A) z2 = d; end z2 = d + 1; end
  function automatic int f(output int v, input int k); v = k; return 1; endfunction int x3; logic [7:0] z3; always_comb begin x3 = 0; for (int i = 0; i < 200; i++) begin if (i == 199) y[3] = z3; if (f(x3, src) == 1) if (x3 == 0) z3 = d; end z3 = d + 1; end
  int x4; logic [7:0] z4; always_comb begin x4 = 0; for (int i = 0; i < 200; i++) begin if (i == 199) y[4] = z4; r4 = 1 + (x4 += src); if (x4 == 0) z4 = d; end z4 = d + 1; end
  logic [7:0] z5; always_comb begin for (int i = 0; i < 200; i++) begin if (i == 199) y[5] = z5; if (src == 0) z5 = d; end z5 = d + 1; end
endmodule
