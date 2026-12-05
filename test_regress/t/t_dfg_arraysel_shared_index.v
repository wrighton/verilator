// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The element of a table that many comparisons read is looked up once if its index takes several
// operations to calculate

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t (
    input clk
);

  int unsigned cyc = 0;
  int unsigned rnd = 32'h2545f491;

  // The array, and comparisons of one element with 12 constants
  logic [4:0] tab[32];
  initial foreach (tab[i]) tab[i] = 5'(i * i + 3 * i);

  wire [4:0] pos = 5'((rnd[7:3] + 5'd9) ^ (rnd[20:16] * rnd[31:27])) - rnd[12:8];
  wire [4:0] elem = tab[pos];
  wire [11:0] gt = {
    elem > 5'd29,
    elem > 5'd26,
    elem > 5'd23,
    elem > 5'd21,
    elem > 5'd18,
    elem > 5'd16,
    elem > 5'd13,
    elem > 5'd11,
    elem > 5'd8,
    elem > 5'd6,
    elem > 5'd3,
    elem > 5'd1
  };
  logic [3:0] sel;
  always_comb begin
    case (1'b1)
      gt[11]: sel = 4'd12;
      gt[10]: sel = 4'd11;
      gt[9]: sel = 4'd10;
      gt[8]: sel = 4'd9;
      gt[7]: sel = 4'd8;
      gt[6]: sel = 4'd7;
      gt[5]: sel = 4'd6;
      gt[4]: sel = 4'd5;
      gt[3]: sel = 4'd4;
      gt[2]: sel = 4'd3;
      gt[1]: sel = 4'd2;
      gt[0]: sel = 4'd1;
      default: sel = 4'd0;
    endcase
  end

  // The same without the array, by a search
  function automatic logic [3:0] ref_sel(int unsigned r);
    logic [4:0] a = 5'((r[7:3] + 5'd9) ^ (r[20:16] * r[31:27])) - r[12:8];
    logic [4:0] v = a * (a + 5'd3);
    int lim[12] = '{1, 3, 6, 8, 11, 13, 16, 18, 21, 23, 26, 29};
    ref_sel = 0;
    foreach (lim[k]) if (int'(v) > lim[k]) ref_sel = 4'(k + 1);
  endfunction

  always @(posedge clk) begin
    cyc <= cyc + 1;
    rnd <= rnd * 32'd1664525 + 32'd1013904223;
    `checkd(sel, ref_sel(rnd));
    if (cyc == 90) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
