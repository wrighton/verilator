// DESCRIPTION: Verilator: Verilog Test module
//
// A stream target 'with [...]' unpacks into the items of its range, evaluated
// just before its array is unpacked, growing a dynamic array or queue to hold
// them and leaving the other items unchanged (IEEE 1800-2023 11.4.14.4).
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

module t;
  typedef struct packed {
    logic [3:0] hi;
    logic [3:0] lo;
  } pair_t;
  byte unsigned arr[];
  byte unsigned q[$];
  byte unsigned bq[$:2];
  byte unsigned fa[6];
  byte unsigned fb[2:5];
  pair_t ps[];
  int n;
  byte unsigned hdr;
  initial begin
    // A variable bound, the rest unchanged
    n = 3;
    arr = new[5];
    q = '{8'd1, 8'd2, 8'd3};
    {>>{arr with [0:n-1]}} = q;
    `checkp(arr, "'{'h1, 'h2, 'h3, 'h0, 'h0}");
    // Constant bounds in the middle
    arr = '{9, 9, 9, 9, 9};
    {>>{arr with [1:2]}} = 16'h0a0b;
    `checkp(arr, "'{'h9, 'ha, 'hb, 'h9, 'h9}");
    // Grown to hold a range past the end
    arr = '{7};
    {>>{arr with [2:3]}} = 16'h0102;
    `checkp(arr, "'{'h7, 'h0, 'h1, 'h2}");
    // n = 0 unpacks no item; n = size all of them
    arr = '{1, 2, 3};
    n = 0;
    {>>{arr with [0:n-1]}} = q;
    `checkp(arr, "'{'h1, 'h2, 'h3}");
    n = 3;
    {>>{arr with [0:n-1]}} = 24'h040506;
    `checkp(arr, "'{'h4, 'h5, 'h6}");
    // A queue, by +: and -:
    q = '{};
    {>>{q with [0+:2]}} = 16'hcafe;
    `checkp(q, "'{'hca, 'hfe}");
    {>>{q with [2-:2]}} = 16'h1234;
    `checkp(q, "'{'hca, 'h12, 'h34}");
    // A bounded queue
    bq = '{};
    {>>{bq with [0:1]}} = 16'h0102;
    `checkp(bq, "'{'h1, 'h2}");
    // Fixed-size arrays, of an index range not from 0
    fa = '{0, 0, 0, 0, 0, 0};
    {>>{fa with [2:4]}} = 24'h112233;
    `checkp(fa, "'{'h0, 'h0, 'h11, 'h22, 'h33, 'h0}");
    fb = '{0, 0, 0, 0};
    n = 3;
    {>>{fb with [n+:2]}} = 16'h4455;
    `checkp(fb, "'{'h0, 'h44, 'h55, 'h0}");
    // A right-to-left stream of a slice size
    arr = '{0, 0, 0};
    {<<8{arr with [0:1]}} = 16'h0102;
    `checkp(arr, "'{'h2, 'h1, 'h0}");
    {<<4{arr with [1]}} = 8'hab;
    `checkp(arr, "'{'h2, 'hba, 'h0}");
    // A length unpacked before the array it sizes
    arr = '{};
    {>>{hdr, arr with [0:hdr-1]}} = 32'h03_0a0b0c;
    `checkh(hdr, 8'd3);
    `checkp(arr, "'{'ha, 'hb, 'hc}");
    // A fixed-size operand after, and the rest of the value not taken
    arr = '{0, 0};
    {>>{arr with [0:1], hdr}} = 32'h0506ff_77;
    `checkp(arr, "'{'h5, 'h6}");
    `checkh(hdr, 8'hff);
    // A dynamically sized operand after takes the rest
    arr = '{};
    {>>{hdr, arr with [0:0], q}} = 40'h01_aa_bbccdd;
    `checkh(hdr, 8'h01);
    `checkp(arr, "'{'haa}");
    `checkp(q, "'{'hbb, 'hcc, 'hdd}");
    // A left stream of a longer value, as with a fixed-size array
    // verilator lint_off WIDTHTRUNC
    arr = new[2];
    {<<8{hdr, arr with [0:1]}} = 40'h1122334455;
    `checkh(hdr, 8'h33);
    `checkp(arr, "'{'h22, 'h11}");
    {<<8{arr with [0:1], hdr}} = 40'h1122334455;
    `checkp(arr, "'{'h33, 'h22}");
    `checkh(hdr, 8'h11);
    // verilator lint_on WIDTHTRUNC
    // Packed struct items
    ps = new[2];
    {>>{ps with [0:1]}} = 16'h12_34;
    `checkh(ps[0], 8'h12);
    `checkh(ps[1], 8'h34);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
