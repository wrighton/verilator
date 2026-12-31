// DESCRIPTION: Verilator: Force and release of an always_ff variable
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Antmicro Ltd
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A force or release overrides, so is not another writer of an always_comb or
// always_ff variable (IEEE 1800-2023 9.2.2.2, 9.2.2.4, 10.6.2); no MULTIDRIVEN.
module t (
    input clk
);
  logic [31:0] lhs = 0;
  logic [31:0] rhs = '1;
  logic cond = 0;

  always_ff @(posedge clk) lhs <= rhs;

  always @(negedge clk) begin
    if (cond) begin
      force lhs = 'hcafef00d;
    end
    else begin
      release lhs;
    end
  end

  int cyc = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 0) cond <= 1;
    if (cyc == 3) cond <= 0;
    if (cyc > 1 && cyc < 4) begin
      if (lhs != 'hcafef00d) $stop;
    end
    if (cyc > 4 && cyc < 8) begin
      if (lhs != '1) $stop;
    end
    if (cyc >= 8) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
