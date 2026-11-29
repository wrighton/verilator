// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill on the clock edge of concurrent assertions runs in the Active region, before
// their evaluation in the Observed region (IEEE 1800-2023 4.4.2, 20.11), so drops none of the
// actions of their attempts of that edge, in many instances

module chk (
    input clk,
    input [7:0] a,
    output int fails,
    output int expFails
);
  assert property (@(posedge clk) a[1:0] != 2'b11)
  else ++fails;
  assert property (@(posedge clk) a[3:2] != 2'b10)
  else ++fails;
  cover property (@(posedge clk) a[5:4] == 2'b01) ++fails;
  always @(posedge clk) begin
    expFails += int'(a[1:0] == 2'b11) + int'(a[3:2] == 2'b10) + int'(a[5:4] == 2'b01);
  end
endmodule

module t (
    input clk
);
  localparam int N = 64;
  int cyc = 0;
  bit [15:0] lfsr = 16'hACE1;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    lfsr <= {lfsr[14:0], lfsr[15] ^ lfsr[13] ^ lfsr[12] ^ lfsr[10]};
  end

  int fails[N];
  int expFails[N];
  for (genvar i = 0; i < N; ++i) begin : g
    chk u (
        .clk(clk),
        .a(lfsr[7:0] ^ 8'(i)),
        .fails(fails[i]),
        .expFails(expFails[i])
    );
  end

  always @(posedge clk) begin
    if (lfsr[3:0] == 4'h5) begin
      $assertkill;
      $asserton;
    end
  end

  always @(negedge clk) begin
    if (cyc == 100) begin
      for (int i = 0; i < N; ++i) `checkd(fails[i], expFails[i]);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
