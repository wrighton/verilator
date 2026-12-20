// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An untagged unpacked union streams as its first-declared member
// (IEEE 1800-2023 11.4.14.1)

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  typedef union {
    bit [6:0] a;
    bit [12:0] b;
  } u_t;

  function automatic u_t make_u(bit [6:0] v);
    u_t u;
    u.a = v;
    return u;
  endfunction

  initial begin
    begin : read_operands
      u_t u;
      bit [4:0] c;
      bit [11:0] r;
      bit [11:0] exp;
      bit [6:0] r7;
      bit [6:0] exp7;
      repeat (16) begin
        u.a = 7'($urandom);
        c = 5'($urandom);
        r = {>>{u, c}};
        `checkh(r, {u.a, c});
        r = {>>{c, u}};
        `checkh(r, {c, u.a});
        r = {<<3{u, c}};
        exp = {<<3{u.a, c}};
        `checkh(r, exp);
        r = {>>{{<<{u}}, c}};
        exp = {>>{{<<{u.a}}, c}};
        `checkh(r, exp);
        r = {>>{make_u(u.a), c}};
        `checkh(r, {u.a, c});
        r7 = {>>{u}};
        `checkh(r7, u.a);
        r7 = {<<{u}};
        exp7 = {<<{u.a}};
        `checkh(r7, exp7);
      end
    end
    begin : cast_operands
      typedef struct {
        bit [6:0] h;
        bit [4:0] l;
      } hl_t;
      u_t u;
      bit [4:0] c;
      hl_t hl;
      int word;
      repeat (16) begin
        u.a = 7'($urandom);
        c = 5'($urandom);
        hl = hl_t'({>>{u, c}});
        `checkh(hl.h, u.a);
        `checkh(hl.l, c);
        word = int'({>>{u, c}});
        `checkh(word, {u.a, c, 20'h0});
      end
    end
    begin : unpack_targets
      u_t u;
      bit [4:0] c;
      bit [11:0] v;
      repeat (16) begin
        v = 12'($urandom);
        {>>{u, c}} = v;
        `checkh(u.a, v[11:5]);
        `checkh(c, v[4:0]);
        {>>{u}} = v[11:5];
        `checkh(u.a, v[11:5]);
      end
    end
    begin : member_types
      typedef struct {
        bit [2:0] p;
        bit [4:0] q;
      } pq_t;
      typedef union {
        pq_t s;
        bit [14:0] w;
      } us_t;
      typedef union {
        u_t inner;
        bit [14:0] w;
      } uu_t;
      typedef union {
        bit [2:0] arr[1:2];
        bit [14:0] w;
      } ua_t;
      typedef enum bit [2:0] {
        E1 = 3'd1,
        E6 = 3'd6
      } e_t;
      typedef union {
        e_t e;
        bit [9:0] w;
      } ue_t;
      typedef union {
        logic [4:0] l;
        bit [8:0] b;
      } ul_t;
      typedef union {
        bit [69:0] wide;
        bit [3:0] n;
      } uw_t;
      us_t us;
      uu_t uu;
      ua_t ua;
      ue_t ue;
      ul_t ul;
      uw_t uw;
      union {
        bit [5:0] x;
        bit [10:0] y;
      } anon;
      u_t uarr[3];
      int i;
      bit [4:0] c;
      bit [12:0] r13;
      bit [11:0] r12;
      bit [10:0] r11;
      bit [7:0] r8;
      logic [9:0] l10;
      bit [69:0] w70;
      bit [74:0] r75;
      repeat (16) begin
        c = 5'($urandom);
        us.s.p = 3'($urandom);
        us.s.q = 5'($urandom);
        r13 = {>>{us, c}};
        `checkh(r13, {us.s.p, us.s.q, c});
        uu.inner.a = 7'($urandom);
        r12 = {>>{uu, c}};
        `checkh(r12, {uu.inner.a, c});
        ua.arr[1] = 3'($urandom);
        ua.arr[2] = 3'($urandom);
        r11 = {>>{ua, c}};
        `checkh(r11, {ua.arr[1], ua.arr[2], c});
        ue.e = c[0] ? E1 : E6;
        r8 = {>>{ue, c}};
        `checkh(r8, {ue.e, c});
        ul.l = ~c;
        l10 = {>>{ul, c}};
        `checkh(l10, {~c, c});
        w70 = {6'($urandom), 32'($urandom), 32'($urandom)};
        uw.wide = w70;
        r75 = {>>{uw, c}};
        `checkh(r75, {uw.wide, c});
        anon.x = 6'($urandom);
        r11 = {>>{anon, c}};
        `checkh(r11, {anon.x, c});
        i = $urandom_range(0, 2);
        uarr[i].a = 7'($urandom);
        r12 = {>>{uarr[i], c}};
        `checkh(r12, {uarr[i].a, c});
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
