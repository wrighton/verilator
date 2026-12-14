// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

// Long chains of continuous assignments, each reading the previous one only
// once, verilate with the default stack limit and give the expected values.

module t;

  bit clk = 1'b0;
  always #5 clk = ~clk;

  localparam M = 160;
  localparam N = 100 * M;

  logic [30:0] a[N];
  logic [30:0] s0;

  wire [30:0] s[N+1];

  assign s[0] = s0;
  generate
    for (genvar i = 0; i < N / M; ++i) begin : gen_outer
      for (genvar j = 1; j <= M; ++j) begin : gen_inner
        localparam int K = i * M + j;
        assign s[K] = (s[K-1] * a[K-1]) - 31'((K * 7919) % 1000 + 1);
      end
    end
  endgenerate

  function automatic logic [30:0] chain();
    logic [30:0] v = s0;
    for (int k = 1; k <= N; ++k) v = (v * a[k-1]) - 31'((k * 7919) % 1000 + 1);
    return v;
  endfunction

  // Chains through parts, extensions and branches of conditions
  localparam L = 1500;

  logic [30:0] b[L];
  logic c[L];

  wire [30:0] u[L+1];
  assign u[0] = s0;
  generate
    for (genvar k = 1; k <= L; ++k) begin : gen_part
      assign u[k] = {u[k-1][29:0], 1'b1} ^ b[k-1];
    end
  endgenerate

  function automatic logic [30:0] part_chain();
    logic [30:0] v = s0;
    for (int k = 1; k <= L; ++k) v = {v[29:0], 1'b1} ^ b[k-1];
    return v;
  endfunction

  wire [30:0] w[L+1];
  assign w[0] = s0;
  generate
    for (genvar k = 1; k <= L; ++k) begin : gen_branch
      assign w[k] = (c[k-1] ? w[k-1] + b[k-1] : a[k-1]) ^ a[k];
    end
  endgenerate

  function automatic logic [30:0] branch_chain();
    logic [30:0] v = s0;
    for (int k = 1; k <= L; ++k) v = (c[k-1] ? v + b[k-1] : a[k-1]) ^ a[k];
    return v;
  endfunction

  int cyc = 0;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    s0 <= 31'(cyc * 32'h9e3779b9);
    for (int k = 0; k < N; ++k) a[k] <= 31'((cyc + 3) * (k + 11) * 32'h2545f491) | 31'd1;
    for (int k = 0; k < L; ++k) b[k] <= 31'((cyc + 7) * (k + 5) * 32'h9e3779b9);
    for (int k = 0; k < L; ++k) c[k] <= ((cyc * 3 + k) % 7) != 0;
    if (cyc > 0) begin
`ifdef TEST_VERBOSE
      $display("cyc=%0d s[N]=%x", cyc, s[N]);
`endif
      `checkh(s[N], chain());
      `checkh(u[L], part_chain());
      `checkh(w[L], branch_chain());
    end
    if (cyc == 5) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
