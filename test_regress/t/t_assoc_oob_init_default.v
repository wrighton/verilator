// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Reading a nonexistent entry of an associative array of structs gives the members' initial
// assignments (IEEE 1800-2023 7.4.6), also after a literal without a default is assigned to it,
// and a literal's default until a literal without one is assigned

typedef struct {bit [7:0] v = 8'h5a;} elem_t;
typedef elem_t elem_a_t[int];
typedef elem_t elem_q_t[$];

// Each activation of an automatic variable starts from its declaration's default, not one a
// literal gave an earlier activation (IEEE 1800-2023 6.21)
function automatic bit [6:0] read_ref(const ref bit [6:0] e);
  return e;
endfunction
function automatic bit [6:0] read_ref_w(const ref bit [6:0] w[*]);
  return read_ref(w[9]);
endfunction
function automatic bit [6:0] read_ref_a(const ref bit [6:0] w[int]);
  return read_ref(w[9]);
endfunction
function automatic bit [7:0] read_ref_e(const ref elem_t e);
  return e.v;
endfunction
function automatic bit [6:0] call_w(bit set_default);
  bit [6:0] a[*];
  if (set_default) a = '{default: 7'd27};
  return a[9];
endfunction
function automatic bit [6:0] call_a(bit set_default);
  bit [6:0] a[int];
  if (set_default) a = '{default: 7'd27};
  return a[9];
endfunction
function automatic bit [6:0] call_ref_w(bit set_default);
  bit [6:0] a[*];
  if (set_default) a = '{default: 7'd27};
  return read_ref_w(a);
endfunction
function automatic bit [6:0] call_ref_a(bit set_default);
  bit [6:0] a[int];
  if (set_default) a = '{default: 7'd27};
  return read_ref_a(a);
endfunction
function automatic bit [7:0] read_ref_ew(const ref elem_t w[*]);
  return read_ref_e(w[9]);
endfunction
function automatic bit [7:0] read_ref_ea(const ref elem_t w[int]);
  return read_ref_e(w[9]);
endfunction
function automatic bit [7:0] call_ref_ew(bit set_default);
  elem_t a[*];
  if (set_default) a = '{default: '{v: 8'h77}};
  return read_ref_ew(a);
endfunction
function automatic bit [7:0] call_ref_ea(bit set_default);
  elem_t a[int];
  if (set_default) a = '{default: '{v: 8'h77}};
  return read_ref_ea(a);
endfunction
function automatic bit [6:0] call_array_w(bit set_default, int k);
  bit [6:0] a[3][*];
  if (set_default) a[k] = '{default: 7'd27};
  return a[k][9];
endfunction
typedef struct {bit [6:0] m[*];} holder_t;
function automatic bit [6:0] call_member_w(bit set_default, int k);
  holder_t h[2];
  if (set_default) h[k].m = '{default: 7'd27};
  return h[k].m[9];
endfunction

class Maker;
  static function elem_a_t make_aa();
    elem_a_t r;
    r[2] = '{v: 8'h14};
    return r;
  endfunction
endclass

module t;

  elem_t aa[int];
  elem_t wa[*];
  int ia[int];
  // A literal's default that is a queue takes the default of the queue type of the variable
  elem_q_t aq[int];
  elem_q_t aq2[int];

  initial begin
    aa = '{1: '{v: 8'h11}};
    `checkh(aa[1].v, 8'h11);
    `checkh(aa[8].v, 8'h5a);
    aa = '{1: '{v: 8'h11}, default: '{v: 8'h77}};
    `checkh(aa[8].v, 8'h77);
    aa = '{2: '{v: 8'h12}};
    `checkh(aa[8].v, 8'h5a);
    aa = '{1: '{v: 8'h11}, default: '{v: 8'h77}};
    aa = Maker::make_aa();
    `checkh(aa[2].v, 8'h14);
    `checkh(aa[8].v, 8'h5a);
    ia = '{default: 7};
    `checkh(ia[9], 7);
    ia = '{1: 3};
    `checkh(ia[9], 0);
    for (int i = 0; i < 4; ++i) begin
      automatic bit set_default = i % 2 == 0;
      automatic bit [6:0] exp = set_default ? 7'd27 : 7'd0;
      automatic bit [6:0] got;
      automatic bit [7:0] gote;
      got = call_w(set_default);
      `checkh(got, exp);
      got = call_a(set_default);
      `checkh(got, exp);
      got = call_ref_w(set_default);
      `checkh(got, exp);
      got = call_ref_a(set_default);
      `checkh(got, exp);
      gote = call_ref_ew(set_default);
      `checkh(gote, set_default ? 8'h77 : 8'h5a);
      gote = call_ref_ea(set_default);
      `checkh(gote, set_default ? 8'h77 : 8'h5a);
      got = call_array_w(set_default, i % 3);
      `checkh(got, exp);
      got = call_member_w(set_default, (i / 2) % 2);
      `checkh(got, exp);
      begin : blk
        automatic bit [6:0] b[*];
        if (set_default) b = '{default: 7'd27};
        got = b[9];
        `checkh(got, exp);
      end
    end
    // A container through a fixed-size array takes its default too
    begin
      automatic elem_q_t uq[$][2];
      uq = '{'{'{'{v: 8'h24}}, '{'{v: 8'h25}}}};
      `checkh(uq[0][1][4].v, 8'h5a);
    end
    // Deleting the entries keeps a default a literal gave
    ia = '{default: 7};
    ia.delete();
    `checkh(ia[9], 7);
    wa = '{"k": '{v: 8'h13}};
    `checkh(wa["z"].v, 8'h5a);
    aq = '{default: '{'{v: 8'h33}}};
    `checkh(aq[9][0].v, 8'h33);
    `checkh(aq[9][3].v, 8'h5a);
    aq[5][0] = '{v: 8'h44};
    `checkh(aq[5][3].v, 8'h5a);
    aq2 = aq;
    `checkh(aq2[5][0].v, 8'h44);
    `checkh(aq2[5][3].v, 8'h5a);
    `checkh(aq2[7][3].v, 8'h5a);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
