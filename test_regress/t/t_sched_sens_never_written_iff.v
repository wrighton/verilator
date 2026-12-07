// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables written only by the qualifiers of the sensitivity of other logic are written

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module sub (
    input bit clk,
    input logic [7:0] data
);
  int scanned;
  int plusarg;
  int seed;
  logic seed_listen = 0;
  int n_scanned = 0;
  int n_plusarg = 0;
  int n_seed = 0;
  int n_clk = 0;
  always @(posedge scanned) n_scanned++;
  always @(posedge plusarg) n_plusarg++;
  // Each check of its qualifier writes it, so it is not listened to, which would not converge
  always @(seed iff seed_listen) n_seed++;
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff ($sscanf($sformatf("%0d", data), "%d", scanned) == 1)) n_clk++;
  always @(posedge clk iff $value$plusargs("X_IFF=%d", plusarg)) n_clk++;
  // $random, not $urandom, which does not write its seed argument
  always @(posedge clk iff ($random(seed) != 0)) n_clk++;
  // verilator lint_on SIDEEFFECT
endmodule

module t;
  bit clk = 0;
  logic [7:0] data = 0;
  sub u (
      .clk(clk),
      .data(data)
  );

  initial begin
    #1;
    repeat (4) begin
      data = data ^ 8'd1;
      #1 clk = 1;
      #1 clk = 0;
    end
    #1;
    `checkd(u.n_clk, 12);
    `checkd(u.n_scanned, 2);
    `checkd(u.n_plusarg, 1);
    `checkd(u.n_seed, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
