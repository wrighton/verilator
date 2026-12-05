// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A case over a decoded index, the index being the OR of the slices of an input
module sub (
    input logic [15:0] x,
    input logic [239:0] ctxs,
    output logic [14:0] o
);
  wire [3:0] idx = x[15:12] | x[11:8] | x[7:4] | x[3:0];
  wire [15:0] dec = {
    idx == 4'd15,
    idx == 4'd14,
    idx == 4'd13,
    idx == 4'd12,
    idx == 4'd11,
    idx == 4'd10,
    idx == 4'd9,
    idx == 4'd8,
    idx == 4'd7,
    idx == 4'd6,
    idx == 4'd5,
    idx == 4'd4,
    idx == 4'd3,
    idx == 4'd2,
    idx == 4'd1,
    idx == 4'd0
  };
  always_comb begin
    case (dec)
      16'b0000_0000_0000_0001: o = ctxs[0+:15];
      16'b0000_0000_0000_0010: o = ctxs[15+:15];
      16'b0000_0000_0000_0100: o = ctxs[30+:15];
      16'b0000_0000_0000_1000: o = ctxs[45+:15];
      16'b0000_0000_0001_0000: o = ctxs[60+:15];
      16'b0000_0000_0010_0000: o = ctxs[75+:15];
      16'b0000_0000_0100_0000: o = ctxs[90+:15];
      16'b0000_0000_1000_0000: o = ctxs[105+:15];
      16'b0000_0001_0000_0000: o = ctxs[120+:15];
      16'b0000_0010_0000_0000: o = ctxs[135+:15];
      16'b0000_0100_0000_0000: o = ctxs[150+:15];
      16'b0000_1000_0000_0000: o = ctxs[165+:15];
      16'b0001_0000_0000_0000: o = ctxs[180+:15];
      16'b0010_0000_0000_0000: o = ctxs[195+:15];
      16'b0100_0000_0000_0000: o = ctxs[210+:15];
      16'b1000_0000_0000_0000: o = ctxs[225+:15];
      default: o = '0;
    endcase
  end
endmodule

module t (
    input clk
);

  integer cyc = 0;
  reg [63:0] crc = 64'h5aef0c8d_d70a4497;
  reg [239:0] ctxs = '0;
  // One slice holds the index, the others are zero
  wire [3:0] idx = crc[3:0];
  wire [15:0] x = 16'(idx) << (4 * crc[5:4]);
  wire [14:0] o;

  sub u_sub (
      .x(x),
      .ctxs(ctxs),
      .o(o)
  );

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    ctxs <= {ctxs[175:0], crc};
    if (cyc > 4) `checkh(o, ctxs[idx*15+:15]);
    if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
