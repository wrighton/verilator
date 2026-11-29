// DESCRIPTION: Verilator: Verilog Test module
//
// A left stream target 'with [...]' unpacks the left bits of a longer value,
// as a fixed-size array of its items does, for each slice size and item width
// (IEEE 1800-2023 11.4.14.3, 11.4.14.4).
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  byte unsigned fb[2];
  byte unsigned db[];
  byte unsigned qb[$];
  byte unsigned xb[4];
  logic [11:0] fw[2];
  logic [11:0] dw[];
  logic [11:0] qw[$];
  logic [11:0] xw[4];
  initial begin
    // verilator lint_off WIDTHTRUNC
    // The left 16 bits, reversed by bytes
    db = new[2];
    {<<8{db with [0:1]}} = 32'h11223344;
    `checkh(db[0], 8'h22);
    `checkh(db[1], 8'h11);
`define ROWS_B(SLICE) \
    {<<SLICE{fb}} = 32'h11223344; \
    db = new[2]; \
    {<<SLICE{db with [0:1]}} = 32'h11223344; \
    `checkh(db[0], fb[0]); `checkh(db[1], fb[1]); \
    qb = '{}; \
    {<<SLICE{qb with [0:1]}} = 32'h11223344; \
    `checkh(qb[0], fb[0]); `checkh(qb[1], fb[1]); \
    xb = '{8'hee, 8'hee, 8'hee, 8'hee}; \
    {<<SLICE{xb with [1:2]}} = 32'h11223344; \
    `checkh(xb[0], 8'hee); `checkh(xb[1], fb[0]); `checkh(xb[2], fb[1]); `checkh(xb[3], 8'hee);
    `ROWS_B(1)
    `ROWS_B(8)
`define ROWS_W(SLICE) \
    {<<SLICE{fw}} = 40'h123456789a; \
    dw = new[2]; \
    {<<SLICE{dw with [0:1]}} = 40'h123456789a; \
    `checkh(dw[0], fw[0]); `checkh(dw[1], fw[1]); \
    qw = '{}; \
    {<<SLICE{qw with [0:1]}} = 40'h123456789a; \
    `checkh(qw[0], fw[0]); `checkh(qw[1], fw[1]); \
    xw = '{12'heee, 12'heee, 12'heee, 12'heee}; \
    {<<SLICE{xw with [1:2]}} = 40'h123456789a; \
    `checkh(xw[0], 12'heee); `checkh(xw[1], fw[0]); `checkh(xw[2], fw[1]); \
    `checkh(xw[3], 12'heee);
    `ROWS_W(1)
    `ROWS_W(8)
    `ROWS_W(12)
    // verilator lint_on WIDTHTRUNC
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
