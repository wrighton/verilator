// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module enc (
    input int x,
    output int y
);
  always_comb begin
    y = x + 1;
    assert #0 ($onehot0(x))
    else $warning("x is %0d", x);
  end
endmodule

// Instantiated twice and not inlined, so its deferred assertion value queues have the same
// name in both scopes
module arb (
    output int y
);
  /*verilator no_inline_module*/
  int x  /*verilator public_flat_rw*/ = 1;
  int ys[2];
  for (genvar i = 0; i < 2; ++i) begin : g
    enc i_enc (
        .x(x + i),
        .y(ys[i])
    );
  end
  assign y = ys[0] + ys[1];
endmodule

module slice (
    input int x,
    output int y
);
`ifdef TEST_HIER
  /*verilator hier_block*/
`endif
  enc i_enc (
      .x(x),
      .y(y)
  );
endmodule

module t;
  int ya, yb, ys;
  arb u_a (.y(ya));
  arb u_b (.y(yb));
  slice u_s (
      .x(ya),
      .y(ys)
  );
  initial begin
    #1 u_a.x = 3;
    #1 u_b.x = 2;
    #1 u_a.x = 0;
    #1 u_b.x = 5;
    #1 u_b.x = 0;
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
