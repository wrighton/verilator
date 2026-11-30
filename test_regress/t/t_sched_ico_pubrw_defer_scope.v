// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module sub (
    input int x,
    output int y
);
  always_comb begin
    y = x + 1;
    assert final ($onehot(x))
    else $error("x is %0d", x);
  end
endmodule

module t (
    input clk,
    output int y,
    output int y2
);
  int x  /*verilator public_flat_rw*/ = 3;
  int cyc = 0;
  sub u_a (
      .x(x),
      .y(y)
  );
  sub u_b (
      .x(x),
      .y(y2)
  );
  // Deferred assertions of a public variable under scoped assertion controls, changed by
  // clocked logic
  initial $assertoff(0, t.u_b);
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 2) $asserton(0, t.u_b);
    if (cyc == 4) $assertoff(0, t.u_a);
  end
endmodule
