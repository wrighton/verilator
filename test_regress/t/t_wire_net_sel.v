// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%x exp='b%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Drivers of a wired net through the same non-constant select resolve like drivers of the whole
// net (IEEE 1800-2023 6.6.3); a non-constant select on a net assigned continuously is an
// extension of the language
module t (
    input clk
);
  integer cyc = 0;
  logic [3:0] x = 4'b0001;
  logic [3:0] y = 4'b1011;
  logic [1:0] sidx = 0;
  logic [2:0] pidx = 0;
  logic sj = 0;
  wire bit_or = x[0] | y[0];
  wire bit_and = x[0] & y[0];
  wire [1:0] two_or = x[1:0] | y[1:0];
  wire [1:0] two_and = x[1:0] & y[1:0];
  wor [3:0] wor_bit;
  assign wor_bit[sidx] = x[0];
  assign wor_bit[sidx] = y[0];
  wor [4:0] wor_part;
  assign wor_part[pidx+:2] = x[1:0];
  assign wor_part[pidx+:2] = y[1:0];
  wand [3:0] wand_bit;
  assign wand_bit[sidx] = x[0];
  assign wand_bit[sidx] = y[0];
  wand [4:0] wand_part;
  assign wand_part[pidx+:2] = x[1:0];
  assign wand_part[pidx+:2] = y[1:0];
  trior [3:0] trior_bit;
  assign trior_bit[sidx] = x[0];
  assign trior_bit[sidx] = y[0];
  trior [4:0] trior_part;
  assign trior_part[pidx+:2] = x[1:0];
  assign trior_part[pidx+:2] = y[1:0];
  triand [3:0] triand_bit;
  assign triand_bit[sidx] = x[0];
  assign triand_bit[sidx] = y[0];
  triand [4:0] triand_part;
  assign triand_part[pidx+:2] = x[1:0];
  assign triand_part[pidx+:2] = y[1:0];
  // Drivers that may be high impedance
  wand [3:0] z_and;
  assign z_and[sidx] = x[0] ? y[0] : 1'bz;
  assign z_and[sidx] = x[1] ? y[1] : 1'bz;
  wor [3:0] z_or;
  assign z_or[sidx] = x[0] ? y[0] : 1'bz;
  assign z_or[sidx] = x[1] ? y[1] : 1'bz;
  wire z_and_exp = x[0] && x[1] ? y[0] & y[1] : x[0] ? y[0] : x[1] ? y[1] : 1'b0;
  wire z_or_exp = (x[0] & y[0]) | (x[1] & y[1]);
  // Drivers of different selects, the same as driving those bits
  wor [7:0] disjoint;
  assign disjoint[pidx] = x[0];
  assign disjoint[pidx+4] = y[0];
  wire [1:0] disjoint_exp = {y[0], x[0]};
  // Drivers of the same select apart, of two selects, and more than two of them
  wor [7:0] apart;
  assign apart[pidx] = x[0];
  assign apart[pidx+4] = y[1];
  assign apart[pidx] = y[0];
  assign apart[pidx+4] = x[1];
  wand [3:0] three;
  assign three[sidx] = x[0];
  assign three[sidx] = y[0];
  assign three[sidx] = x[2];
  // Wide drivers of an ascending range
  wire [32:0] x_wide = {x, x, x, x, x, x, x, x, x[0]};
  wire [32:0] y_wide = {y, y, y, y, y, y, y, y, y[0]};
  logic [6:0] widx = 0;
  // verilator lint_off ASCRANGE
  wor [0:70] wide;
  // verilator lint_on ASCRANGE
  assign wide[widx+:33] = x_wide;
  assign wide[widx+:33] = y_wide;
  // Drivers of the same constant select partly outside the net
  // verilator lint_off SELRANGE
  wor [7:0] partly;
  assign partly[6+:4] = x;
  assign partly[6+:4] = y;
  // verilator lint_on SELRANGE
  // Drivers through nets that may be high impedance
  wire x_z = x[1] ? x[0] : 1'bz;
  wire y_z = y[1] ? y[0] : 1'bz;
  wand [3:0] net_and;
  assign net_and[sidx] = x_z;
  assign net_and[sidx] = y_z;
  wire net_and_exp = x[1] && y[1] ? x[0] & y[0] : x[1] ? x[0] : y[1] ? y[0] : 1'b0;
  // Drivers of the same select indexed by an array element
  logic [1:0] indices[4] = '{2'd3, 2'd1, 2'd2, 2'd0};
  wor [3:0] via_index;
  assign via_index[indices[sidx]] = x[0];
  assign via_index[indices[sidx]] = y[0];
  // Drivers of an unpacked array, or of an element of one, through the same non-constant select,
  // left as they are
  wor [3:0] unpacked[2][2];
  assign unpacked[sj] = '{x, x};
  assign unpacked[sj] = '{y, y};

  always @(posedge clk) begin
    `checkb(wor_bit[sidx], bit_or);
    `checkb(wor_part[pidx+:2], two_or);
    `checkb(wand_bit[sidx], bit_and);
    `checkb(wand_part[pidx+:2], two_and);
    `checkb(trior_bit[sidx], bit_or);
    `checkb(trior_part[pidx+:2], two_or);
    `checkb(triand_bit[sidx], bit_and);
    `checkb(triand_part[pidx+:2], two_and);
    if (cyc > 0) begin
      `checkb(z_and[sidx], z_and_exp);
      `checkb(z_or[sidx], z_or_exp);
    end
    `checkb({disjoint[pidx+4], disjoint[pidx]}, disjoint_exp);
    `checkb(apart[pidx], bit_or);
    `checkb(apart[pidx+4], x[1] | y[1]);
    `checkb(three[sidx], x[0] & y[0] & x[2]);
    `checkb(wide[widx+:33], x_wide | y_wide);
    `checkb(partly[7:6], x[1:0] | y[1:0]);
    if (cyc > 0) `checkb(net_and[sidx], net_and_exp);
    `checkb(via_index[indices[sidx]], bit_or);
    cyc <= cyc + 1;
    x <= {x[2:0], x[3] ^ x[2]};
    y <= {y[2:0], y[3] ^ y[2]} ^ x;
    sidx <= cyc[1:0];
    pidx <= {1'b0, cyc[1:0]};
    widx <= {5'b0, cyc[1:0]};
    sj <= cyc[0];
    if (cyc == 40) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
