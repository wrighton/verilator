// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A long ring of wide array elements, each computed from the one before it,
// where the first element is the last one shifted up by S bits. Each bit of an
// element depends on the bit S below it of the same element, through every
// element of the ring. Cycle breaking must trace the elements in chunks, as it
// does for a short ring.

module t;

  localparam int N = 300;
  localparam int W = 447;
  localparam int S = 63;

  logic [W-1:0] i;
  logic [W-1:0] y[N+1];

  assign y[0] = {y[N][W-S-1:0] ^ i[W-S-1:0], i[W-1:W-S]};
  for (genvar k = 1; k <= N; ++k) begin : g
    assign y[k] = y[k-1] ^ {i[k%W], i[W-1:1]};
  end

  // Element 'n' of the ring for input 'in', computed one bit at a time
  function automatic logic [W-1:0] yExp(int n, logic [W-1:0] in);
    logic [W-1:0] e[N+1];
    for (int j = 0; j < W; ++j) begin
      e[0][j] = j < S ? in[W-S+j] : e[N][j-S] ^ in[j-S];
      for (int k = 1; k <= N; ++k) e[k][j] = e[k-1][j] ^ (j == W - 1 ? in[k%W] : in[j+1]);
    end
    return e[n];
  endfunction

  initial begin
    for (int n = 0; n < 8; ++n) begin
      for (int w = 0; w < W; w += 32) i[w+:32] = $urandom;
      #1;
      `checkh(y[0], yExp(0, i));
      `checkh(y[N/2], yExp(N / 2, i));
      `checkh(y[N], yExp(N, i));
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
