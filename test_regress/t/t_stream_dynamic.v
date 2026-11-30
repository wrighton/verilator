// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

typedef enum bit [5:0] {
  A = 6'b111000,
  B = 6,
  b111111
} enum_t;

module t;
  task test1;
    bit arr[];
    bit [1:0] arr2[$];
    bit [5:0] arr6[$];
    bit [5:0] bit6;
    bit [5:0] ans;
    bit [3:0] arr4[];
    bit [7:0] arr8[];
    bit [63:0] arr64[];
    bit [159:0] arr160[];
    bit [63:0] bit64;
    bit [99:0] bit100;
    bit [319:0] bit320;
    enum_t ans_enum;

    bit6 = 6'b111000;
    arr4 = '{25{4'b1000}};
    arr8 = '{8{8'b00110011}};
    arr64 = '{5{64'h0123456789abcdef}};
    arr160 = '{2{160'h0123456789abcdef0123456789abcdef01234567}};

    {>>bit{arr}} = bit6;
    `checkp(arr, "'{'h1, 'h1, 'h1, 'h0, 'h0, 'h0}");
    ans = {>>bit{arr}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({>>bit{arr}});
    `checkh(ans_enum, bit6);

    {<<bit{arr}} = bit6;
    `checkp(arr, "'{'h0, 'h0, 'h0, 'h1, 'h1, 'h1}");

    ans = {<<bit{arr}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({<<bit{arr}});
    `checkh(ans_enum, bit6);

