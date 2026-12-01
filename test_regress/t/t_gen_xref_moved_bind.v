// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Labeled covers in a generate loop of a bound module, referring upward to the module they
// are bound to by its name (IEEE 1800-2023 23.8), with that module below a generate block.
// With cover actions run, a cover counts as a procedural count of the same samples: of its
// successes, also its vacuous ones (IEEE 1800-2023 16.14.3).

module counters #(
    parameter int N = 2
) (
    input logic clk,
    input logic rst_n
);
  logic [3:0] cnt[N];
  always_ff @(posedge clk) begin
    for (int i = 0; i < N; i++) cnt[i] <= rst_n ? cnt[i] + 4'(i + 1) : '0;
  end
endmodule

module counters_cov #(
    parameter int N = 1
) ();
  int ncov[N];  // By the cover
  int nexp[N];  // Counted here, nonvacuous
  int nvac[N];  // And vacuous

  default clocking @(posedge counters.clk);
  endclocking

  // Where a counter wraps, by how much it grows. From the last counter down
  for (genvar back = 1; back <= N; ++back) begin : gen_wraps
    localparam int WHO = N - back;
    // Nothing counts this one
    at_five : cover property ($rose(counters.cnt[WHO] == 5) ##[1:3] counters.cnt[WHO] > 9);
    wraps :
    cover property (disable iff (!counters.rst_n)
                    counters.cnt[WHO] >= 12 |=> counters.cnt[WHO] < 4) begin
      ncov[WHO] += 1;
    end

    logic [3:0] was = 0;
    always @(posedge counters.clk) begin
      was <= counters.cnt[WHO];
      if (counters.rst_n) begin
        if (was >= 12 && counters.cnt[WHO] < 4) nexp[WHO] += 1;
        if (counters.cnt[WHO] < 12) nvac[WHO] += 1;
      end
    end
  end
endmodule

bind counters counters_cov #(.N(N)) u_cov ();

module mid (
    input logic clk,
    input logic rst_n
);
  counters #(.N(2)) u_cnt (
      .clk(clk),
      .rst_n(rst_n)
  );
endmodule

module upper #(
    parameter bit ON = 1
) (
    input logic clk,
    input logic rst_n
);
  if (ON) begin : gen
    mid u_mid (
        .clk(clk),
        .rst_n(rst_n)
    );
  end
endmodule

module t;
  logic clk = 0;
  logic rst_n = 0;
  upper u_up (
      .clk(clk),
      .rst_n(rst_n)
  );
  initial begin
    repeat (4) begin
      #1 clk = 1;
      #1 clk = 0;
    end
    rst_n = 1;
    repeat (40) begin
      #1 clk = 1;
      #1 clk = 0;
    end
`ifdef COUNT_COVERS
    for (int i = 0; i < 2; i++) begin
      `checkd(u_up.gen.u_mid.u_cnt.u_cov.ncov[i],
              u_up.gen.u_mid.u_cnt.u_cov.nexp[i] + u_up.gen.u_mid.u_cnt.u_cov.nvac[i]);
    end
`endif
    `checkd(u_up.gen.u_mid.u_cnt.u_cov.nexp[0], 2);
    `checkd(u_up.gen.u_mid.u_cnt.u_cov.nexp[1], 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
