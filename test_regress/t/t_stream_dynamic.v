// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv) do begin string gotv_s, expv_s; gotv_s = $sformatf("%p", gotv); expv_s = $sformatf("%p", expv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
`define checks(gotv,expv) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv)); `stop; end end while(0);
// verilog_format: on

typedef enum bit [5:0] {
  A = 6'b111000,
  B = 6,
  b111111
} enum_t;

module t;
  int big = 32'sh7fff_ffff;
  longint wide = 64'sh1_0000_0000;
  task test1;
    bit arr[];
    bit exp_arr[];
    bit [1:0] arr2[$];
    bit [1:0] exp_arr2[$];
    bit [5:0] arr6[$];
    bit [5:0] exp_arr6[$];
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
    exp_arr = '{'h1, 'h1, 'h1, 'h0, 'h0, 'h0};
    `checkp(arr, exp_arr);
    ans = {>>bit{arr}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({>>bit{arr}});
    `checkh(ans_enum, bit6);

    {<<bit{arr}} = bit6;
    exp_arr = '{'h0, 'h0, 'h0, 'h1, 'h1, 'h1};
    `checkp(arr, exp_arr);

    ans = {<<bit{arr}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({<<bit{arr}});
    `checkh(ans_enum, bit6);

`ifdef VERILATOR
    // This set flags errors on other simulators
    {>>bit[1:0] {arr2}} = bit6;
    exp_arr2 = '{'h3, 'h2, 'h0};
    `checkp(arr2, exp_arr2);

    ans = {>>bit[1:0] {arr2}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({>>bit[1:0] {arr2}});
    `checkh(ans_enum, bit6);

    {<<bit[1:0] {arr2}} = bit6;
    exp_arr2 = '{'h0, 'h2, 'h3};
    `checkp(arr2, exp_arr2);

    ans = {<<bit[1:0] {arr2}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({<<bit[1:0] {arr2}});
    `checkh(ans_enum, bit6);

    {>>bit[5:0] {arr6}} = bit6;
    exp_arr6 = '{'h38};
    `checkp(arr6, exp_arr6);

    ans = {>>bit[5:0] {arr6}};
    `checkh(ans, bit6);

    ans_enum = enum_t'({>>bit[5:0] {arr6}});
    `checkh(ans_enum, bit6);

    {<<bit[5:0] {arr6}} = bit6;
    exp_arr6 = '{'h38};
    `checkp(arr6, exp_arr6);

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

  task test4;
    // Packed streams into dynamically sized arrays
    logic [7:0] a;
    logic [15:0] b;
    logic [39:0] w40;
    logic [79:0] w80;
    logic [39:0] s40;
    logic [79:0] s80;
    byte dyn8[];
    byte q8[$];
    logic [11:0] dyn12[];
    logic [69:0] q70[$];

    a = 8'($urandom);
    b = 16'($urandom);
    w40 = {8'($urandom), 32'($urandom)};
    w80 = {16'($urandom), 32'($urandom), 32'($urandom)};

    dyn8 = {>>{a, b}};
    `checkh(dyn8.size(), 3);
    `checkh(dyn8[0], a);
    `checkh(dyn8[1], b[15:8]);
    `checkh(dyn8[2], b[7:0]);
    dyn8 = {<<8{a, b}};
    `checkh(dyn8.size(), 3);
    `checkh(dyn8[0], b[7:0]);
    `checkh(dyn8[1], b[15:8]);
    `checkh(dyn8[2], a);
    dyn8 = {>>{8'h12, 16'h3456}};
    `checks(dyn8, "'{'h12, 'h34, 'h56}");

    q8 = {>>{b}};
    `checkh(q8.size(), 2);
    `checkh(q8[0], b[15:8]);
    `checkh(q8[1], b[7:0]);
    q8 = {<<8{w40}};
    `checkh(q8.size(), 5);
    `checkh(q8[0], w40[7:0]);
    `checkh(q8[4], w40[39:32]);
    q8 = {>>{w80}};
    `checkh(q8.size(), 10);
    `checkh(q8[0], w80[79:72]);
    `checkh(q8[9], w80[7:0]);

    // Zero-filled on the right to a whole number of elements
    dyn12 = {>>{w40}};
    `checkh(dyn12.size(), 4);
    `checkh(dyn12[0], w40[39:28]);
    `checkh(dyn12[1], w40[27:16]);
    `checkh(dyn12[3], {w40[3:0], 8'h0});
    s40 = {<<3{w40}};
    dyn12 = {<<3{w40}};
    `checkh(dyn12.size(), 4);
    `checkh(dyn12[0], s40[39:28]);
    `checkh(dyn12[1], s40[27:16]);
    `checkh(dyn12[3], {s40[3:0], 8'h0});
    q8 = {<<3{w40}};
    `checkh(q8.size(), 5);
    `checkh(q8[0], s40[39:32]);
    `checkh(q8[4], s40[7:0]);
    q70 = {>>{w80}};
    `checkh(q70.size(), 2);
    `checkh(q70[0], w80[79:10]);
    `checkh(q70[1], {w80[9:0], 60'h0});
    s80 = {<<5{w80}};
    q70 = {<<5{w80}};
    `checkh(q70.size(), 2);
    `checkh(q70[0], s80[79:10]);
    `checkh(q70[1], {s80[9:0], 60'h0});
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
    bit [23:0] up24[2];

    q.push_back(1);
    q.push_back(2);
    q.push_back(3);
    up3 = {>>{q}};
    `checks(up3, "'{'h1, 'h2, 'h3}");
    // A narrower stream is zero-filled on the right
    up4 = '{9, 9, 9, 9};
    up4 = {>>{q}};
    `checks(up4, "'{'h1, 'h2, 'h3, 'h0}");
    up3 = {<<8{q}};
    `checks(up3, "'{'h3000000, 'h2000000, 'h1000000}");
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

    // A longer stream is truncated on the right, also within an element
    q.push_back(4);
    up3 = {>>{q}};
    `checks(up3, "'{'h1, 'h2, 'h3}");
    q = '{32'h11223344, 32'h55667788};
    up24 = {>>{q}};
    `checkh(up24[0], 24'h112233);
    `checkh(up24[1], 24'h445566);
  endtask

  typedef logic [7:0] byte_t;
  task test6;
    byte_t tq[$];
    int dyn32[];
    byte dyn8[];
    byte q8[$];
    logic [99:0] q100[$];
    logic [31:0] a;
    logic [31:0] b;
    byte c;
    byte d;
    logic [11:0] w12;
    logic [99:0] w100;

    // Unpacking a dynamic array or queue into a concatenation
    dyn32 = '{32'h11223344, 32'h55667788};
    {>>{a, b}} = dyn32;
    `checkh(a, 32'h11223344);
    `checkh(b, 32'h55667788);
    dyn8 = '{8'h11, 8'h22};
    {>>{c, d}} = dyn8;
    `checkh(c, 8'h11);
    `checkh(d, 8'h22);
    q8 = '{8'h11, 8'h22, 8'h33, 8'h44, 8'h55, 8'h66, 8'h77, 8'h88};
    {>>{a, b}} = q8;
    `checkh(a, 32'h11223344);
    `checkh(b, 32'h55667788);
    tq = '{8'h5a, 8'ha5};
    {>>{c, d}} = tq;
    `checkh(c, 8'h5a);
    `checkh(d, 8'ha5);

    // Bits beyond the target are ignored
    q8 = '{8'h33, 8'h44, 8'h55};
    {>>{c, d}} = q8;
    `checkh(c, 8'h33);
    `checkh(d, 8'h44);
    {>>{w12}} = q8;
    `checkh(w12, 12'h334);
    q8 = '{8'h11, 8'h22, 8'h33, 8'h44, 8'h55, 8'h66, 8'h77, 8'h88, 8'h99, 8'haa, 8'hbb, 8'hcc,
           8'hdd, 8'hee};
    {>>{w100}} = q8;
    `checkh(w100, 100'h112233445566778899aabbccd);
    q100 = '{100'h123456789abcdef0123456789, 100'hfedcba9876543210fedcba987};
    {>>{a}} = q100;
    `checkh(a, 32'h12345678);
    {>>{a, w100}} = q100;
    `checkh(a, 32'h12345678);
    `checkh(w100, 100'h9abcdef0123456789fedcba98);
  endtask

  // A fixed-size unpacked array streamed into a dynamic array or queue
  typedef struct {
    logic [3:0] x;
    logic [2:0] y;
  } ustr_t;
  typedef logic [6:0] elem7_t;
  task test7;
    logic [7:0] arr[4];
    logic [7:0] arr2[2][2];
    logic [10:0] arr11[3:1];
    ustr_t sarr[2];
    elem7_t earr[3:1];
    elem7_t eq7[$];
    elem7_t edyn7[];
    logic [7:0] q8[$];
    logic [7:0] dyn8[];
    logic [15:0] q16[$];

    arr = '{8'h11, 8'h22, 8'h33, 8'h44};
    q8 = {>>{arr}};
    `checks(q8, "'{'h11, 'h22, 'h33, 'h44}");
    q8 = {>>8{arr}};
    `checks(q8, "'{'h11, 'h22, 'h33, 'h44}");
    dyn8 = {>>{arr}};
    `checks(dyn8, "'{'h11, 'h22, 'h33, 'h44}");
    q8 = {<<8{arr}};
    `checks(q8, "'{'h44, 'h33, 'h22, 'h11}");
    dyn8 = {<<16{arr}};
    `checks(dyn8, "'{'h33, 'h44, 'h11, 'h22}");
    arr2 = '{'{8'h55, 8'h66}, '{8'h77, 8'h88}};
    q8 = {>>{arr2}};
    `checks(q8, "'{'h55, 'h66, 'h77, 'h88}");
    // Zero-filled on the right to a whole number of elements
    arr11 = '{11'h5bc, 11'h7ef, 11'h123};
    q16 = {>>{arr11}};
    `checks(q16, "'{'hb79f, 'hbc91, 'h8000}");
    sarr = '{'{4'h9, 3'h5}, '{4'hb, 3'h2}};
    q8 = {>>{sarr}};
    `checks(q8, "'{'h9b, 'h68}");
    earr = '{7'h11, 7'h22, 7'h33};
    eq7 = {>>{earr}};
    `checks(eq7, "'{'h11, 'h22, 'h33}");
    edyn7 = {<<7{earr}};
    `checks(edyn7, "'{'h33, 'h22, 'h11}");
  endtask

  task test8;
    // Items of unpacked arrays selected by with[]
    byte unsigned data[];
    byte unsigned q[$];
    byte unsigned f[4];
    byte unsigned fd[3:0];
    int unsigned n;
    bit [15:0] p16;
    bit [7:0] p8;
    data = '{8'h11, 8'h22, 8'h33, 8'h44};
    q = '{8'h55, 8'h66, 8'h77};
    f = '{8'h01, 8'h02, 8'h03, 8'h04};
    n = 2;
    data = {>>{data with [0:n-1]}};
    `checkh(data.size(), 2);
    `checkh(data[0], 8'h11);
    `checkh(data[1], 8'h22);
    p16 = {>>{q with [n-1+:2]}};
    `checkh(p16, 16'h6677);
    p16 = {<<8{q with [n-:2]}};
    `checkh(p16, 16'h7766);
    p8 = {>>{f with [n]}};
    `checkh(p8, 8'h03);
    p16 = {>>{f with [1:2]}};
    `checkh(p16, 16'h0203);
    // As the matching slice of a descending array
    fd = '{8'h04, 8'h03, 8'h02, 8'h01};
    p16 = {>>{fd with [2:1]}};
    `checkh(p16, 16'h0302);
    // At a runtime position
    for (int i = 0; i < 2; ++i) begin
      p16 = {>>{fd with [n - i -: 2]}};
      `checkh(p16, i == 0 ? 16'h0302 : 16'h0201);
    end
    // A range past the end of the array streams it, then the default value for the items it lacks
    q = '{8'h11, 8'h22};
    data = {>>{q with [0:3]}};
    `checks(data, "'{'h11, 'h22, 'h0, 'h0}");
    data = {>>{q with [$-3:$]}};
    `checks(data, "'{'h0, 'h0, 'h11, 'h22}");
    data = {>>{q with [-1:$]}};
    `checks(data, "'{'h0, 'h11, 'h22}");
    data = {>>{q with [0:$-(-2)]}};
    `checks(data, "'{'h11, 'h22, 'h0, 'h0}");
    data = {>>{q with [big+:2]}};
    `checks(data, "'{'h0, 'h0}");
    data = {>>{q with [big-1+:2]}};
    `checks(data, "'{'h0, 'h0}");
    data = {>>{q with [wide+:2]}};
    `checks(data, "'{'h0, 'h0}");
    data = {>>{q with [64'sh1_0000_0000:64'sh1_0000_0001]}};
    `checks(data, "'{'h0, 'h0}");
    // A range with an unknown position selects no element
    data = {>>{q with [4'bx000:$]}};
    `checks(data, "'{}");
    // verilator lint_off WIDTHEXPAND
    data = {>>{q with [$:$-4'bx001]}};
    // verilator lint_on WIDTHEXPAND
    `checks(data, "'{}");
    // Too large to read padded, so the whole array
    data = {>>{q with [0:64'sh1_0000_0000]}};
    `checks(data, "'{'h11, 'h22}");
    data = {>>{q with [0:wide]}};
    `checks(data, "'{'h11, 'h22}");
    // Also with positions known only at runtime
    data = {>>{q with [0:n+3]}};
    `checks(data, "'{'h11, 'h22, 'h0, 'h0, 'h0, 'h0}");
    data = {>>{q with [n-1+:3]}};
    `checks(data, "'{'h22, 'h0, 'h0}");
    data = {>>{q with [n:n]}};
    `checks(data, "'{'h0}");
    data = {>>{q with [n+1:n+1]}};
    `checks(data, "'{'h0}");
    data = {>>{q with [n-1:n]}};
    `checks(data, "'{'h22, 'h0}");
    data = {>>{q with [2:2]}};
    `checks(data, "'{'h0}");
    data = {>>{q with [n:n-1]}};
    `checks(data, "'{}");
    // A width known only at runtime, as a packet's length
    data = {>>{q with [0+:n]}};
    `checks(data, "'{'h11, 'h22}");
    data = {>>{q with [1+:n]}};
    `checks(data, "'{'h22, 'h0}");
    data = {>>{q with [n-:n+1]}};
    `checks(data, "'{'h11, 'h22, 'h0}");
    q = {>>{data with [n-1+:n]}};
    `checks(q, "'{'h22, 'h0}");
    // A dynamic array streamed into a queue
    data = '{8'ha3, 8'hc5};
    q = {>>{data}};
    `checks(q, "'{'ha3, 'hc5}");
    q = {>>{data with [n:n]}};
    `checks(q, "'{'h0}");
    q = {>>{data with [n-1:n]}};
    `checks(q, "'{'hc5, 'h0}");
    data = '{8'h11, 8'h22, 8'h33};
    data = {>>{data with [1:5]}};
    `checks(data, "'{'h22, 'h33, 'h0, 'h0, 'h0}");
    begin
      // Not limited by the bound of the queue
      byte unsigned bq[$:3];
      bq = '{8'h11, 8'h22};
      data = {>>{bq with [0:5]}};
      `checks(data, "'{'h11, 'h22, 'h0, 'h0, 'h0, 'h0}");
    end
  endtask

  task test9;
    // Queues and dynamic arrays of queues or dynamic arrays stream their elements in order
    bit [7:0] dd[][];
    byte unsigned qq[$][$];
    logic [3:0] q3[$][][$];
    bit [7:0] data[];
    bit [7:0] q[$];
    bit [23:0] p24;
    bit [11:0] p12;
    dd = new[2];
    dd[0] = '{8'h01, 8'h02};
    dd[1] = '{8'h03};
    data = {>>{dd}};
    `checks(data, "'{'h1, 'h2, 'h3}");
    q = {<<8{dd}};
    `checks(q, "'{'h3, 'h2, 'h1}");
    p24 = {>>{dd}};
    `checkh(p24, 24'h010203);
    qq.push_back('{8'haa});
    qq.push_back('{});
    qq.push_back('{8'hbb, 8'hcc});
    data = {>>{qq}};
    `checks(data, "'{'haa, 'hbb, 'hcc}");
    q3 = '{'{'{4'h1, 4'h2}}, '{'{4'h3}}};
    p12 = {>>{q3}};
    `checkh(p12, 12'h123);
    dd.delete();
    data = {>>{dd}};
    `checks(data, "'{}");
  endtask

  initial begin
    test1();
    test2();
    test3();
    test4();
    test5();
    test6();
    test7();
    test8();
    test9();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
