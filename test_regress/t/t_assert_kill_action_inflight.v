// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill an action calls ends the attempts of its tick (IEEE 1800-2023 20.11) of every
// assertion evaluated on it (IEEE 1800-2023 4.4): of the same clock, also through a port, in
// generated instances, through an alias or a selection, with 'iff', of a cover or an assume, and
// of another clock ticking in the same time step; while one starting on the next tick proceeds

module sub (
    input logic clk,
    input int n,
    output int f,
    output int p,
    output int c,
    output int fa
);
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++f;
  assert property (@(posedge clk) n == 2 |=> 1'b1) ++p;
  cover property (@(posedge clk) n == 1 ##1 1'b1) ++c;
  assume property (@(posedge clk) n == 1 |=> 1'b0)
  else ++fa;
endmodule

module gsub (
    input logic clk,
    input int n,
    output int f
);
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++f;
endmodule

module t;
  logic clk = 0;
  logic other = 0;
  logic [1:0] bus = 0;
  wire alias_w;
  assign alias_w = clk;
  bit en = 1;
  int n = 0;
  int f = 0, p = 0;
  int sf, sp, sc, sfa;
  int gf[4];
  sub u_sub (
      .clk(clk),
      .n(n),
      .f(sf),
      .p(sp),
      .c(sc),
      .fa(sfa)
  );
  for (genvar g = 0; g < 4; ++g) begin : gen
    gsub u (
        .clk(clk),
        .n(n),
        .f(gf[g])
    );
  end

  assert property (@(posedge clk) n != 1)
  else begin
    $assertkill;
    $asserton;
  end
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++f;
  assert property (@(posedge alias_w) n == 1 |=> 1'b0)
  else ++f;
  assert property (@(posedge bus[0]) n == 1 |=> 1'b0)
  else ++f;
  assert property (@(posedge clk iff en) n == 1 |=> 1'b0)
  else ++f;
  assert property (@(posedge other) n == 1 |=> 1'b0)
  else ++f;
  assert property (@(posedge other) n == 2 |=> 1'b1) ++p;

  int pf = 0;
  assert property (@(posedge clk) n == 3) begin
    $assertkill;
    $asserton;
  end else begin
  end
  assert property (@(posedge clk) n == 3 |=> 1'b0)
  else ++pf;
  cover property (@(posedge clk) n == 4) begin
    $assertkill;
    $asserton;
  end
  assert property (@(posedge clk) n == 4 |=> 1'b0)
  else ++pf;

  initial begin
    $assertvacuousoff;
    for (n = 1; n <= 4; ++n) begin
      #5 begin
        clk = 1;
        other = 1;
        bus = 1;
      end
      #5 begin
        clk = 0;
        other = 0;
        bus = 0;
      end
    end
    `checkd(f, 0);
    `checkd(pf, 0);
    `checkd(p, 1);
    `checkd(sf, 0);
    `checkd(sp, 1);
    `checkd(sc, 0);
    `checkd(sfa, 0);
    `checkd(gf[0] + gf[1] + gf[2] + gf[3], 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
