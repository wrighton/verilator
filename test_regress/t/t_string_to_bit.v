// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=\"%s\" exp=\"%s\"\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv, expv) \
  do if ((gotv) !== (expv)) begin \
    $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); \
    `stop; \
  end while (0);
// verilog_format: on

module t (
    input clk
);

  integer cyc = 0;

  string str0;
  string str1;
  string str2;
  string str3;
  string str4;

  typedef bit [31:0] bit_t;
  typedef logic [31:0] logic_t;
  typedef bit [55:0] quad_t;
  typedef bit [87:0] wide_t;
  typedef bit [47:0] medium_bits_t;

  bit_t bdata[4];
  bit_t ldata[4];
  quad_t qdata[4];
  wide_t wdata[4];
  bit [255:0] wide256;
  bit [255:0] wide69;
  bit [63:0] qdata33;
  bit_t bdata4;
  quad_t qdata4;
  wide_t wdata4;

  initial begin
    str0 = "sm";
    str1 = "medium";
    str2 = "veryverylongwilltruncate";
    str3 = "";
    bdata[0] = bit_t'(str0);
    bdata[1] = bit_t'(str1);
    bdata[2] = bit_t'(str2);
    bdata[3] = bit_t'(str3);
    `checks(bdata[0], "sm");
    `checks(bdata[1], "dium");
    `checks(bdata[2], "cate");
    `checks(bdata[3], "");
    if (bdata[0] != 32'h0000736d) $stop;
    if (bdata[1] != 32'h6469756d) $stop;
    ldata[0] = logic_t'(str0);
    ldata[1] = logic_t'(str1);
    ldata[2] = logic_t'(str2);
    ldata[3] = logic_t'(str3);
    `checks(ldata[0], "sm");
    `checks(ldata[1], "dium");
    `checks(ldata[2], "cate");
    `checks(ldata[3], "");
    qdata[0] = quad_t'(str0);
    qdata[1] = quad_t'(str1);
    qdata[2] = quad_t'(str2);
    qdata[3] = quad_t'(str3);
    `checks(qdata[0], "sm");
    `checks(qdata[1], "medium");
    `checks(qdata[2], "runcate");
    `checks(qdata[3], "");
    wdata[0] = wide_t'(str0);
    wdata[1] = wide_t'(str1);
    wdata[2] = wide_t'(str2);
    wdata[3] = wide_t'(str3);
    `checks(wdata[0], "sm");
    `checks(wdata[1], "medium");
    `checks(wdata[2], "illtruncate");
    `checks(wdata[3], "");
    if (32'(str1) != 32'h6469756d) $stop;
    if (13'(str1) != 13'h156d) $stop;
    if (88'(str2) != 88'h696c6c7472756e63617465) $stop;
    if (200'(str1) != {152'h0, 48'h6d656469756d}) $stop;
    if (int'(str1) != 32'h6469756d) $stop;
    if (real'(medium_bits_t'(str1)) != real'(48'h6d656469756d)) $stop;
    if (logic_t'(str1) != 32'h6469756d) $stop;
  end

  // Test loop
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 1) begin
      str0 = "z";
      str1 = "zmedi";
      str2 = "ziggylonglonglongtruncate";
      str3 = "";
      wide256 = 256'h7a;
      wide69 = 256'h69;
      str4 = "A\232B\360C";
    end
    else if (cyc == 2) begin
      bdata[0] = bit_t'(str0);
      bdata[1] = bit_t'(str1);
      bdata[2] = bit_t'(str2);
      bdata[3] = bit_t'(str3);
      ldata[0] = logic_t'(str0);
      ldata[1] = logic_t'(str1);
      ldata[2] = logic_t'(str2);
      ldata[3] = logic_t'(str3);
      qdata[0] = quad_t'(str0);
      qdata[1] = quad_t'(str1);
      qdata[2] = quad_t'(str2);
      qdata[3] = quad_t'(str3);
      wdata[0] = wide_t'(str0);
      wdata[1] = wide_t'(str1);
      wdata[2] = wide_t'(str2);
      wdata[3] = wide_t'(str3);
      qdata33 = 64'(33'(str1));
      bdata4 = bit_t'(str4);
      qdata4 = quad_t'(str4);
      wdata4 = wide_t'(str4);
    end
    else if (cyc == 3) begin
      `checks(bdata[0], "z");
      `checks(bdata[1], "medi");
      `checks(bdata[2], "cate");
      `checks(bdata[3], "");
      `checks(ldata[0], "z");
      `checks(ldata[1], "medi");
      `checks(ldata[2], "cate");
      `checks(ldata[3], "");
      `checks(qdata[0], "z");
      `checks(qdata[1], "zmedi");
      `checks(qdata[2], "runcate");
      `checks(qdata[3], "");
      `checks(wdata[0], "z");
      `checks(wdata[1], "zmedi");
      `checks(wdata[2], "ongtruncate");
      `checks(wdata[3], "");
      `checkh(256'(1'(str0)), wide256 & 256'h1);
      `checkh(256'(7'(str1)), wide69);
      `checkh(qdata33, 64'h6d656469);
      `checkh(bdata4, 32'h9a42f043);
      `checkh(qdata4, 56'h419a42f043);
      `checkh(wdata4, 88'h419a42f043);
    end
    //
    else if (cyc == 99) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

endmodule
