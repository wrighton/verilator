// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%b exp=%b\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A forced 65-bit interface net forwarded by a driver of z into a net with a weak driver
// (IEEE 1800-2023 10.6.2, 28.12)
interface src_if (
    input bit en,
    input bit [64:0] d
);
  wire [64:0] value;
  assign value = en ? d : 'z;
endinterface

interface dst_if (
    input bit [64:0] k
);
  wire [64:0] value;
  assign (weak0, weak1) value = k;
endinterface

module t;
  bit en = 1'b1;
  bit on = 1'b1;
  bit [64:0] d = {1'b1, 64'h0123456789abcdef};
  bit [64:0] k = '0;
  src_if src (en, d);
  dst_if dst (k);
  assign dst.value = on ? src.value : 'z;
  initial begin
    #1;
    `checkb(src.value, {1'b1, 64'h0123456789abcdef});
    `checkb(dst.value, {1'b1, 64'h0123456789abcdef});
    force src.value = '0;
    #1;
    `checkb(src.value, 65'b0);
    `checkb(dst.value, 65'b0);
    k = '1;
    force src.value = {1'b1, {32{2'bz0}}};
    #1;
    `checkb(src.value, {1'b1, {32{2'bz0}}});
    `checkb(dst.value, {1'b1, {32{2'b10}}});
    release src.value;
    #1;
    `checkb(dst.value, {1'b1, 64'h0123456789abcdef});
    en = 1'b0;
    #1;
    `checkb(dst.value, {65{1'b1}});
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
