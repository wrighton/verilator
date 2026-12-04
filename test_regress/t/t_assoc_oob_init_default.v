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
