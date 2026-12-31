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
  B = 6'b111111
} enum_t;

// TODO clean up test.
// *Important* do not add to this test, it consists of constructs that not all simulators agree on,
// with simulator-specific mixes of different-value returns and syntax errors

module t;
  initial begin
    typedef bit [5:0] bit6_t;
    typedef bit bit6_unpacked_t[6];
    automatic bit6_unpacked_t arr;
    automatic int exp_arr[$];
    automatic bit [1:0] arr2[3];
    automatic bit6_t arr6[1];
    automatic bit6_t [0:0] parr6;
    automatic bit6_t bit6 = 6'b111000;
    automatic bit [5:0] ans;
    automatic bit [2:0][1:0] ans_packed;
    automatic enum_t ans_enum;
    automatic logic [1:0] a[3] = {1, 0, 3};
    automatic logic [1:0] b[3] = {1, 2, 0};
    automatic logic c[4] = {1, 1, 0, 0};
    automatic logic [15:0] d;
    automatic logic [3:0] e[2];
    automatic logic f[8];
    automatic logic [1:0][7:0] g;
    automatic logic [1:0][1:0][3:0] h;
    automatic byte i[];
    automatic longint j;
    automatic int k;
    automatic int l[];
    automatic logic [127:0] m;
    automatic longint n[];
    automatic logic [255:0] o;
    automatic logic [127:0] p[];

    {>>bit{arr}} = bit6;
    exp_arr = '{'h1, 'h1, 'h1, 'h0, 'h0, 'h0};
    `checkp(arr, exp_arr);

    arr = {>>bit{bit6}};
    exp_arr = '{'h1, 'h1, 'h1, 'h0, 'h0, 'h0};
    `checkp(arr, exp_arr);

    ans = {>>bit{arr}};
    `checkh(ans, bit6);

    {>>bit{ans}} = arr;
    `checkh(ans, bit6);

    ans_packed = {>>bit{arr}};
    `checkh(ans_packed, bit6);

    {>>bit{ans_packed}} = arr;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({>>bit{arr}});
    `checkh(ans_enum, bit6);

    {<<bit{arr}} = bit6;
    exp_arr = '{'h0, 'h0, 'h0, 'h1, 'h1, 'h1};
    `checkp(arr, exp_arr);

    arr = {<<bit{bit6}};
    exp_arr = '{'h0, 'h0, 'h0, 'h1, 'h1, 'h1};
    `checkp(arr, exp_arr);

    ans = {<<bit{arr}};
    `checkh(ans, bit6);

    {<<bit{ans}} = arr;
    `checkh(ans, bit6);

    ans_packed = {<<bit{arr}};
    `checkh(ans_packed, bit6);

    {<<bit{ans_packed}} = arr;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({<<bit{arr}});
    `checkh(ans_enum, bit6);

    {>>bit[1:0] {arr2}} = bit6;  // Not all simulators accept this syntax
    exp_arr = '{'h3, 'h2, 'h0};
    `checkp(arr2, exp_arr);

    arr2 = {>>bit[1:0] {bit6}};
    exp_arr = '{'h3, 'h2, 'h0};
    `checkp(arr2, exp_arr);

    ans = {>>bit[1:0] {arr2}};
    `checkh(ans, bit6);

    {>>bit[1:0] {ans}} = arr2;
    `checkh(ans, bit6);

    ans_packed = {>>bit[1:0] {arr2}};
    `checkh(ans_packed, bit6);

    {>>bit[1:0] {ans_packed}} = arr2;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({>>bit[1:0] {arr2}});
    `checkh(ans_enum, bit6);

    {<<bit[1:0] {arr2}} = bit6;
    exp_arr = '{'h0, 'h2, 'h3};
    `checkp(arr2, exp_arr);

    ans = {<<bit[1:0] {arr2}};
    `checkh(ans, bit6);

    {<<bit[1:0] {ans}} = arr2;
    `checkh(ans, bit6);

    ans_packed = {<<bit[1:0] {arr2}};
    `checkh(ans_packed, bit6);

    {<<bit[1:0] {ans_packed}} = arr2;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({<<bit[1:0] {arr2}});
    `checkh(ans_enum, bit6);

    {>>bit[5:0] {arr6}} = bit6;
    exp_arr = '{'h38};
    `checkp(arr6, exp_arr);

    arr6 = {>>bit[5:0] {bit6}};
    exp_arr = '{'h38};
    `checkp(arr6, exp_arr);

    ans = {>>bit[5:0] {arr6}};
    `checkh(ans, bit6);

    {>>bit[5:0] {ans}} = arr6;
    `checkh(ans, bit6);

    ans_packed = {>>bit[5:0] {arr6}};
    `checkh(ans_packed, bit6);

    {>>bit[5:0] {ans_packed}} = arr6;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({>>bit[5:0] {arr6}});
    `checkh(ans_enum, bit6);

    {<<bit[5:0] {arr6}} = bit6;
    exp_arr = '{'h38};
    `checkp(arr6, exp_arr);

    arr6 = {<<bit[5:0] {bit6}};
    exp_arr = '{'h38};
    `checkp(arr6, exp_arr);

    ans = {<<bit[5:0] {arr6}};
    `checkh(ans, bit6);

    {<<bit[5:0] {ans}} = arr6;
    `checkh(ans, bit6);

    ans_packed = {<<bit[5:0] {arr6}};
    `checkh(ans_packed, bit6);

    {<<bit[5:0] {ans_packed}} = arr6;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({<<bit[5:0] {arr6}});
    `checkh(ans_enum, bit6);

    {>>bit[5:0] {parr6}} = bit6;
    `checkh(parr6, bit6);

    parr6 = {>>bit[5:0] {bit6}};
    `checkh(parr6, bit6);

    ans = {>>bit[5:0] {parr6}};
    `checkh(ans, bit6);

    {>>bit[5:0] {ans}} = parr6;
    `checkh(ans, bit6);

    ans_packed = {>>bit[5:0] {parr6}};
    `checkh(ans_packed, bit6);

    {>>bit[5:0] {ans_packed}} = parr6;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({>>bit[5:0] {parr6}});
    `checkh(ans_enum, bit6);

    {<<bit[5:0] {parr6}} = bit6;
    `checkh(parr6, bit6);

    parr6 = {<<bit[5:0] {bit6}};
    `checkh(parr6, bit6);

    ans = {<<bit[5:0] {parr6}};
    `checkh(ans, bit6);

    {<<bit[5:0] {ans}} = parr6;
    `checkh(ans, bit6);

    ans_packed = {<<bit[5:0] {parr6}};
    `checkh(ans_packed, bit6);

    {<<bit[5:0] {ans_packed}} = parr6;
    `checkh(ans_packed, bit6);

    ans_enum = enum_t'({<<bit[5:0] {parr6}});
    `checkh(ans_enum, bit6);

    d = {>>{a, b, c}};
    `checkh(d, 16'b0100110110001100);

    {>>{e, f}} = d;
    exp_arr = {'h4, 'hd};
    `checkp(e, exp_arr);
    exp_arr = '{'h1, 'h0, 'h0, 'h0, 'h1, 'h1, 'h0, 'h0};
    `checkp(f, exp_arr);

    d = {<<4{a, b, c}};
    `checkh(d, 16'b1100100011010100);

    {<<2{e, f}} = d;
    exp_arr = '{'h1, 'h7};
    `checkp(e, exp_arr);
    exp_arr = '{'h0, 'h0, 'h1, 'h0, 'h0, 'h0, 'h1, 'h1};
    `checkp(f, exp_arr);

    g = {<<8{16'hABCD}};
    `checkh(g, 16'hCDAB);

    h = {<<8{16'hABCD}};
    `checkh(h, 16'hCDAB);

    i = new[8] ('{8'hfa, 8'hde, 8'hca, 8'hfe, 8'hde, 8'had, 8'hbe, 8'hef});
    `checkh(i[0], 8'hfa);
    `checkh(i[7], 8'hef);
    j = {>>{i}};
    `checkh(j, 64'hfadecafedeadbeef);
    j = {<<8{i}};
    `checkh(j, 64'hefbeaddefecadefa);

    i = new[4] ('{8'hba, 8'hbe, 8'hfa, 8'hce});
    k = {>>{i}};
    `checkh(k, 32'hbabeface);
    k = {<<8{i}};
    `checkh(k, 32'hcefabeba);

    i = new[8] ('{8'hba, 8'hbe, 8'hfa, 8'hce, 8'hde, 8'had, 8'hbe, 8'hef});
    j = {>>{i}};
    `checkh(j, 64'hbabefacedeadbeef);
    j = {<<8{i}};
    `checkh(j, 64'hefbeaddecefabeba);

    i = new[16] (
    '{
        8'hba,
        8'hbe,
        8'hfa,
        8'hce,
        8'hde,
        8'had,
        8'hbe,
        8'hef,
        8'hde,
        8'had,
        8'hbe,
        8'hef,
        8'hde,
        8'had,
        8'hbe,
        8'hef
    }
    );
    m = {>>{i}};
    `checkh(m, 128'hbabefacedeadbeefdeadbeefdeadbeef);
    m = {<<8{i}};
    `checkh(m, 128'hefbeaddeefbeaddeefbeaddecefabeba);

    l = new[2] ('{32'hbabeface, 32'hdeadbeef});
    j = {>>{l}};
    `checkh(j, 64'hbabefacedeadbeef);
    j = {<<8{l}};
    `checkh(j, 64'hefbeaddecefabeba);

    l = new[4] ('{32'hbabeface, 32'hdeadbeef, 32'hdeadbeef, 32'hdeadbeef});
    m = {>>{l}};
    `checkh(m, 128'hbabefacedeadbeefdeadbeefdeadbeef);
    m = {<<8{l}};
    `checkh(m, 128'hefbeaddeefbeaddeefbeaddecefabeba);

    n = new[2] ('{64'hfadecafedeadbeef, 64'habcd0123456789ab});
    m = {>>{n}};
    `checkh(m, 128'hfadecafedeadbeefabcd0123456789ab);
    m = {<<64{n}};
    `checkh(m, 128'habcd0123456789abfadecafedeadbeef);

    p = new[2] ('{128'hfadecafedeadbeefabcd0123456789ab, 128'habcd0123456789abfadecafedeadbeef});
    o = {>>{p}};
    `checkh(o, 256'hfadecafedeadbeefabcd0123456789ababcd0123456789abfadecafedeadbeef);
    o = {<<128{p}};
    `checkh(o, 256'habcd0123456789abfadecafedeadbeeffadecafedeadbeefabcd0123456789ab);
    {>>{p}} = o;
    `checkh(p[0], 128'habcd0123456789abfadecafedeadbeef);
    `checkh(p[1], 128'hfadecafedeadbeefabcd0123456789ab);

    begin
      automatic logic arr2d_1[2][2];
      automatic logic [3:0] packed_4;

      // Right-side test (unpack)
      packed_4 = 4'b1100;
      arr2d_1 = {>>{packed_4}};
      `checkh(arr2d_1[0][0], 1'b1);
      `checkh(arr2d_1[0][1], 1'b1);
      `checkh(arr2d_1[1][0], 1'b0);
      `checkh(arr2d_1[1][1], 1'b0);

      // Left-side test (pack)
      arr2d_1[0][0] = 1'b0;
      arr2d_1[0][1] = 1'b1;
      arr2d_1[1][0] = 1'b0;
      arr2d_1[1][1] = 1'b1;
      {>>{packed_4}} = arr2d_1;
      `checkh(packed_4, 4'b0101);

      // Constant source test
      arr2d_1 = {>>{4'b1010}};
      `checkh(arr2d_1[0][0], 1'b1);
      `checkh(arr2d_1[0][1], 1'b0);
      `checkh(arr2d_1[1][0], 1'b1);
      `checkh(arr2d_1[1][1], 1'b0);

      // 3D Test
      begin
        automatic logic arr3d_1[2][2][2];
        automatic logic [7:0] packed_8;

        packed_8 = 8'b1100_1010;
        arr3d_1 = {>>{packed_8}};
        `checkh(arr3d_1[0][0][0], 1'b1);
        `checkh(arr3d_1[0][0][1], 1'b1);
        `checkh(arr3d_1[0][1][0], 1'b0);
        `checkh(arr3d_1[0][1][1], 1'b0);
        `checkh(arr3d_1[1][0][0], 1'b1);
        `checkh(arr3d_1[1][0][1], 1'b0);
        `checkh(arr3d_1[1][1][0], 1'b1);
        `checkh(arr3d_1[1][1][1], 1'b0);

        packed_8 = 8'h0;
        {>>{packed_8}} = arr3d_1;
        `checkh(packed_8, 8'b1100_1010);
      end

      // 48-bit Test (tests VL_UNPACK_UI_Q)
      begin
        automatic logic [47:0] packed_48;
        automatic logic [11:0] arr2d_12[2][2];

        packed_48 = 48'habcdef_012345;
        arr2d_12 = {>>{packed_48}};
        `checkh(arr2d_12[0][0], 12'habc);
        `checkh(arr2d_12[0][1], 12'hdef);
        `checkh(arr2d_12[1][0], 12'h012);
        `checkh(arr2d_12[1][1], 12'h345);

        // Pack (tests VL_PACK_Q_UI)
        arr2d_12[1][0] = 12'h987;
        packed_48 = {>>{arr2d_12}};
        `checkh(packed_48, 48'habcdef_987345);
      end

      // 96-bit Test (tests VL_UNPACK_UI_W)
      begin
        automatic logic [95:0] packed_96;
        automatic logic [23:0] arr2d_24[2][2];

        packed_96 = 96'h123456_789abc_def012_345678;
        arr2d_24 = {>>{packed_96}};
        `checkh(arr2d_24[0][0], 24'h123456);
        `checkh(arr2d_24[0][1], 24'h789abc);
        `checkh(arr2d_24[1][0], 24'hdef012);
        `checkh(arr2d_24[1][1], 24'h345678);

        // Pack (tests VL_PACK_W_UI)
        arr2d_24[0][1] = 24'h876543;
        {>>{packed_96}} = arr2d_24;
        `checkh(packed_96, 96'h123456_876543_def012_345678);
      end

      // A fixed-size array into a stream of unpacked array targets
      begin
        automatic byte src2[2] = '{8'h12, 8'h9a};
        automatic byte dst2[2];
        automatic bit [3:0] dst4[4];
        {>>{dst2}} = src2;
        `checkh(dst2[0], 8'h12);
        `checkh(dst2[1], 8'h9a);
        {<<8{dst2}} = src2;
        `checkh(dst2[0], 8'h9a);
        `checkh(dst2[1], 8'h12);
        {<<4{dst4}} = src2;
        `checkh(dst4[0], 4'ha);
        `checkh(dst4[1], 4'h9);
        `checkh(dst4[2], 4'h2);
        `checkh(dst4[3], 4'h1);
      end

      // The value of an unpacked array parameter
      begin
        localparam bit [15:0] PP = 16'h1234;
        localparam byte PU[2] = {>>{16'h5678}};
        localparam byte PD[1:0] = {>>{PP}};
        localparam byte PL[2] = {<<8{16'h9abc}};
        localparam bit [3:0] PN[2][1:0] = {>>{16'hdef0}};
        localparam bit [6:0] PO[2] = {<<7{14'h1a5b}};
        `checkh(PU[0], 8'h56);
        `checkh(PU[1], 8'h78);
        `checkh(PD[1], 8'h12);
        `checkh(PD[0], 8'h34);
        `checkh(PL[0], 8'hbc);
        `checkh(PL[1], 8'h9a);
        `checkh(PN[0][1], 4'hd);
        `checkh(PN[0][0], 4'he);
        `checkh(PN[1][1], 4'hf);
        `checkh(PN[1][0], 4'h0);
        `checkh(PO[0], 7'h5b);
        `checkh(PO[1], 7'h34);
      end
      // Of a stream wider than the parameter, as of the same stream at run time
      begin
        // verilator lint_off WIDTHTRUNC
        localparam byte PW[2] = {>>{24'habcdef}};
        automatic bit [23:0] pw_src;
        automatic byte pw_run[2];
`ifdef VERILATOR
        pw_src = $c(24'habcdef);
`else
        pw_src = 24'habcdef;
`endif
        pw_run = {>>{pw_src}};
        // verilator lint_on WIDTHTRUNC
        if (PW != pw_run) `stop;
      end

      // Descending inner dimensions, still streamed left to right
      begin
        automatic logic [1:0] arr_ad [2][1:0];
        automatic logic [1:0] arr_da [1:0][2];
        automatic logic [3:0] arr_ddd [1:0][3:2][1:0];
        automatic logic [3:0] arr_ada [0:1][3:2][0:1];
        automatic logic [23:0] arr_ad_w [2][2:1];
        automatic logic [7:0] packed_8;
        automatic logic [31:0] packed_32;
        automatic logic [95:0] packed_96;

        packed_8 = 8'hb4;
        arr_ad = {>>{packed_8}};
        `checkh(arr_ad[0][1], 2'h2);
        `checkh(arr_ad[0][0], 2'h3);
        `checkh(arr_ad[1][1], 2'h1);
        `checkh(arr_ad[1][0], 2'h0);
        arr_da = {>>{packed_8}};
        `checkh(arr_da[1][0], 2'h2);
        `checkh(arr_da[1][1], 2'h3);
        `checkh(arr_da[0][0], 2'h1);
        `checkh(arr_da[0][1], 2'h0);
        arr_ad = '{'{2'h1, 2'h3}, '{2'h2, 2'h0}};
        packed_8 = {>>{arr_ad}};
        `checkh(packed_8, 8'h78);
        arr_da = '{'{2'h1, 2'h3}, '{2'h2, 2'h0}};
        {>>{packed_8}} = arr_da;
        `checkh(packed_8, 8'h78);

        packed_32 = 32'h01234567;
        arr_ddd = {>>{packed_32}};
        `checkh(arr_ddd[1][3][1], 4'h0);
        `checkh(arr_ddd[1][2][0], 4'h3);
        `checkh(arr_ddd[0][3][1], 4'h4);
        `checkh(arr_ddd[0][2][0], 4'h7);
        arr_ddd[1][2][0] = 4'h9;
        packed_32 = {>>{arr_ddd}};
        `checkh(packed_32, 32'h01294567);
        packed_32 = 32'h89abcdef;
        arr_ada = {>>{packed_32}};
        `checkh(arr_ada[0][3][0], 4'h8);
        `checkh(arr_ada[0][2][1], 4'hb);
        `checkh(arr_ada[1][3][1], 4'hd);
        `checkh(arr_ada[1][2][0], 4'he);
        arr_ada[0][2][1] = 4'h1;
        packed_32 = {>>{arr_ada}};
        `checkh(packed_32, 32'h89a1cdef);

        packed_96 = 96'h123456_789abc_def012_345678;
        arr_ad_w = {>>{packed_96}};
        `checkh(arr_ad_w[0][2], 24'h123456);
        `checkh(arr_ad_w[0][1], 24'h789abc);
        `checkh(arr_ad_w[1][2], 24'hdef012);
        `checkh(arr_ad_w[1][1], 24'h345678);
      end

      // 2D Array of QData (64-bit) Elements Test
      begin
        automatic logic [127:0] packed_128;
        automatic logic [63:0] arr2d_q[1][2];

        packed_128 = 128'hfadecafedeadbeef_abcd0123456789ab;
        arr2d_q = {>>{packed_128}};
        `checkh(arr2d_q[0][0], 64'hfadecafedeadbeef);
        `checkh(arr2d_q[0][1], 64'habcd0123456789ab);

        // Pack (tests VL_PACK_W_UQ)
        arr2d_q[0][0] = 64'h0123456789abcdef;
        packed_128 = {>>{arr2d_q}};
        `checkh(packed_128, 128'h0123456789abcdef_abcd0123456789ab);
      end

      // 2D Array of Wide (96-bit) Elements Test
      begin
        automatic logic [191:0] packed_192;
        automatic logic [95:0] arr2d_w[1][2];

        packed_192 = 192'h123456789abcdef012345678_9abcdef01234567812345678;
        arr2d_w = {>>{packed_192}};
        `checkh(arr2d_w[0][0], 96'h123456789abcdef012345678);
        `checkh(arr2d_w[0][1], 96'h9abcdef01234567812345678);

        // Pack (tests VL_PACK_W_UW)
        arr2d_w[0][1] = 96'h876543210fedcba987654321;
        packed_192 = {>>{arr2d_w}};
        `checkh(packed_192, 192'h123456789abcdef012345678_876543210fedcba987654321);
      end

      // 2D Array of 33-bit Elements Test (tests VL_PACK_Q_UQ)
      begin
        automatic logic [32:0] arr2d_33 [1][1];
        automatic logic [32:0] packed_33;

        arr2d_33[0][0] = 33'h1_2345_6789;
        packed_33 = {>>{arr2d_33}};
        `checkh(packed_33, 33'h1_2345_6789);
      end

      // Nested array of 40-bit elements of at most 64 bits in all, unpacked and packed
      begin
        automatic logic [39:0] arr2d_40 [1][1];
        automatic logic [19:0] arr3d_20 [1:0][1][1];
        automatic logic [39:0] packed_40;

        arr2d_40 = {>>{40'h12_3456_789a}};
        `checkh(arr2d_40[0][0], 40'h12_3456_789a);
        arr3d_20 = {>>{40'h12_3456_789a}};
        `checkh(arr3d_20[1][0][0], 20'h12345);
        `checkh(arr3d_20[0][0][0], 20'h6789a);
        packed_40 = {>>{arr3d_20}};
        `checkh(packed_40, 40'h12_3456_789a);
      end

      // 3D Array with a descending outer dimension, 7-bit elements, 84 bits
      begin
        automatic logic [6:0] arr3d_7 [2:0][2][2];
        automatic logic [83:0] packed_84;

        packed_84 = 84'h1_2345_6789_abcd_ef01_2345;
        arr3d_7 = {>>{packed_84}};
        `checkh(arr3d_7[2][0][0], 7'h09);
        `checkh(arr3d_7[0][1][1], 7'h45);
        arr3d_7[1][0][1] = 7'h55;
        packed_84 = {>>{arr3d_7}};
        `checkh(packed_84, 84'h1_2345_6789_57cd_ef01_2345);
      end

      // Wide elements not a multiple of 32 bits, bits above each element cleared
      begin
        automatic logic [139:0] packed_140;
        automatic logic [69:0] arr_w70[2];
        automatic logic [69:0] q_w70[$];

        packed_140 = {70'h3f_ffff_ffff_ffff_ffff, 70'h1};
        arr_w70 = { >> {packed_140}};
        `checkh(arr_w70[0], 70'h3f_ffff_ffff_ffff_ffff);
        `checkh(arr_w70[1], 70'h1);
        `checkh(arr_w70[1] == 70'h1, 1'b1);
        { >> {q_w70}} = packed_140;
        `checkh(q_w70[1], 70'h1);
        `checkh(q_w70[1] == 70'h1, 1'b1);
      end
    end

    // A parameter as the slice size of a stream target is only read, not assigned
    begin
      localparam int SLICE = 4;
      automatic logic [11:0] got;
      {<<SLICE{got}} = 12'h123;
      `checkh(got, 12'h321);
      {>>SLICE{got}} = 12'h456;
      `checkh(got, 12'h456);
    end

    // A left stream target takes the bits it needs from the left of a wider source, and then
    // reorders them (IEEE 1800-2023 11.4.14.3)
    begin
      automatic logic [11:0] s12 = 12'habc;
      automatic logic [23:0] s24 = 24'h112233;
      automatic logic [7:0] b8, u0, u1;
      automatic logic [7:0] ub[2];
      automatic logic [7:0] q8[$];
      automatic struct {
        logic [3:0] a;
        logic [3:0] b;
      } st;
      // verilator lint_off WIDTHTRUNC
      {<<8{b8}} = s12;
      `checkh(b8, 8'hab);
      {<<4{b8}} = s12;
      `checkh(b8, 8'hba);
      {<<8{u0, u1}} = s24;
      `checkh(u0, 8'h22);
      `checkh(u1, 8'h11);
      {<<8{ub}} = s24;
      `checkh(ub[0], 8'h22);
      `checkh(ub[1], 8'h11);
      {<<8{q8}} = s12;
      `checks(q8, "'{'hab}");
      {<<4{st}} = s12;
      `checkh(st.a, 4'hb);
      `checkh(st.b, 4'ha);
      // verilator lint_on WIDTHTRUNC
    end

    // Unpacking inverts a left stream whose slice size does not divide the width; its short slice
    // is the rightmost of the stream (IEEE 1800-2023 11.4.14.2)
    begin
      automatic logic [7:0] x8 = 8'hb2;
      automatic logic [9:0] x10 = 10'h2d3;
      automatic logic [63:0] x64 = 64'h0123_4567_89ab_cdef;
      automatic logic [7:0] y8;
      automatic logic [9:0] y10;
      automatic logic [63:0] y64;
      automatic logic [31:0] x32, y32;
      automatic logic [7:0] b8[2];
      automatic struct {
        logic [3:0] a;
        logic [5:0] b;
      } st;
      y8 = {<<3{x8}};
      `checkh(y8, 8'h5a);
      {<<3{y8}} = 8'h5a;
      `checkh(y8, x8);
      {<<3{y8}} = {<<3{x8}};
      `checkh(y8, x8);
      {<<3{y8}} = {>>3{x8}};
      `checkh(y8, 8'ha5);
      {>>3{y8}} = {>>3{x8}};
      `checkh(y8, x8);
      y10 = {<<3{x10}};
      `checkh(y10, 10'h1a7);
      {<<3{y10}} = {<<3{x10}};
      `checkh(y10, x10);
      {<<3{y10}} = x10;
      `checkh(y10, 10'h26d);
      y64 = {<<3{x64}};
      `checkh(y64, 64'hf7e9_d527_3c8a_7200);
      {<<3{y64}} = {<<3{x64}};
      `checkh(y64, x64);
      {<<3{y64}} = x64;
      `checkh(y64, 64'hfcde_7741_cba2_9480);
      {<<4{y10}} = 10'hf6;
      `checkh(y10, x10);
      {<<3{b8}} = {<<3{x8, x8}};
      `checkh(b8[0], x8);
      `checkh(b8[1], x8);
      {<<3{st}} = {<<3{x10}};
      `checkh({st.a, st.b}, x10);
      // A slice wider than the value is all of it
      x32 = x64[39:8];
      y32 = {<<33{x32}};
      `checkh(y32, x32);
      {<<33{y32}} = x32;
      `checkh(y32, x32);
      y64 = {<<65{x64}};
      `checkh(y64, x64);
      {<<65{y64}} = {<<65{x64}};
      `checkh(y64, x64);
    end

    // Also from an array source, whose items are the stream, without a width warning
    begin
      automatic logic [3:0] fa[3] = '{4'ha, 4'hb, 4'hc};
      automatic logic [3:0] qa[$] = '{4'ha, 4'hb, 4'hc};
      automatic logic [3:0] da[] = '{4'ha, 4'hb, 4'hc};
      automatic logic [7:0] ub3[3];
      automatic logic [15:0] p16;
      automatic logic [3:0] q7[$];
      automatic logic [11:0] s12 = 12'habc;
      automatic logic [7:0] c2[2];
      automatic logic [7:0] b8;
      {<<4{b8}} = fa;
      `checkh(b8, 8'hba);
      {<<4{b8}} = qa;
      `checkh(b8, 8'hba);
      {<<4{b8}} = da;
      `checkh(b8, 8'hba);
      {>>{b8}} = fa;
      `checkh(b8, 8'hab);
      {>>{b8}} = qa;
      `checkh(b8, 8'hab);
      {>>{b8}} = da;
      `checkh(b8, 8'hab);
      {<<{b8}} = fa;
      `checkh(b8, 8'hd5);
      ub3 = '{8'h11, 8'h22, 8'h33};
      {>>{p16}} = ub3;
      `checkh(p16, 16'h1122);
      {<<8{p16}} = ub3;
      `checkh(p16, 16'h2211);
      // A shorter source, an error that is warned, is zero-filled on the right before the
      // reordering, a dynamically sized one or a packed one
      q7 = '{4'h7};
      // verilator lint_off WIDTHEXPAND
      {<<4{b8}} = q7;
      `checkh(b8, 8'h07);
      {<<8{c2}} = s12;
      `checkh(c2[0], 8'hc0);
      `checkh(c2[1], 8'hab);
      {<<8{p16}} = s12;
      `checkh(p16, 16'hc0ab);
      // verilator lint_on WIDTHEXPAND
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
