// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Forces and releases of array elements, and of bits of nets, selected by constant expressions
// other than literals (IEEE 1800-2023 10.6.2)

module Sub #(
    parameter int IDX = 1
) (
    input logic go
);
  logic [7:0] arr[4];
  wire [7:0] net = 8'h00;
  initial foreach (arr[i]) arr[i] = 8'h10 + 8'(i);
  always @(posedge go) begin
    force arr[IDX] = 8'hf0;
    force net[IDX] = 1'b1;
    #1;
    `checkh(arr[IDX], 8'hf0);
    `checkh(net, 8'h01 << IDX);
    release arr[IDX];
    release net[IDX];
    #1;
    `checkh(arr[IDX], 8'hf0);  // Until next assigned
    `checkh(net, 8'h00);
    arr[IDX] = 8'h20;
    #1;
    `checkh(arr[IDX], 8'h20);
    `checkh(arr[IDX-1], 8'h0f + 8'(IDX));
  end
endmodule

module t;
  localparam int TWO = 2;
  localparam int LUT[2] = '{3, 1};
  typedef enum int {
    REG_A = 1,
    REG_B = 3
  } reg_t;

  logic [7:0] arr[4];
  logic [7:0] mda[2][4];
  wire [15:0] net = 16'h0070;
  wire [3:0][7:0] pack = 32'h44332211;
  logic go = 0;

  Sub #(1) sub1 (go);
  Sub #(3) sub3 (go);

  initial begin
    foreach (arr[i]) arr[i] = 8'h30 + 8'(i);
    foreach (mda[i, j]) mda[i][j] = 8'(16 * i + j);
    #1;
    force arr[TWO] = 8'hff;
    force arr[REG_B] = 8'hfe;
    force mda[TWO-1][TWO] = 8'hfd;
    force net[TWO*4+:TWO] = 2'b11;
    force pack[TWO] = 8'hfc;
    force arr[LUT[1]][TWO] = 1'b0;  // Bits of a variable are an extension
    #1;
    `checkh(arr[2], 8'hff);
    `checkh(arr[3], 8'hfe);
    `checkh(arr[1], 8'h31);
    `checkh(mda[1][2], 8'hfd);
    `checkh(net, 16'h0370);
    `checkh(pack, 32'h44fc2211);
    release arr[TWO];
    release arr[REG_B];
    release mda[TWO-1][TWO];
    release net[TWO*4+:TWO];
    release pack[TWO];
    release arr[LUT[1]][TWO];
    foreach (arr[i]) arr[i] = 8'h50 + 8'(4 * i);
    mda[1][2] = 8'h60;
    #1;
    foreach (arr[i]) `checkh(arr[i], 8'h50 + 8'(4 * i));
    `checkh(mda[1][2], 8'h60);
    `checkh(net, 16'h0070);
    `checkh(pack, 32'h44332211);
    go = 1;
    #10;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
