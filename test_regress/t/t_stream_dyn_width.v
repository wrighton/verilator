// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The width of a dynamically sized stream, known only at run time, against a fixed-size value. A
// stream target given a source of fewer bits than it needs, even an empty one, is an error (IEEE
// 1800-2023 11.4.14.3), and the source is zero-filled on the right; a longer source gives its
// leftmost bits. A stream source wider than a fixed-size target is an error (11.4.14), and the
// target takes its leftmost bits; a shorter one is zero-filled on the right. Each error is a
// run-time warning, once for each source location.
module t;
  typedef struct {
    byte a;
    byte q[$];
  } sq_t;

  initial begin
    for (int i = 0; i < 3; ++i) begin
      begin
        // Empty source: a warning, and the target is zero
        byte q[$];
        bit [14:0] p15;
        logic [7:0] a2[2];
        q.delete();
        p15 = '1;
        a2 = '{8'hff, 8'hff};
        {>>{p15}} = q;
        `checkh(p15, 15'h0);
        {>>{a2}} = {>>{q}};
        `checkh(a2[0], 8'h0);
        `checkh(a2[1], 8'h0);
      end
      begin
        // Shorter source: a warning, and the source is zero-filled on the right
        byte q[$];
        bit [14:0] p15;
        logic [7:0] a2[2];
        logic [5:0] d3[3:1];
        q = '{8'h12};
        {>>{p15}} = q;
        `checkh(p15, 15'h0900);
        {>>{a2}} = {>>{q}};
        `checkh(a2[0], 8'h12);
        `checkh(a2[1], 8'h0);
        // 18'b000100_100000_000000 unpacked in blocks of 6 from the left, reversed
        {<<6{d3}} = q;
        `checkh(d3[3], 6'h00);
        `checkh(d3[2], 6'h20);
        `checkh(d3[1], 6'h04);
      end
      begin
        // Source of exactly the bits needed: no warning
        bit [4:0] q[$];
        bit [14:0] p15;
        q = '{5'h1, 5'h2, 5'h3};
        {>>{p15}} = q;
        `checkh(p15, 15'b00001_00010_00011);
        {<<5{p15}} = q;
        `checkh(p15, 15'b00011_00010_00001);
      end
      begin
        // Longer source: no warning, and the target takes its leftmost bits
        byte q[$];
        bit [14:0] p15;
        logic [7:0] a2[2];
        q = '{8'h12, 8'h34, 8'h56};
        {>>{p15}} = q;
        `checkh(p15, 15'h091a);
        {>>{a2}} = {>>{q}};
        `checkh(a2[0], 8'h12);
        `checkh(a2[1], 8'h34);
      end
      begin
        // As does a fixed-size source of fewer bits, after the compile-time warning: the source
        // is zero-filled on the right, then unpacked
        logic [11:0] s12;
        logic [7:0] c2[2];
        logic [15:0] p16;
        s12 = 12'habc;
        // verilator lint_off WIDTHEXPAND
        {<<8{c2}} = s12;
        {<<8{p16}} = s12;
        // verilator lint_on WIDTHEXPAND
        `checkh(c2[0], 8'hc0);
        `checkh(c2[1], 8'hab);
        `checkh(p16, 16'hc0ab);
      end
      begin
        // Stream source wider than its target: a warning, and the target takes the leftmost bits
        byte q[$];
        bit [6:0] p7;
        logic [3:0] u3[3];
        q = '{8'hab, 8'hcd};
        p7 = {>>{q}};
        `checkh(p7, 7'h55);
        // 16'hdcba
        p7 = {<<4{q}};
        `checkh(p7, 7'h6e);
        u3 = {>>{q}};
        `checkh(u3[0], 4'ha);
        `checkh(u3[1], 4'hb);
        `checkh(u3[2], 4'hc);
      end
      begin
        // Also of whole elements, and within an element
        int q[$];
        int up3[3];
        bit [23:0] up24[2];
        q = '{1, 2, 3, 4};
        up3 = {>>{q}};
        `checkh(up3[0], 1);
        `checkh(up3[2], 3);
        q = '{32'h11223344, 32'h55667788};
        up24 = {>>{q}};
        `checkh(up24[0], 24'h112233);
        `checkh(up24[1], 24'h445566);
      end
      begin
        // As does a fixed-size stream wider than its target, after the compile-time warning
        logic [15:0] v16;
        bit [6:0] p7;
        logic [3:0] u3[3];
        v16 = 16'habcd;
        // verilator lint_off WIDTHTRUNC
        p7 = {>>{v16}};
        u3 = {>>{v16}};
        // verilator lint_on WIDTHTRUNC
        `checkh(p7, 7'h55);
        `checkh(u3[0], 4'ha);
        `checkh(u3[2], 4'hc);
      end
      begin
        // Stream source of exactly the bits of its target, shorter, or empty: no warning, and a
        // shorter one is zero-filled on the right
        byte q[$];
        bit [15:0] p16;
        bit [22:0] p23;
        logic [7:0] a3[3];
        q = '{8'hab, 8'hcd};
        p16 = {>>{q}};
        `checkh(p16, 16'habcd);
        p23 = {>>{q}};
        `checkh(p23, 23'h55e680);
        a3 = {>>{q}};
        `checkh(a3[0], 8'hab);
        `checkh(a3[1], 8'hcd);
        `checkh(a3[2], 8'h0);
        q.delete();
        p23 = '1;
        p23 = {>>{q}};
        `checkh(p23, 23'h0);
      end
      begin
        // Stream source into a dynamically sized target: as many elements as cover it, the last
        // zero-filled on the right, with no warning (11.4.14)
        byte q8[$];
        byte d8[];
        logic [11:0] x12;
        bit sb[$];
        x12 = 12'habc;
        q8 = {>>{x12}};
        `checkh(q8.size(), 2);
        `checkh(q8[0], 8'hab);
        `checkh(q8[1], 8'hc0);
        sb = {>>{x12}};
        d8 = {>>{sb}};
        `checkh(d8.size(), 2);
        `checkh(d8[0], 8'hab);
        `checkh(d8[1], 8'hc0);
      end
      begin
        // A queue of queues streams all the bits of its inner queues, of any sizes
        byte qq[$][$];
        byte q[$];
        bit [23:0] f24;
        bit [31:0] f32;
        bit [39:0] f40;
        qq = '{'{8'h1, 8'h2, 8'h3}, '{8'h4}};
        q = {>>{qq}};
        `checkh(q.size(), 4);
        `checkh(q[0], 8'h1);
        `checkh(q[3], 8'h4);
        q = {<<8{qq}};
        `checkh(q[0], 8'h4);
        `checkh(q[3], 8'h1);
        f24 = {>>{qq}};
        `checkh(f24, 24'h010203);
        f32 = {<<8{qq}};
        `checkh(f32, 32'h04030201);
        f40 = {>>{qq}};
        `checkh(f40, 40'h0102030400);
      end
      begin
        // As does a queue of structures with a queue member
        sq_t sqs[$];
        sq_t s;
        byte q[$];
        bit [23:0] f24;
        sqs.delete();
        s.a = 8'h1;
        s.q = '{8'h2, 8'h3};
        sqs.push_back(s);
        s.a = 8'h4;
        s.q.delete();
        sqs.push_back(s);
        q = {>>{sqs}};
        `checkh(q.size(), 4);
        `checkh(q[1], 8'h2);
        `checkh(q[3], 8'h4);
        q = {<<8{sqs}};
        `checkh(q[0], 8'h4);
        `checkh(q[3], 8'h1);
        f24 = {>>{sqs}};
        `checkh(f24, 24'h010203);
      end
      begin
        // A target of the same nested type unpacks the stream greedily, as through a packed value:
        // its first element takes all of it, also within a bound of one element
        byte src[$][$];
        byte dst[$][$];
        byte bnd[$:0][$];
        byte ctl[$][$];
        logic [31:0] p;
        src = '{'{8'h12, 8'h34}, '{8'h56, 8'h78}};
        p = {>>{src}};
        {>>{ctl}} = p;
        `checkh(ctl.size(), 1);
        `checkh(ctl[0].size(), 4);
        {>>{dst}} = {>>{src}};
        `checkh(dst.size(), 1);
        `checkh(dst[0].size(), 4);
        `checkh(dst[0][2], 8'h56);
        `checkh(dst[0][3], 8'h78);
        dst = {>>{src}};
        `checkh(dst.size(), 1);
        `checkh(dst[0].size(), 4);
        {>>{bnd}} = {>>{src}};
        `checkh(bnd.size(), 1);
        `checkh(bnd[0].size(), 4);
        `checkh(bnd[0][3], 8'h78);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
