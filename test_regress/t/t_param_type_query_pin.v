// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A type query in a parameter value of an instance, of a member of another instance, reads the
// declaration of that instance's specialization, and leaves the module it is specialized from
// as written for its other specializations (IEEE 1800-2023 23.10)

interface bus #(
    parameter int W = 4
) ();
  logic [W-1:0] d;
endinterface

// The type of the member is a type parameter
interface rv_if #(
    parameter type T_DATA = logic [9:0]
) ();
  T_DATA data;
endinterface

interface outer #(
    parameter int W = 4
) ();
  bus #(.W(W + 1)) inner ();
endinterface

module holder #(
    parameter int P = 2
) ();
  logic [P-1:0] sig;
endmodule

module sizer #(
    parameter int W = 1
) ();
  logic [W-1:0] v;
endmodule

module port_user (
    bus b
);
  sizer #(.W($bits(b.d) + 2)) sz ();
endmodule

typedef struct packed {
  logic [8:0] f;
  logic g;
} st_t;

typedef struct packed {
  logic [12:0] a;
  logic [6:0] b;
} s20_t;

module t;
  holder #(.P(6)) h6 ();
  bus #(.W(13)) b13 ();
  bus #(.W(10)) b10 ();
  outer #(.W(20)) o ();
  st_t s;
  port_user pu (.b(b10));

  // Of a module instance, and specializations of its module made after
  sizer #(.W($bits(h6.sig) + 1)) s_mod ();
  holder #(.P(9)) h9 ();
  holder #(.P($bits(h6.sig) + 3)) hq ();
  // Of an interface instance, and specializations of its interface made after
  sizer #(.W($bits(b13.d) + 1)) s_if ();
  bus #(.W($bits(b13.d) + 1)) b_if ();
  bus #(.W(14)) b14 ();
  // Of an interface instance whose member's type is a type parameter, and specializations of
  // its interface made after
  rv_if #(.T_DATA(s20_t)) r20 ();
  sizer #(.W($bits(r20.data))) s_type ();
  rv_if #(.T_DATA(logic [15:0])) r16 ();
  sizer #(.W($bits(r16.data))) s_type16 ();
  rv_if #(.T_DATA(logic [3:0])) r4 ();
  // Of an instance declared after
  sizer #(.W($bits(late.d))) s_late ();
  bus #(.W(5)) late ();
  // Nested in an interface instance, and through an interface port of an instance
  sizer #(.W($bits(o.inner.d))) s_nested ();
  sizer #(.W($bits(pu.b.d))) s_port ();
  // Of a structure member
  sizer #(.W($bits(s.f) + 1)) s_struct ();

  initial begin
    `checkd($bits(s_mod.v), 7);
    `checkd($bits(h9.sig), 9);
    `checkd($bits(hq.sig), 9);
    `checkd($bits(h6.sig), 6);
    `checkd($bits(s_if.v), 14);
    `checkd($bits(b_if.d), 14);
    `checkd($bits(b14.d), 14);
    `checkd($bits(b13.d), 13);
    `checkd($bits(s_type.v), 20);
    `checkd($bits(r20.data), 20);
    `checkd($bits(s_type16.v), 16);
    `checkd($bits(r16.data), 16);
    `checkd($bits(r4.data), 4);
    `checkd($bits(s_late.v), 5);
    `checkd($bits(s_nested.v), 21);
    `checkd($bits(s_port.v), 10);
    `checkd($bits(pu.sz.v), 12);
    `checkd($bits(s_struct.v), 10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
