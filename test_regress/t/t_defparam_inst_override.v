// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Wilson Snyder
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

module tsub #(
    parameter type T = int,
    parameter type U = int
) (
    output int o_t,
    output int o_u
);
  assign o_t = $bits(T);
  assign o_u = $bits(U);
endmodule

module vsub #(
    parameter int T = 11
) (
    output int o
);
  assign o = T;
endmodule

module mid (
    output int o1,
    output int o2
);
  sub #(.W(5)) u1 (.o(o1));
  sub #(6) u2 (.o(o2));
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
  defparam ma.u1.W = 2;
  defparam mb.u2.W = 3;

  // A type parameter, which a defparam cannot set (see t_defparam_type_bad)
  int ot, ou;
  tsub #(
      .T(logic [2:0]),
      .U(logic [6:0])
  ) ut (
      .o_t(ot),
      .o_u(ou)
  );

  // A value parameter of the generate alternative elaborated, in either order, though
  // another's instance of the name has a type parameter of the name
  int og1, og2;
  if (1) begin : g_vt
    vsub u (.o(og1));
  end else begin : g_vt
    tsub u (
        .o_t(og1),
        .o_u()
    );
  end
  defparam g_vt.u.T = 7;
  if (0) begin : g_tv
    tsub u (
        .o_t(og2),
        .o_u()
    );
  end else begin : g_tv
    vsub u (.o(og2));
  end
  defparam g_tv.u.T = 8;

  // Known limit: the value of a defparam replaced by a later one is not checked, so a data
  // type there is accepted (unlike the E line's t_defparam_type_bad)
  typedef logic [4:0] my_t;
  int ol;
  sub ul (.o(ol));
  defparam ul.W = my_t;
  defparam ul.W = 4;

  initial begin
    #1;
    `checkd(o, 2);
    `checkd(a1, 2);
    `checkd(a2, 6);
    `checkd(b1, 5);
    `checkd(b2, 3);
    `checkd(ot, 3);
    `checkd(ou, 7);
    `checkd(og1, 7);
    `checkd(og2, 8);
    `checkd(ol, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
