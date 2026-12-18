// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type query in a generate condition, through a type parameter, of a member of an interface
// instance nested in another interface instance reads the nested instance's own type

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface inner_if #(
    parameter int N = 2
);
  typedef enum logic [N-1:0] {
    Zero = 0,
    One = 1
  } e_t;
  e_t v = One;
endinterface

interface outer_if;
  inner_if inner ();
endinterface

interface outer3_if;
  inner_if #(3) inner ();
endinterface

module t;
  // The nested instance with its defaults
  outer_if u ();
  localparam type Queried = type(u.inner.v);
  Queried y;
  if ($bits(Queried) == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end

  // The nested instance given a parameter
  outer3_if u3 ();
  localparam type Queried3 = type(u3.inner.v);
  Queried3 y3;
  if ($bits(Queried3) == 3) begin : g3
    localparam int Good = 1;
  end
  else begin : g3
    localparam int Good = 0;
  end

  initial begin
    #1;
    y = u.inner.v;
    y3 = u3.inner.v;
    `checkd(g.Good, 1);
    `checkd(g3.Good, 1);
    `checkd(y, 1);
    `checkd(y3, 1);
    `checkd($bits(y), 2);
    `checkd($bits(y3), 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
