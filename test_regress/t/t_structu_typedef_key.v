// DESCRIPTION: Verilator: Typedef names as data type keys of structure assignment patterns
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2022 Mostafa Gamal
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

package pkg;
  typedef byte byte_t;
  typedef logic [3:0] nib;
  // A member named like a typedef
  typedef struct {
    int nib;
    nib x;
  } n_struct;
endpackage

module sub
  import pkg::*;
#(
    parameter n_struct P = '{default: 0}
) (
    output int nib_o,
    output logic [3:0] x_o
);
  assign nib_o = P.nib;
  assign x_o = P.x;
endmodule

typedef struct {
  int a;
  byte b;
} ab_t;

module sub_ab #(
    parameter ab_t P = '{default: 0}
) (
    output int a_o,
    output byte b_o
);
  assign a_o = P.a;
  assign b_o = P.b;
endmodule

// The same type parameter name keys a different type in each specialization
module mid #(
    parameter type K = int
) (
    output int a_o,
    output byte b_o
);
  sub_ab #(
      .P('{K: 1, default: 0})
  ) u (
      a_o,
      b_o
  );
endmodule

module t #(
    parameter type T = int
);
  import pkg::*;

  // Data type keys naming a typedef or type parameter (IEEE 1800-2023 10.9.2)
  typedef int int_t;
  typedef int_t int2_t;
  typedef struct {
    int a;
    byte b;
    int2_t c;
  } tk_struct;
  typedef struct packed {
    int a;
    byte b;
  } tkp_struct;

  // Data type keys of a type matching a member type written otherwise (IEEE 1800-2023 6.22.1)
  typedef bit signed [7:0] sbyte_t;
  typedef struct {
    int a;
    bit signed [7:0] b;
  } tm_struct;
  typedef struct packed {
    bit signed [7:0] b;
    byte c;
  } tmp_struct;
  typedef struct packed {
    struct packed {
      byte g;
      int i;
    } n;
    byte h;
  } tpn_struct;

  tk_struct tk;
  tkp_struct tkp;
  tm_struct tm;
  tmp_struct tmp;
  tpn_struct tpn;
  n_struct n;
  int v = 4;
  byte bv = 5;
  logic [3:0] v4 = 4;
  int bare_nib, qual_nib;
  logic [3:0] bare_x, qual_x;

  sub #(
      .P('{nib: 1, default: 0})
  ) u_bare (
      bare_nib,
      bare_x
  );
  sub #(
      .P('{pkg::nib: 1, default: 0})
  ) u_qual (
      qual_nib,
      qual_x
  );
  int int_a, byte_a;
  byte int_b, byte_b;
  mid #(
      .K(int)
  ) u_int (
      int_a,
      int_b
  );
  mid #(
      .K(byte)
  ) u_byte (
      byte_a,
      byte_b
  );

  initial begin
    tk = '{int_t: v, default: 1};
    `checkd(tk.a, 4);
    `checkd(tk.b, 1);
    `checkd(tk.c, 4);
    tk = '{int2_t: v, byte_t: bv};
    `checkd(tk.a, 4);
    `checkd(tk.b, 5);
    `checkd(tk.c, 4);
    tk = '{T: v, default: 1};
    `checkd(tk.a, 4);
    `checkd(tk.b, 1);
    `checkd(tk.c, 4);
    tkp = '{int_t: v, byte_t: bv};
    `checkd(tkp.a, 4);
    `checkd(tkp.b, 5);
    tm = '{int : 1, byte : 2};
    `checkd(tm.a, 1);
    `checkd(tm.b, 2);
    tmp = '{sbyte_t: -3};
    `checkd(tmp.b, -3);
    `checkd(tmp.c, -3);
    // The last of the keys matching a member applies
    tmp = '{byte : 4, sbyte_t: 5};
    `checkd(tmp.b, 5);
    `checkd(tmp.c, 5);
    // Also within a nested packed structure, applied with the default (IEEE 1800-2023 10.9.2)
    tpn = '{sbyte_t: 7, int : 9, default: 0};
    `checkd(tpn.n.g, 7);
    `checkd(tpn.n.i, 9);
    `checkd(tpn.h, 7);
    // A bare name of a member is the member, a qualified type name is a type
    n = '{nib: v, default: 0};
    `checkd(n.nib, 4);
    `checkd(n.x, 0);
    n = '{pkg::nib: v4, default: 0};
    `checkd(n.nib, 0);
    `checkd(n.x, 4);

    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Parameter overrides that differ only in a member key vs a type key of the same name
  final begin
    `checkd(bare_nib, 1);
    `checkd(bare_x, 0);
    `checkd(qual_nib, 0);
    `checkd(qual_x, 1);
    `checkd(int_a, 1);
    `checkd(int_b, 0);
    `checkd(byte_a, 0);
    `checkd(byte_b, 1);
  end

endmodule
