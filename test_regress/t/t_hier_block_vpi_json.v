// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Nested hierarchical blocks with DPI export functions

module leaf (
    input clk,
    output logic [6:0] cnt
);  /*verilator hier_block*/
  export "DPI-C" function leaf_get;
  function int leaf_get();
    return 32'(cnt);
  endfunction
  initial cnt = 0;
  always @(posedge clk) cnt <= cnt + 7'd3;
endmodule

module mid (
    input clk,
    output logic [6:0] cnt
);  /*verilator hier_block*/
  export "DPI-C" function mid_get;
  function int mid_get();
    return 32'(cnt);
  endfunction
  leaf u_leaf (
      .clk(clk),
      .cnt(cnt)
  );
endmodule

module t (
    input clk
);
  logic [6:0] cnt;
  mid u_mid (
      .clk(clk),
      .cnt(cnt)
  );
endmodule
