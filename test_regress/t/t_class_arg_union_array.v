// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An unpacked array or an unpacked struct read from a member of an unpacked union
// is passed whole to a constructor, a method and a static method

typedef union {
  bit [4:0] a[2];
  bit [15:0] w[2];
} narrow_u_t;

typedef union {
  bit [68:0] a[2];
  bit [7:0] b;
} wide_u_t;

typedef struct {
  bit [4:0] p;
  bit [2:0] q;
} s_t;

typedef union {
  s_t s;
  bit [15:0] w;
} struct_u_t;

class StructArg;
  static s_t sv;
  s_t v;
  function new(s_t a);
    v = a;
  endfunction
  function void set(s_t a);
    v = a;
  endfunction
  static function void sset(s_t a);
    sv = a;
  endfunction
endclass

class NarrowArray;
  static bit [4:0] sv[2];
  bit [4:0] v[2];
  function new(bit [4:0] a[2]);
    v = a;
  endfunction
  function void set(bit [4:0] a[2]);
    v = a;
  endfunction
  static function void sset(bit [4:0] a[2]);
    sv = a;
  endfunction
endclass

class WideArray;
  static bit [68:0] sv[2];
  bit [68:0] v[2];
  function new(bit [68:0] a[2]);
    v = a;
  endfunction
  function void set(bit [68:0] a[2]);
    v = a;
  endfunction
  static function void sset(bit [68:0] a[2]);
    sv = a;
  endfunction
endclass

module t;
  initial begin
    automatic bit [95:0] x = 96'hfedcba98_76543210_0f1e2d3b;
    repeat (8) begin
      begin
        narrow_u_t u;
        NarrowArray na;
        u.a[0] = x[4:0];
        u.a[1] = x[9:5];
        na = new(u.a);
        `checkh(na.v[0], x[4:0]);
        `checkh(na.v[1], x[9:5]);
        u.a[1] = x[14:10];
        na.set(u.a);
        `checkh(na.v[1], x[14:10]);
        u.a[1] = x[19:15];
        NarrowArray::sset(u.a);
        `checkh(NarrowArray::sv[1], x[19:15]);
      end
      begin
        wide_u_t u;
        WideArray wa;
        u.a[0] = x[68:0];
        u.a[1] = x[95:27];
        wa = new(u.a);
        `checkh(wa.v[0], x[68:0]);
        `checkh(wa.v[1], x[95:27]);
        u.a[1] = x[90:22];
        wa.set(u.a);
        `checkh(wa.v[1], x[90:22]);
        u.a[1] = x[85:17];
        WideArray::sset(u.a);
        `checkh(WideArray::sv[1], x[85:17]);
      end
      begin
        struct_u_t u;
        StructArg sa;
        u.s.p = x[4:0];
        u.s.q = x[7:5];
        sa = new(u.s);
        `checkh(sa.v.p, x[4:0]);
        `checkh(sa.v.q, x[7:5]);
        u.s.p = x[12:8];
        sa.set(u.s);
        `checkh(sa.v.p, x[12:8]);
        u.s.q = x[15:13];
        StructArg::sset(u.s);
        `checkh(StructArg::sv.q, x[15:13]);
      end
      x = {x[94:0], x[95] ^ x[93] ^ x[48] ^ x[46]} + 96'h3_0000_0001_0000_0005;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
