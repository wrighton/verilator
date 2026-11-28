// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// IEEE 1800-2023 23.10: A defparam overrides the instance parameter value assignment

module sub #(
    parameter int W = 8
) (
    output int o
);
  /*verilator hier_block*/
  assign o = W;
endmodule

module mid (
    output int o1,
    output int o2
);
  sub #(.W(5)) u1 (.o(o1));
  sub #(6) u2 (.o(o2));
endmodule

// A defparam in the module of the instance it sets
module mid_dp (
    output int o
);
  sub #(.W(5)) u (.o(o));
  defparam u.W = 9;
endmodule

// Several defparams to one parameter in the module of the instance: the last one wins
module mid_dp2 (
    output int o
);
  sub u (.o(o));
  defparam u.W = 4;
  defparam u.W = 6;
endmodule

module t;
  int o;
  sub #(4) u (.o(o));
  defparam u.W = 2;

  int a1, a2;
  int b1, b2;
  // Defparams to one instance of mid do not change the other's parameter value assignments
  mid ma (
      .o1(a1),
      .o2(a2)
  );
  mid mb (
      .o1(b1),
      .o2(b2)
  );
  defparam ma.u1.W = 2; defparam mb.u2.W = 3;

  int c;
  mid_dp mc (.o(c));

  // Several defparams to one parameter: the last one in the source text wins (IEEE 1800-2023
  // 23.10.1)
  int d, e;
  sub #(1) ud (.o(d));
  defparam ud.W = 2;
  defparam ud.W = 3;
  mid_dp2 me (.o(e));

  // A defparam to an element of an instance array overrides only that element's assignment
  int ar[2];
  sub #(.W(7)) ua[2] (.o(ar));
  defparam ua[1].W = 5;

  initial begin
    #1;
    `checkd(o, 2);
    `checkd(a1, 2);
    `checkd(a2, 6);
    `checkd(b1, 5);
    `checkd(b2, 3);
    `checkd(c, 9);
    `checkd(d, 3);
    `checkd(e, 6);
    `checkd(ar[0], 7);
    `checkd(ar[1], 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
