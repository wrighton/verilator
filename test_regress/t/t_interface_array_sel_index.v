// DESCRIPTION: Verilator: Verilog Test module
//
// Constant selects of elements of interface arrays with negative and descending ranges, by
// indexes of various widths and signedness
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc;
  logic [7:0] x;
endinterface

module t;
  localparam int P = -1;
  localparam logic signed [0:0] PS1 = 1'sb1;
  localparam logic signed [1:0] PS2 = 2'sb10;
  ifc i[-2:1] ();
  ifc j[1:-2] ();
  virtual ifc v;
  virtual ifc w[4];
  virtual ifc r[4];
  // Indexes of generate loops, folding to constants
  for (genvar k = -2; k <= 1; ++k) begin : g
    initial begin
      w[k+2] = i[k+0];
      r[k+2] = i[-1-k];
    end
  end
  initial begin
    i[-1].x = 8'd11;
    i[-2].x = 8'd22;
    i[0].x = 8'd66;
    i[1].x = 8'd33;
    j[-1].x = 8'd44;
    j[1].x = 8'd55;
    #1;
    v = i[-64'sd1];
    `checkh(v.x, 8'd11);
    v = i[1];
    `checkh(v.x, 8'd33);
    v = j[-64'sd1];
    `checkh(v.x, 8'd44);
    v = i[-2];
    `checkh(v.x, 8'd22);
    v = i[2'sb11];
    `checkh(v.x, 8'd11);
    v = j[1];
    `checkh(v.x, 8'd55);
    // Narrow constants select by their values (IEEE 1800-2023 7.4.6)
    v = i[1'd0];
    `checkh(v.x, 8'd66);
    v = i[1'sb1];
    `checkh(v.x, 8'd11);
    // Constant expressions
    v = i[P];
    `checkh(v.x, 8'd11);
    v = i[$clog2(4)-3];
    `checkh(v.x, 8'd11);
    v = i[(P>0)?1 :-2];
    `checkh(v.x, 8'd22);
    v = i[int'(2'sb11)];
    `checkh(v.x, 8'd11);
    // Signed narrow parameters select by their values
    v = i[PS1];
    `checkh(v.x, 8'd11);
    v = i[PS2];
    `checkh(v.x, 8'd22);
    v = i[1'(signed'(1'sb1))];
    `checkh(v.x, 8'd11);
    v = i[2'(signed'(2'sb10))];
    `checkh(v.x, 8'd22);
    `checkh(w[0].x, 8'd22);
    `checkh(w[1].x, 8'd11);
    `checkh(w[2].x, 8'd66);
    `checkh(w[3].x, 8'd33);
    `checkh(r[0].x, 8'd33);
    `checkh(r[3].x, 8'd22);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