`ifdef VERILATOR
    // This set flags errors on other simulators
    {>>bit[1:0] {arr2}} = bit6;
    `checkp(arr2, "'{'h3, 'h2, 'h0}");

    ans = {>>bit[1:0] {arr2}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({>>bit[1:0] {arr2}});
    `checkh(ans_enum, bit6);

    {<<bit[1:0] {arr2}} = bit6;
    `checkp(arr2, "'{'h0, 'h2, 'h3}");

    ans = {<<bit[1:0] {arr2}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({<<bit[1:0] {arr2}});
    `checkh(ans_enum, bit6);

    {>>bit[5:0] {arr6}} = bit6;
    `checkp(arr6, "'{'h38}");

    ans = {>>bit[5:0] {arr6}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({>>bit[5:0] {arr6}});
    `checkh(ans_enum, bit6);

    {<<bit[5:0] {arr6}} = bit6;
    `checkp(arr6, "'{'h38}");

    ans = {<<bit[5:0] {arr6}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({<<bit[5:0] {arr6}});
    `checkh(ans_enum, bit6);
`endif

    bit64 = {>>bit{arr8}};
    `checkh(bit64[7:0], 8'b00110011);
    bit64 = {<<bit{arr8}};
    `checkh(bit64[7:0], 8'b11001100);

    {>>bit{arr8}} = bit64;
    `checkh(arr8[0], 8'b11001100);
    {<<bit{arr8}} = bit64;
    `checkh(arr8[0], 8'b00110011);

    bit100 = {>>bit{arr4}};
    `checkh(bit100[3:0], 4'b1000);
    bit100 = {<<bit{arr4}};
    `checkh(bit100[3:0], 4'b0001);

    {>>bit{arr4}} = bit100;
    `checkh(arr4[0], 4'b0001);
    {<<bit{arr4}} = bit100;
    `checkh(arr4[0], 4'b1000);

    bit320 = {>>byte{arr64}};
    `checkh(bit320[63:0], 64'h0123456789abcdef);
    bit320 = {<<byte{arr64}};
    `checkh(bit320[63:0], 64'hefcdab8967452301);

    {>>byte{arr64}} = bit320;
    `checkh(arr64[0], 64'hefcdab8967452301);
    {<<byte{arr64}} = bit320;
    `checkh(arr64[0], 64'h0123456789abcdef);

    {>>bit{arr64}} = bit64;
    `checkh(arr64[0], 64'hcccccccccccccccc);
    {<<bit{arr64}} = bit64;
    `checkh(arr64[0], 64'h3333333333333333);

    bit64 = {>>bit{arr64}};
    `checkh(bit64, 64'h3333333333333333);
    bit64 = {<<bit{arr64}};
    `checkh(bit64, 64'hcccccccccccccccc);

    bit320 = {>>byte{arr160}};
    `checkh(bit320[159:0], 160'h0123456789abcdef0123456789abcdef01234567);
    bit320 = {<<byte{arr160}};
    `checkh(bit320[159:0], 160'h67452301efcdab8967452301efcdab8967452301);

    {>>byte{arr160}} = bit320;
    `checkh(arr160[0], 160'h67452301efcdab8967452301efcdab8967452301);
    {<<byte{arr160}} = bit320;
    `checkh(arr160[0], 160'h0123456789abcdef0123456789abcdef01234567);
  endtask

  task test2;
    byte unpack[8];  // [0] is left-most for purposes of streaming
    bit [63:0] bits;  // [63] is left-most for purposes of streaming
    longint word;  // [63] is left-most for purposes of streaming

    // Using packed bits
    $display("Test2");
    bits = {8'hfa, 8'hde, 8'hca, 8'hfe, 8'hde, 8'had, 8'hbe, 8'hef};
    word = {>>{bits}};
    `checkh(word, 64'hfadecafedeadbeef);
    word = {<<8{bits}};
    `checkh(word, 64'hefbeaddefecadefa);

    // Using byte unpacked array
    unpack = '{8'hfa, 8'hde, 8'hca, 8'hfe, 8'hde, 8'had, 8'hbe, 8'hef};
    `checkh(unpack[0], 8'hfa);
    `checkh(unpack[7], 8'hef);
    word = {>>{unpack}};
    `checkh(word, 64'hfadecafedeadbeef);
    word = {<<8{unpack}};
    `checkh(word, 64'hefbeaddefecadefa);
  endtask

  task test3;
    byte dyn8[];  // [0] is left-most for purposes of streaming
    longint word;  // [63] is left-most for purposes of streaming
    // verilator lint_off ASCRANGE
    bit [0:63] rbits;  // [63] is still left-most for purposes of streaming
    // verilator lint_on ASCRANGE

    // Using byte dynamic array
    dyn8 = new[8] ('{8'hfa, 8'hde, 8'hca, 8'hfe, 8'hde, 8'had, 8'hbe, 8'hef});
    `checkh(dyn8[0], 8'hfa);
    `checkh(dyn8[7], 8'hef);
    word = {>>{dyn8}};
    `checkh(word, 64'hfadecafedeadbeef);
    word = {<<1{dyn8}};
    `checkh(word, 64'hf77db57b7f537b5f);
    word = {<<8{dyn8}};
    `checkh(word, 64'hefbeaddefecadefa);

    rbits = {>>{dyn8}};
    `checkh(rbits, 64'hfadecafedeadbeef);
    rbits = {<<1{dyn8}};
    `checkh(rbits, 64'hf77db57b7f537b5f);
    rbits = {<<8{dyn8}};
    `checkh(rbits, 64'hefbeaddefecadefa);
  endtask

  // Dynamically sized operand into fixed-size unpacked arrays
  task test5;
    int q[$];
    byte dyn8[];
    int up3[3];
    int up4[4];
    int desc[4:2];
    int asc[1:3];
    bit [14:0] up15[2];
    bit [94:0] up95[2];

    q.push_back(1);
    q.push_back(2);
    q.push_back(3);
    up3 = {>>{q}};
    `checkp(up3, "'{'h1, 'h2, 'h3}");
    // A narrower stream is zero-filled on the right
    up4 = '{9, 9, 9, 9};
    up4 = {>>{q}};
    `checkp(up4, "'{'h1, 'h2, 'h3, 'h0}");
    up3 = {<<8{q}};
    `checkp(up3, "'{'h3000000, 'h2000000, 'h1000000}");
    desc = {>>{q}};
    `checkh(desc[4], 1);
    `checkh(desc[3], 2);
    `checkh(desc[2], 3);
    asc = {<<{q}};
    `checkh(asc[1], 32'hc0000000);
    `checkh(asc[2], 32'h40000000);
    `checkh(asc[3], 32'h80000000);
    up95 = '{'1, '1};
    up95 = {>>{q}};
    `checkh(up95[0], 95'h0_80000001_00000001);
    `checkh(up95[1], 95'h40000000_00000000_00000000);

    dyn8 = new[3] ('{8'h12, 8'h34, 8'h56});
    up15 = {>>{dyn8}};
    `checkh(up15[0], 15'h091a);
    `checkh(up15[1], 15'h1580);

    // Also into a multidimensional array, left to right in every dimension
    begin
      int md[2][1:3];
      q = '{1, 2, 3, 4, 5, 6};
      md = {>>{q}};
      `checkh(md[0][1], 1);
      `checkh(md[0][3], 3);
      `checkh(md[1][1], 4);
      `checkh(md[1][3], 6);
    end

    begin
      // A stream target narrower than an element takes the leftmost bits of the first one
      bit [69:0] q70[$];
      bit [31:0] b32;
      q70.push_back(70'h2a_1234_5678_9abc_def0);
      {>>{b32}} = q70;
      `checkh(b32, 32'ha848d159);
    end
    begin
      // Elements that are unpacked structures or arrays, filled whole from a variable or a
      // constant
      typedef struct {
        logic [3:0] a;
        logic [3:0] b;
      } us_t;
      typedef logic [7:0] b2_t[2];
      us_t uq[$];
      us_t ud[];
      b2_t bq[$];
      logic [31:0] v;
      v = 32'h1122_3344;
      uq = {>>{v}};
      `checkh(uq.size(), 4);
      `checkh({uq[0].a, uq[0].b, uq[3].a, uq[3].b}, 16'h1144);
      ud = {<<8{v[23:0]}};
      `checkh(ud.size(), 3);
      `checkh({ud[0].a, ud[0].b, ud[2].a, ud[2].b}, 16'h4422);
      bq = {>>{32'h1122_3344}};
      `checkh(bq.size(), 2);
      `checkh({bq[0][0], bq[0][1], bq[1][0], bq[1][1]}, 32'h1122_3344);
      bq = {<<8{24'h11_2233}};
      `checkh(bq.size(), 2);
      `checkh({bq[0][0], bq[0][1], bq[1][0], bq[1][1]}, 32'h3322_1100);
    end
    begin
      // An empty source streams no bits, so a target of any width is zero-filled
      byte q[$];
      byte d[];
      int iq[$];
      bit [3:0] a;
      bit [3:0] b;
      byte one[1];
      q.delete();
      d = new[0];
      a = 4'hf;
      b = 4'hf;
      a = {>>{q}};
      b = {<<3{d}};
      one = {>>{iq}};
      `checkh(a, 4'h0);
      `checkh(b, 4'h0);
      `checkh(one[0], 8'h0);
    end
    begin
      // Elements that are dynamically sized take the rest of the stream, so the first one takes
      // all of it
      typedef struct {
        byte a;
        byte q[$];
      } sq_t;
      byte qq[$][$];
      byte qd[$][];
      byte dq[][$];
      sq_t sq[$];
      logic [31:0] v;
      logic [31:0] r;
      v = 32'h1122_3344;
      {>>{qq}} = v;
      `checkh(qq.size(), 1);
      `checkh(qq[0].size(), 4);
      r = {>>{qq}};
      `checkh(r, v);
      {>>{qd}} = v;
      `checkh(qd.size(), 1);
      r = {>>{qd}};
      `checkh(r, v);
      {>>{dq}} = v;
      `checkh(dq.size(), 1);
      r = {>>{dq}};
      `checkh(r, v);
      sq = {>>{v}};
      `checkh(sq.size(), 1);
      `checkh(sq[0].a, 8'h11);
      `checkh(sq[0].q.size(), 3);
      `checkh(sq[0].q[2], 8'h44);
    end
    begin
      // A stream target given a stream of a dynamically sized value, or the value itself
      byte q[$];
      byte r[$];
      byte qq[$][$];
      bit [2:0] d3[];
      logic [15:0] p16;
      logic [7:0] a3[3];
      q = '{8'h12, 8'h34, 8'h56};
      {>>{r}} = {>>{q}};
      `checkh(r.size(), 3);
      `checkh(r[0], 8'h12);
      `checkh(r[2], 8'h56);
      {>>{r}} = {<<8{q}};
      `checkh(r[0], 8'h56);
      `checkh(r[2], 8'h12);
      {<<8{r}} = {<<4{q}};
      `checkh(r[0], 8'h21);
      `checkh(r[2], 8'h65);
      {>>{qq}} = {>>{q}};
      `checkh(qq.size(), 1);
      `checkh(qq[0].size(), 3);
      `checkh(qq[0][0], 8'h12);
      `checkh(qq[0][2], 8'h56);
      {<<8{qq}} = {>>{q}};
      `checkh(qq[0][0], 8'h56);
      `checkh(qq[0][2], 8'h12);
      {>>{qq}} = q;
      `checkh(qq[0][1], 8'h34);
      {>>{qq}} = 24'habcdef;
      `checkh(qq[0].size(), 3);
      `checkh(qq[0][0], 8'hab);
      // 24'b000100100011010001010110 unpacked in blocks of 3 from the left, reversed
      {<<3{d3}} = {>>{q}};
      `checkh(d3.size(), 8);
      `checkh(d3[0], 3'b110);
      `checkh(d3[7], 3'b000);
      {>>{p16}} = {<<8{q}};
      `checkh(p16, 16'h5634);
      {<<8{a3}} = {>>{q}};
      `checkh(a3[0], 8'h56);
      `checkh(a3[2], 8'h12);
    end
    begin
      // A cast of a stream of a queue or dynamic array to a queue type, of other elements
      typedef int int_q_t[$];
      shortint short_d[];
      shortint short_q[$];
      int int_r[$];
      short_d = '{16'h1111, 16'h2222, 16'h3333, 16'h4444};
      short_q = '{16'h1111, 16'h2222, 16'h3333, 16'h4444};
      int_r = int_q_t'({<<16{short_d}});
      `checkh(int_r.size(), 2);
      `checkh(int_r[0], 32'h44443333);
      `checkh(int_r[1], 32'h22221111);
      int_r = int_q_t'({<<16{short_q}});
      `checkh(int_r[0], 32'h44443333);
      int_r = int_q_t'({>>{short_d}});
      `checkh(int_r[0], 32'h11112222);
      `checkh(int_r[1], 32'h33334444);
    end
    begin
      // A stream of a queue into a concatenation, also of an array element
      byte q8[$];
      bit [8:0] a;
      bit [14:0] b;
      bit [14:0] u2[2];
      q8 = '{8'h12, 8'h34, 8'h56};
      {a, b} = {>>{q8}};
      `checkh(a, 9'h024);
      `checkh(b, 15'h3456);
      {a, b} = {<<8{q8}};
      `checkh(a, 9'h0ac);
      `checkh(b, 15'h3412);
      {a, u2[1]} = {>>{q8}};
      `checkh(a, 9'h024);
      `checkh(u2[1], 15'h3456);
    end
    begin
      // A slice of 2**31 bits or more is one block, re-ordering nothing
      shortint short_q[$];
      int int_r[$];
      logic [63:0] din;
      logic [99:0] d100;
      short_q = '{16'h1111, 16'h2222, 16'h3333, 16'h4444};
      int_r = {<<32'h8000_0000{short_q}};
      `checkh(int_r.size(), 2);
      `checkh(int_r[0], 32'h11112222);
      `checkh(int_r[1], 32'h33334444);
      din = {>>{short_q}};
      d100 = {<<32'h8000_0000{din[35:0], din}};
      `checkh(d100, {36'h233334444, 64'h1111222233334444});
    end
  endtask

  initial begin
    test1();
    test2();
    test3();
    test5();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
