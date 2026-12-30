// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A member of an unpacked union passed to a ref formal of a constructor, also by super.new(),
// is passed as the variable itself, also to a const ref formal

typedef union {
  bit [68:0] a;
  bit [7:0] b;
} ref_wide_u_t;

typedef union {
  bit [4:0] a;
  bit [7:0] b;
} ref_narrow_u_t;

class RefWide;
  function new(ref bit [68:0] r);
    r = 69'd21;
  endfunction
endclass

class RefNarrow;
  function new(ref bit [4:0] r);
    r = 5'd7;
  endfunction
endclass

// A const ref formal of a narrow member
class ConstRefNarrow;
  int got;
  function new(const ref bit [4:0] r);
    got = 32'(r);
  endfunction
  function void m(const ref bit [4:0] r);
    got = 32'(r);
  endfunction
endclass

function automatic int constRefNarrow(const ref bit [4:0] r);
  return 32'(r);
endfunction

class RefBase;
  function new(ref bit [4:0] r);
    r = 5'd11;
  endfunction
endclass

class RefDerived extends RefBase;
  ref_narrow_u_t own;
  function new();
    super.new(own.a);
  endfunction
endclass

// A const ref formal wider than 64 bits gets the value of a member of an unpacked union
typedef union {
  bit [69:0] m;
  int n;
} wide_cr_u_t;

class WideConstRef;
  bit [69:0] got;
  function new(const ref bit [69:0] a);
    got = a;
  endfunction
endclass

// A const ref formal shows what is written to the variable by another path during the call
ref_narrow_u_t written;
class ConstRefWritten;
  int got;
  function new(const ref bit [4:0] r);
    written.a = 5'd3;
    got = 32'(r);
  endfunction
endclass
class ConstRefTwice;
  int got;
  function new(ref bit [4:0] w, const ref bit [4:0] r);
    w = 5'd9;
    got = 32'(r);
  endfunction
endclass

// A covergroup keeps the variable passed to the constructor of its class
class Embedded;
  covergroup cg(ref bit [4:0] s);
    cp: coverpoint s {
      bins hi = {31};
    }
  endgroup
  function new(const ref bit [4:0] r);
    cg = new(r);
  endfunction
endclass

module t;
  // A covergroup samples the member itself, also when it is written after the construction
  typedef union {
    logic [6:0] m;
    logic [99:0] w;
  } sampled_u_t;
  ref_narrow_u_t sampled;
  sampled_u_t sampled2;
  covergroup RefCover(ref bit [4:0] r, ref logic [6:0] s);
    cp: coverpoint r {
      bins hi = {31};
    }
    cp2: coverpoint s {
      bins hi = {7'h5a};
    }
  endgroup
  ref_narrow_u_t embedded;
  initial begin
    automatic RefCover cover_ref;
    automatic Embedded embedded_cover;
    sampled.a = 5'd3;
    sampled2.m = 7'd0;
    cover_ref = new(sampled.a, sampled2.m);
    embedded.a = 5'd1;
    embedded_cover = new(embedded.a);
    #1;
    sampled.a = 5'd31;
    sampled2.m = 7'h5a;
    embedded.a = 5'd31;
    cover_ref.sample();
    embedded_cover.cg.sample();
    `checkh($rtoi(cover_ref.get_inst_coverage()), 100);
    `checkh($rtoi(embedded_cover.cg.get_inst_coverage()), 100);
  end

  initial begin
    begin
      automatic ref_wide_u_t uw;
      automatic ref_narrow_u_t un;
      RefWide rw;
      RefNarrow rn;
      RefDerived rd;
      uw.b = 8'hff;
      rw = new(uw.a);
      `checkh(uw.a, 69'd21);
      un.b = 8'hff;
      rn = new(un.a);
      `checkh(un.a, 5'd7);
      rd = new;
      `checkh(rd.own.a, 5'd11);
    end
    begin
      ConstRefWritten cw;
      ConstRefTwice ct;
      written.a = 5'd7;
      cw = new(written.a);
      `checkh(cw.got, 3);
      written.a = 5'd1;
      ct = new(written.a, written.a);
      `checkh(ct.got, 9);
    end
    begin
      automatic wide_cr_u_t ws;
      WideConstRef wo;
      ws.m = 70'h2a_1234_5678_9abc_def0;
      wo = new(ws.m);
      `checkh(wo.got, 70'h2a_1234_5678_9abc_def0);
    end
    for (int i = 0; i < 64; ++i) begin
      automatic ref_narrow_u_t un;
      ConstRefNarrow cn;
      un.a = 5'(i * 5);
      cn = new(un.a);
      `checkh(cn.got, (i * 5) & 31);
      cn.m(un.a);
      `checkh(cn.got, (i * 5) & 31);
      `checkh(constRefNarrow(un.a), (i * 5) & 31);
    end
    #2;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
